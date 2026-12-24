USE [RoastlineWarehouse];
GO
CREATE TABLE silver.crm_cust_info (buyer_id int PRIMARY KEY, customer_ref varchar(24) NOT NULL UNIQUE);
CREATE TABLE silver.crm_prd_info (sku int PRIMARY KEY, item varchar(70) NOT NULL);
CREATE TABLE silver.erp_customer_location (
    buyer_id int PRIMARY KEY REFERENCES silver.crm_cust_info(buyer_id), city varchar(40) NOT NULL
);
CREATE TABLE silver.erp_product_category (
    sku int PRIMARY KEY REFERENCES silver.crm_prd_info(sku), family varchar(24) NOT NULL
);
CREATE TABLE silver.lines (
    line_id int PRIMARY KEY, revision int NOT NULL, order_id int NOT NULL, sold_on date NOT NULL,
    buyer_id int NOT NULL REFERENCES silver.crm_cust_info(buyer_id),
    sku int NOT NULL REFERENCES silver.crm_prd_info(sku), channel varchar(20) NOT NULL,
    units int NOT NULL, returned int NOT NULL, price int NOT NULL, cost int NOT NULL,
    discount int NOT NULL, fee int NOT NULL, run_id int NOT NULL REFERENCES audit.loads(run_id)
);
CREATE TABLE audit.rejections (
    run_id int NOT NULL REFERENCES audit.loads(run_id), src_row int NOT NULL, reason varchar(40) NOT NULL,
    PRIMARY KEY (run_id, src_row)
);
GO
-- Materialize this view inside the loader BEFORE changing silver.lines.
-- An invalid late revision cannot displace a valid earlier observation.
CREATE OR ALTER VIEW bronze.assessed AS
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
    LEFT JOIN silver.crm_cust_info b ON e.buyer_id = b.buyer_id
    LEFT JOIN silver.crm_prd_info p ON e.sku = p.sku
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
CREATE OR ALTER VIEW audit.split_orders AS
SELECT order_id FROM silver.lines GROUP BY order_id
HAVING MIN(buyer_id) <> MAX(buyer_id) OR MIN(sold_on) <> MAX(sold_on) OR MIN(channel) <> MAX(channel);
GO
