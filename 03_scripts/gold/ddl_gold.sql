USE [RoastlineWarehouse];
GO
CREATE OR ALTER VIEW gold.dim_customers AS
SELECT b.buyer_id,b.customer_ref,l.city
FROM silver.crm_cust_info b JOIN silver.erp_customer_location l ON b.buyer_id=l.buyer_id;
GO
CREATE OR ALTER VIEW gold.dim_products AS
SELECT p.sku,p.item,c.family
FROM silver.crm_prd_info p JOIN silver.erp_product_category c ON c.sku=p.sku;
GO
-- One row per order line. Costs and payment fees are not recovered on returns.
CREATE OR ALTER VIEW gold.fact_sales AS
WITH amounts AS (
    SELECT line_id, order_id, sold_on, buyer_id, sku, channel, units, returned,
           CAST(units AS bigint)*price AS list_value, discount,
           CASE WHEN returned > 0 THEN CAST(units AS bigint)*price-discount ELSE 0 END AS refund,
           CAST(units AS bigint)*cost AS goods_cost, fee
    FROM silver.lines
)
SELECT *, list_value-discount-refund AS net_sales,
       list_value-discount-refund-goods_cost-fee AS contribution
FROM amounts;
GO
CREATE OR ALTER VIEW gold.sales AS
SELECT f.*, b.city, p.family, p.item
FROM gold.fact_sales f
JOIN gold.dim_customers b ON f.buyer_id = b.buyer_id
JOIN gold.dim_products p ON f.sku = p.sku;
GO
-- Reconcile from source components independently of the Gold formulas.
CREATE OR ALTER VIEW audit.reconciliation AS
WITH expected AS (
    SELECT COUNT(*) AS line_count, COUNT(DISTINCT order_id) AS orders,
           SUM(CASE WHEN returned = 0 THEN CAST(units AS bigint)*price-discount ELSE 0 END) AS net,
           SUM(CAST(units AS bigint)*cost+fee) AS costs
    FROM silver.lines
), actual AS (
    SELECT COUNT(*) AS line_count, COUNT(DISTINCT order_id) AS orders,
           SUM(net_sales) AS net, SUM(contribution) AS margin_value
    FROM gold.sales
)
SELECT e.line_count-a.line_count AS lost_lines, e.orders-a.orders AS lost_orders,
       COALESCE(e.net-a.net,0) AS net_gap, COALESCE(e.net-e.costs-a.margin_value,0) AS margin_gap
FROM expected e CROSS JOIN actual a;
GO
