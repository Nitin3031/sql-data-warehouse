USE [RoastlineWarehouse];
GO
-- Promote the oldest staged delivery. A failed promotion leaves the source intact for inspection.
CREATE OR ALTER PROCEDURE silver.load_silver
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF @@TRANCOUNT<>0 THROW 52007, 'Use a separate transaction per delivery.', 1;
    DECLARE @id int;
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @lock int;
        EXEC @lock=sys.sp_getapplock @Resource='RoastlineSales', @LockMode='Exclusive',
             @LockOwner='Transaction', @LockTimeout=30000;
        IF @lock<0 THROW 52002, 'A load is still active.', 1;
        SELECT TOP (1) @id=run_id FROM audit.loads WHERE outcome='staged' ORDER BY run_id;
        IF @id IS NULL
        BEGIN
            COMMIT;
            PRINT 'Nothing staged.';
            RETURN;
        END;
        IF NOT EXISTS (SELECT 1 FROM silver.crm_cust_info)
        BEGIN
            INSERT silver.crm_cust_info
            SELECT buyer_id,UPPER(REPLACE(TRIM(customer_ref),'-','')) FROM bronze.crm_cust_info;
            INSERT silver.crm_prd_info SELECT sku,TRIM(item) FROM bronze.crm_prd_info;
            INSERT silver.erp_customer_location
            SELECT b.buyer_id,TRIM(e.city) FROM bronze.erp_customer_location e
            JOIN silver.crm_cust_info b ON b.customer_ref=UPPER(TRIM(e.external_ref));
            INSERT silver.erp_product_category
            SELECT TRY_CONVERT(int,SUBSTRING(item_ref,5,16)),TRIM(family)
            FROM bronze.erp_product_category WHERE item_ref LIKE 'SKU-%';
            IF (SELECT COUNT(*) FROM silver.crm_cust_info)<>(SELECT COUNT(*) FROM silver.erp_customer_location)
               OR (SELECT COUNT(*) FROM silver.crm_prd_info)<>(SELECT COUNT(*) FROM silver.erp_product_category)
                THROW 52008, 'Incomplete dimension keys.', 1;
        END;
        SELECT * INTO #actions FROM bronze.assessed WHERE run_id=@id;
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
        UPDATE audit.loads SET ended_at=SYSUTCDATETIME(),outcome='ok',
            received=(SELECT COUNT(*) FROM #actions),
            inserted_rows=(SELECT COUNT(*) FROM #actions WHERE decision='insert'),
            updated_rows=(SELECT COUNT(*) FROM #actions WHERE decision='update'),
            rejected_rows=(SELECT COUNT(*) FROM #actions WHERE decision='reject'),
            ignored_rows=(SELECT COUNT(*) FROM #actions WHERE decision='ignore')
        WHERE run_id=@id;
        COMMIT;
        SELECT run_id,feed_name,received,inserted_rows,updated_rows,rejected_rows,ignored_rows
        FROM audit.loads WHERE run_id=@id;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        UPDATE audit.loads SET outcome='failed',error_detail=LEFT(ERROR_MESSAGE(),2048),
               ended_at=SYSUTCDATETIME() WHERE run_id=@id AND outcome='staged';
        THROW;
    END CATCH
END;
GO
