USE [RoastlineWarehouse];
GO
-- Read-only acceptance checks after both bundled deliveries. Run after creating the reporting views.
SET NOCOUNT ON;
IF (SELECT COUNT(*) FROM gold.sales) <> 39185 OR
   (SELECT COUNT(DISTINCT order_id) FROM gold.sales) <> 20595
    THROW 51101, 'Unexpected line or order count.', 1;
IF EXISTS (SELECT 1 FROM audit.split_orders) OR EXISTS
   (SELECT 1 FROM audit.reconciliation WHERE lost_lines<>0 OR lost_orders<>0 OR net_gap<>0 OR margin_gap<>0)
    THROW 51102, 'Failed financial reconciliation.', 1;
IF (SELECT SUM(net_sales) FROM gold.sales) <> 34263551 OR
   (SELECT SUM(contribution) FROM gold.sales) <> 10650365
    THROW 51103, 'Financial totals differ from the fixture.', 1;
IF NOT EXISTS (SELECT 1 FROM gold.sales WHERE line_id=28771 AND net_sales=0 AND contribution=-316)
    THROW 51104, 'The revised refund was not applied.', 1;
IF (SELECT COUNT(*) FROM audit.rejections) <> 5 OR EXISTS
   (SELECT 1 FROM audit.loads WHERE outcome='ok' AND
    received<>inserted_rows+updated_rows+rejected_rows+ignored_rows)
    THROW 51105, 'Rejection or row accounting failure.', 1;
PRINT 'All sample warehouse checks passed.';
SELECT * FROM audit.reconciliation;
SELECT COUNT(*) AS sales_lines,COUNT(DISTINCT order_id) AS orders,SUM(net_sales) AS net_sales,
       SUM(contribution) AS contribution FROM gold.sales;
GO
