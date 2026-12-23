-- One row per usable CRM customer. Keep overrides visible for review.
CREATE OR ALTER VIEW retail_wh.customer_versions AS
SELECT TRY_CAST(cst_id AS int) AS customer_id,
       TRIM(cst_key) AS account_code,
       TRY_CAST(cst_create_date AS date) AS record_date,
       ROW_NUMBER() OVER (
           PARTITION BY TRY_CAST(cst_id AS int)
           ORDER BY TRY_CAST(cst_create_date AS date) DESC, cst_key, cst_lastname, cst_firstname
       ) AS version_rank
FROM retail_wh.src_crm_customer;
GO

-- Expose account and location data for analysis, without names or birth dates.
CREATE OR ALTER VIEW retail_wh.dim_customer AS
SELECT v.customer_id, v.account_code,
       CASE WHEN e.cid IS NULL THEN 0 ELSE 1 END AS has_erp_profile,
       CASE WHEN TRIM(l.cntry) IN ('US', 'USA') THEN 'United States'
            WHEN TRIM(l.cntry) = 'DE' THEN 'Germany'
            ELSE COALESCE(NULLIF(TRIM(l.cntry), ''), 'Unknown') END AS country
FROM retail_wh.customer_versions AS v
LEFT JOIN retail_wh.src_erp_profile AS e
  ON v.account_code = CASE WHEN LEFT(e.cid, 3) = 'NAS'
                           THEN SUBSTRING(e.cid, 4, 255) ELSE e.cid END
LEFT JOIN retail_wh.src_erp_location AS l ON v.account_code = REPLACE(l.cid, '-', '')
WHERE v.customer_id IS NOT NULL AND v.version_rank = 1;
GO

-- The catalog is a current snapshot. Historical transactions keep their own unit price.
CREATE OR ALTER VIEW retail_wh.dim_product AS
WITH versions AS (
    SELECT SUBSTRING(prd_key, 7, 255) AS sku,
           REPLACE(LEFT(prd_key, 5), '-', '_') AS family_id,
           TRIM(prd_nm) AS product_name,
           ROW_NUMBER() OVER (PARTITION BY SUBSTRING(prd_key, 7, 255)
                              ORDER BY CAST(prd_start_dt AS date) DESC,
                                       CAST(prd_id AS int) DESC) AS version_rank
    FROM retail_wh.src_crm_product
)
SELECT v.sku, v.product_name, COALESCE(TRIM(e.cat), 'Unclassified') AS category,
       TRIM(e.subcat) AS subcategory
FROM versions AS v
LEFT JOIN retail_wh.src_erp_category AS e ON v.family_id = e.id
WHERE v.version_rank = 1;
GO

-- Missing dates stay missing. Only strictly eight-digit calendar dates are eligible.
CREATE OR ALTER VIEW retail_wh.typed_sales AS
SELECT TRIM(sls_ord_num) AS order_number, TRIM(sls_prd_key) AS sku,
       TRY_CAST(sls_cust_id AS int) AS customer_id,
       CASE WHEN LEN(sls_order_dt) = 8 THEN
           TRY_CAST(CONCAT(LEFT(sls_order_dt, 4), '-', SUBSTRING(sls_order_dt, 5, 2),
                           '-', RIGHT(sls_order_dt, 2)) AS date) END AS order_date,
       TRY_CAST(sls_quantity AS int) AS units,
       TRY_CAST(sls_sales AS decimal(16,2)) AS reported_amount,
       TRY_CAST(sls_price AS decimal(16,2)) AS reported_price
FROM retail_wh.src_crm_sale;
GO

-- Grain: one order number and SKU. The input models purchases only, with no return flag.
-- Preserve the reported fields so the effect of each repair can be traced.
CREATE OR ALTER VIEW retail_wh.fact_sales AS
WITH priced AS (
    SELECT *,
        CASE WHEN units > 0 AND reported_price > 0 THEN reported_price
             WHEN units > 0 AND reported_amount > 0 THEN
                  CAST(reported_amount / NULLIF(units, 0) AS decimal(16,2))
        END AS unit_price
    FROM retail_wh.typed_sales
)
SELECT order_number, sku, customer_id, order_date, units, reported_amount, reported_price,
       unit_price, CAST(unit_price * units AS decimal(18,2)) AS revenue,
       CASE WHEN unit_price IS NULL THEN 'Review'
            WHEN reported_price IS NULL OR reported_price <= 0 THEN 'Derived price'
            WHEN reported_amount IS NULL OR reported_amount <> units * unit_price
                 THEN 'Rebuilt total'
            ELSE 'Unchanged' END AS price_action
FROM priced;
GO

CREATE OR ALTER VIEW retail_wh.sales_detail AS
SELECT f.order_number, f.customer_id, f.sku, f.order_date, f.units, f.revenue,
       f.price_action, c.country, p.category, p.subcategory, p.product_name
FROM retail_wh.fact_sales AS f
LEFT JOIN retail_wh.dim_customer AS c ON c.customer_id = f.customer_id
LEFT JOIN retail_wh.dim_product AS p ON p.sku = f.sku;
GO
