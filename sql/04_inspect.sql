-- 1. Every non-skipped input row has one disposition.
SELECT feed_name, outcome, received, inserted_rows, updated_rows, rejected_rows, ignored_rows,
       received-inserted_rows-updated_rows-rejected_rows-ignored_rows AS unexplained,
       error_detail
FROM audit.loads ORDER BY started_at;
-- 2. Identify the exact source row for a rejected value.
SELECT l.feed_name,e.src_row,r.reason,e.line_id,e.units,e.returned,e.discount
FROM audit.rejections r
JOIN audit.loads l ON l.run_id=r.run_id
JOIN bronze.events e ON e.run_id=r.run_id AND e.src_row=r.src_row
ORDER BY e.src_row;
-- 3. Show every version for a line with a corrected return.
SELECT e.line_id,e.revision,e.sold_on,e.returned,g.net_sales AS final_line_sales
FROM bronze.events e JOIN gold.sales g ON e.line_id=g.line_id
WHERE e.line_id IN (
    SELECT line_id FROM bronze.events GROUP BY line_id HAVING MAX(returned)>MIN(returned)
) ORDER BY e.line_id,e.revision;
-- 4. Four zeros and an empty result set are expected.
SELECT * FROM audit.reconciliation;
SELECT * FROM audit.split_orders;
