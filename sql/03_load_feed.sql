-- SQL Server 2019+ (database compatibility >= 150). All inputs are parameters.
-- Session must use autocommit so a failure record survives the transaction.
CREATE OR ALTER PROCEDURE audit.load_feed
    @run_id varchar(36), @feed_name varchar(80), @fingerprint char(64),
    @buyers nvarchar(max), @catalog nvarchar(max), @events nvarchar(max)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF @@TRANCOUNT <> 0 THROW 51000, 'Run load_feed outside a transaction.', 1;
    INSERT INTO audit.loads(run_id,feed_name,fingerprint,started_at,outcome)
    VALUES(@run_id,@feed_name,@fingerprint,SYSUTCDATETIME(),'running');
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @lock int;
        EXEC @lock=sys.sp_getapplock @Resource='roastline-load', @LockMode='Exclusive',
             @LockOwner='Transaction', @LockTimeout=30000;
        IF @lock < 0 THROW 51001, 'A warehouse load is still active.', 1;
        IF EXISTS (SELECT 1 FROM audit.loads WHERE fingerprint=@fingerprint AND outcome='ok')
        BEGIN
            UPDATE audit.loads SET ended_at=SYSUTCDATETIME(), outcome='skipped'
            WHERE run_id=@run_id;
            COMMIT;
            RETURN;
        END;

        INSERT silver.buyers(buyer_id,city)
        SELECT j.buyer_id,j.city FROM OPENJSON(@buyers) WITH(buyer_id int, city varchar(40)) j
        WHERE NOT EXISTS (SELECT 1 FROM silver.buyers b WHERE b.buyer_id=j.buyer_id);
        INSERT silver.catalog(sku,item,family)
        SELECT j.sku,j.item,j.family FROM OPENJSON(@catalog)
        WITH(sku int, item varchar(70), family varchar(24)) j
        WHERE NOT EXISTS (SELECT 1 FROM silver.catalog p WHERE p.sku=j.sku);

        INSERT bronze.events
        SELECT @run_id,j.* FROM OPENJSON(@events) WITH (
            src_row int, line_id int, revision int, order_id int, sold_on date,
            buyer_id int, sku int, channel varchar(20), units int, returned int,
            price int, cost int, discount int, fee int
        ) j;
        IF @@ROWCOUNT=0 THROW 51002, 'Empty feed.', 1;
        SELECT * INTO #actions FROM bronze.assessed WHERE run_id=@run_id;
        INSERT audit.rejections SELECT run_id,src_row,reason FROM #actions WHERE decision='reject';

        UPDATE l SET revision=a.revision, order_id=a.order_id, sold_on=a.sold_on,
            buyer_id=a.buyer_id, sku=a.sku, channel=a.channel, units=a.units,
            returned=a.returned, price=a.price, cost=a.cost, discount=a.discount,
            fee=a.fee, run_id=a.run_id
        FROM silver.lines l JOIN #actions a ON a.line_id=l.line_id
        WHERE a.decision='update';
        INSERT silver.lines
        SELECT line_id,revision,order_id,sold_on,buyer_id,sku,channel,units,
               returned,price,cost,discount,fee,run_id FROM #actions WHERE decision='insert';

        IF EXISTS (SELECT 1 FROM audit.split_orders)
            THROW 51003, 'An order spans multiple buyers, dates or channels.', 1;
        IF EXISTS (SELECT 1 FROM audit.reconciliation
            WHERE lost_lines<>0 OR lost_orders<>0 OR net_gap<>0 OR margin_gap<>0)
            THROW 51004, 'Gold reconciliation failed.', 1;

        UPDATE audit.loads SET ended_at=SYSUTCDATETIME(),outcome='ok',
            received=(SELECT COUNT(*) FROM #actions),
            inserted_rows=(SELECT COUNT(*) FROM #actions WHERE decision='insert'),
            updated_rows=(SELECT COUNT(*) FROM #actions WHERE decision='update'),
            rejected_rows=(SELECT COUNT(*) FROM #actions WHERE decision='reject'),
            ignored_rows=(SELECT COUNT(*) FROM #actions WHERE decision='ignore')
        WHERE run_id=@run_id;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        UPDATE audit.loads SET ended_at=SYSUTCDATETIME(), outcome='failed',
            error_detail=LEFT(ERROR_MESSAGE(),2048) WHERE run_id=@run_id;
        THROW;
    END CATCH
END;
GO
