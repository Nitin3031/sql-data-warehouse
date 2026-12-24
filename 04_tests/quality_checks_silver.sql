USE [RoastlineWarehouse];
GO
-- Run after both sample feeds. Replays can add skipped attempts but cannot add sales.
SET NOCOUNT ON;
SELECT run_id,feed_name,outcome,received,inserted_rows,updated_rows,rejected_rows,ignored_rows,error_detail
FROM audit.loads ORDER BY run_id;
SELECT e.src_row,l.feed_name,e.line_id,r.reason FROM audit.rejections r
JOIN bronze.events e ON e.run_id=r.run_id AND e.src_row=r.src_row
JOIN audit.loads l ON l.run_id=e.run_id ORDER BY e.src_row;
IF EXISTS (SELECT 1 FROM audit.split_orders) OR EXISTS(SELECT 1 FROM audit.loads
    WHERE outcome IN ('staged','loading') OR (outcome='ok' AND received<>inserted_rows+updated_rows+rejected_rows+ignored_rows))
    THROW 52100, 'Unprocessed or inconsistent orders.', 1;
IF (SELECT COUNT(*) FROM silver.crm_cust_info)<>6400 OR (SELECT COUNT(*) FROM silver.crm_prd_info)<>24
   OR (SELECT COUNT(*) FROM silver.lines)<>39185
    THROW 52101, 'Unexpected dimensions or sales counts.', 1;
IF (SELECT COUNT(*) FROM audit.rejections)<>5 OR NOT EXISTS
   (SELECT 1 FROM audit.loads WHERE outcome='ok' AND feed_name='changes' AND received=9512
    AND inserted_rows=9449 AND updated_rows=49 AND rejected_rows=5 AND ignored_rows=9)
    THROW 52102, 'The Q4 feed did not reconcile.', 1;
IF (SELECT COUNT(*) FROM silver.lines s JOIN audit.loads a ON s.run_id=a.run_id
    WHERE a.feed_name='changes' AND s.revision=1 AND s.sold_on<'20251001')<>134
    THROW 52103, 'Backdated arrival count differs.', 1;
PRINT 'Silver checks passed.';
GO
