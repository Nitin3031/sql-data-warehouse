-- Select the sample warehouse in SSMS after loading history and changes.
-- Run the entire batch in a separate session. The loader manages its own transaction.
SET NOCOUNT ON;
IF @@TRANCOUNT <> 0 OR (2 & @@OPTIONS) = 2
    THROW 52110, 'Use a new session with implicit transactions off.', 1;

DECLARE @run int, @lock int, @failure nvarchar(2048), @detail nvarchar(2048);
DECLARE @before TABLE (sales_lines int, orders int, net_sales bigint, contribution bigint);

-- The loader takes this same lock. Hold it across staging, rollback checks and cleanup.
EXEC @lock = sys.sp_getapplock @Resource='RoastlineSales', @LockMode='Exclusive',
     @LockOwner='Session', @LockTimeout=0;
IF @lock < 0 THROW 52111, 'A warehouse load is in progress.', 1;

BEGIN TRY
    IF EXISTS (SELECT 1 FROM audit.loads WHERE outcome IN ('loading','staged'))
       OR EXISTS (SELECT 1 FROM audit.split_orders)
       OR EXISTS (SELECT 1 FROM bronze.events
                  WHERE order_id=900001 OR line_id IN (990001,990002))
       OR EXISTS (SELECT 1 FROM silver.lines
                  WHERE order_id=900001 OR line_id IN (990001,990002))
        THROW 52112, 'Clear pending loads, split orders or test key conflicts first.', 1;

    INSERT @before
    SELECT COUNT(*), COUNT(DISTINCT order_id), SUM(net_sales), SUM(contribution)
    FROM gold.sales;
    IF NOT EXISTS (SELECT 1 FROM @before WHERE sales_lines=39185 AND orders=20595)
        THROW 52113, 'Run this test after both bundled deliveries.', 1;

    -- Both lines are valid on their own. Only the buyer differs within the order.
    BEGIN TRANSACTION;
    INSERT audit.loads (feed_name, outcome, received) VALUES ('changes','staged',2);
    SET @run = SCOPE_IDENTITY();
    INSERT bronze.erp_sales_changes
        (run_id, src_row, line_id, revision, order_id, sold_on, buyer_id, sku,
         channel, units, returned, price, cost, discount, fee)
    VALUES
        (@run,2,990001,1,900001,'20251201',1,1,'Web',1,0,500,250,0,15),
        (@run,3,990002,1,900001,'20251201',2,1,'Web',1,0,500,250,0,15);
    COMMIT;

    IF (SELECT COUNT(*) FROM bronze.assessed WHERE run_id=@run AND decision='insert') <> 2
        THROW 52114, 'Both test lines must pass row-level validation.', 1;

    BEGIN TRY
        EXEC silver.load_silver;
        THROW 52115, 'Silver accepted an order with two buyers.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() <> 51003 THROW;
        SET @detail = ERROR_MESSAGE();
    END CATCH;

    IF @@TRANCOUNT <> 0 OR EXISTS (SELECT 1 FROM silver.lines WHERE run_id=@run)
       OR EXISTS (SELECT 1 FROM audit.split_orders)
        THROW 52116, 'Silver did not roll back the entire test delivery.', 1;
    IF NOT EXISTS (SELECT 1 FROM audit.loads WHERE run_id=@run AND outcome='failed'
                   AND ended_at IS NOT NULL AND error_detail=@detail)
        THROW 52117, 'The audit log did not record the expected failure.', 1;
    IF EXISTS (SELECT * FROM @before
               EXCEPT
               SELECT COUNT(*), COUNT(DISTINCT order_id), SUM(net_sales), SUM(contribution)
               FROM gold.sales)
        THROW 52118, 'Gold counts or amounts changed after the failed load.', 1;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK;
    SET @failure = CONCAT('Error ', ERROR_NUMBER(), ' - ', ERROR_MESSAGE());
END CATCH;

-- Remove only this test run, even if the loader unexpectedly accepted the lines.
BEGIN TRY
    IF @run IS NOT NULL
    BEGIN
        BEGIN TRANSACTION;
        DELETE FROM silver.lines WHERE run_id=@run;
        DELETE FROM audit.rejections WHERE run_id=@run;
        DELETE FROM bronze.erp_sales_changes WHERE run_id=@run;
        DELETE FROM audit.loads WHERE run_id=@run;
        COMMIT;
    END;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK;
    EXEC sys.sp_releaseapplock @Resource='RoastlineSales', @LockOwner='Session';
    THROW;
END CATCH;
EXEC sys.sp_releaseapplock @Resource='RoastlineSales', @LockOwner='Session';

IF @failure IS NOT NULL THROW 52119, @failure, 1;
PRINT 'PASS: Silver raised 51003, logged the failure and rolled back both lines.';
SELECT sales_lines, orders, net_sales, contribution FROM @before;
GO
