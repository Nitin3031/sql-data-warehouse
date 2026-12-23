-- Three columns per assertion. A mismatch rolls back the reference run.
SELECT 'Source lines' AS test_name, COUNT(*) AS actual, 60398 AS expected
FROM retail_wh.src_crm_sale
UNION ALL SELECT 'Customer dimension', COUNT(*), 18484 FROM retail_wh.dim_customer
UNION ALL SELECT 'Customer keys', COUNT(DISTINCT customer_id), 18484 FROM retail_wh.dim_customer
UNION ALL SELECT 'Product dimension', COUNT(*), 295 FROM retail_wh.dim_product
UNION ALL SELECT 'Product keys', COUNT(DISTINCT sku), 295 FROM retail_wh.dim_product
UNION ALL SELECT 'Duplicate order and SKU pairs', COUNT(*), 0 FROM (
    SELECT order_number, sku FROM retail_wh.fact_sales
    GROUP BY order_number, sku HAVING COUNT(*) > 1
) AS duplicates
UNION ALL SELECT 'Unusable amounts', COUNT(*), 0 FROM retail_wh.fact_sales
WHERE revenue IS NULL OR revenue <= 0 OR revenue <> unit_price * units
UNION ALL SELECT 'Order count', COUNT(DISTINCT order_number), 27659 FROM retail_wh.fact_sales
UNION ALL SELECT 'Lines after dimension joins', COUNT(*), 60398 FROM retail_wh.sales_detail
UNION ALL SELECT 'Orphan sales', COUNT(*), 0 FROM retail_wh.sales_detail
WHERE country IS NULL OR product_name IS NULL
UNION ALL SELECT 'Undated lines', COUNT(*), 19 FROM retail_wh.sales_detail WHERE order_date IS NULL
UNION ALL SELECT 'Total revenue', SUM(revenue), 29356250 FROM retail_wh.sales_detail
UNION ALL SELECT 'Undated revenue', SUM(revenue), 4992 FROM retail_wh.sales_detail
WHERE order_date IS NULL;
