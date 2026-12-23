-- How much did the repair rules move the revenue total?
SELECT price_action, COUNT(*) AS line_count,
       SUM(COALESCE(reported_amount, 0)) AS raw_amount, SUM(revenue) AS corrected_amount,
       SUM(revenue - COALESCE(reported_amount, 0)) AS net_change
FROM retail_wh.fact_sales
GROUP BY price_action
ORDER BY line_count DESC;
GO

-- Accounting for every input row in the customer extract.
SELECT CASE WHEN customer_id IS NULL THEN 'Missing customer ID'
            WHEN version_rank > 1 THEN 'Earlier version' ELSE 'Current record' END AS disposition,
       COUNT(*) AS row_count
FROM retail_wh.customer_versions
GROUP BY CASE WHEN customer_id IS NULL THEN 'Missing customer ID'
              WHEN version_rank > 1 THEN 'Earlier version' ELSE 'Current record' END
ORDER BY row_count DESC;
GO

-- Reconcile calendar totals with the ledger before publishing annual results.
SELECT CASE WHEN order_date IS NULL THEN 'Undated' ELSE 'Dated' END AS date_status,
       COUNT(*) AS line_count, COUNT(DISTINCT order_number) AS orders, SUM(revenue) AS revenue
FROM retail_wh.fact_sales
GROUP BY CASE WHEN order_date IS NULL THEN 'Undated' ELSE 'Dated' END
ORDER BY date_status;
GO

SELECT country, COUNT(DISTINCT customer_id) AS buyers, SUM(revenue) AS revenue
FROM retail_wh.sales_detail GROUP BY country ORDER BY revenue DESC;
