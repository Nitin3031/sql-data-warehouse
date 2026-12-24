-- Materialize this view inside the loader BEFORE changing silver.lines.
-- An invalid late revision cannot displace a valid earlier observation.
CREATE VIEW bronze.assessed AS
WITH checked AS (
    SELECT e.*,
        CASE WHEN e.line_id <= 0 OR e.order_id <= 0 OR e.revision < 1 THEN 'invalid key'
             WHEN b.buyer_id IS NULL THEN 'unknown buyer'
             WHEN p.sku IS NULL THEN 'unknown item'
             WHEN e.channel NOT IN ('Web','Store','Marketplace') THEN 'invalid channel'
             WHEN e.units < 1 OR e.units > 100 THEN 'invalid quantity'
             WHEN e.returned NOT IN (0, e.units) THEN 'unsupported refund'
             WHEN e.cost < 0 OR e.price <= 0 OR e.fee < 0 THEN 'invalid amount'
             WHEN e.discount < 0 OR e.discount > CAST(e.units AS bigint)*e.price THEN 'invalid discount'
        END AS reason
    FROM bronze.events e
    LEFT JOIN silver.buyers b ON e.buyer_id = b.buyer_id
    LEFT JOIN silver.catalog p ON e.sku = p.sku
), ranked AS (
    SELECT *, ROW_NUMBER() OVER (
        PARTITION BY run_id, line_id
        ORDER BY CASE WHEN reason IS NULL THEN 0 ELSE 1 END, revision DESC, src_row DESC
    ) AS priority_no
    FROM checked
)
SELECT r.*,
    CASE WHEN r.reason IS NOT NULL THEN 'reject'
         WHEN r.priority_no > 1 OR r.revision <= l.revision THEN 'ignore'
         WHEN l.line_id IS NULL THEN 'insert'
         ELSE 'update' END AS decision
FROM ranked r LEFT JOIN silver.lines l ON r.line_id = l.line_id;
GO
-- A basket must have exactly one buyer, date and channel. An inconsistent batch rolls back.
CREATE VIEW audit.split_orders AS
SELECT order_id FROM silver.lines GROUP BY order_id
HAVING MIN(buyer_id) <> MAX(buyer_id) OR MIN(sold_on) <> MAX(sold_on) OR MIN(channel) <> MAX(channel);
GO
CREATE VIEW gold.dim_product AS SELECT sku, item, family FROM silver.catalog;
GO
CREATE VIEW gold.dim_customer AS SELECT buyer_id, city FROM silver.buyers;
GO
-- One row per order line. Costs and payment fees are not recovered on returns.
CREATE VIEW gold.fact_sales AS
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
CREATE VIEW gold.sales AS
SELECT f.*, b.city, p.family, p.item
FROM gold.fact_sales f
JOIN gold.dim_customer b ON f.buyer_id = b.buyer_id
JOIN gold.dim_product p ON f.sku = p.sku;
GO
-- Reconcile from source components independently of the Gold formulas.
CREATE VIEW audit.reconciliation AS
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
