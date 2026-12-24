USE [RoastlineWarehouse];
GO
-- One manifest entry per attempt, including failures and file replays.
CREATE TABLE audit.loads (
    run_id int IDENTITY PRIMARY KEY,
    feed_name varchar(12) NOT NULL,
    fingerprint varbinary(32),
    started_at datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
    ended_at datetime2, outcome varchar(14) NOT NULL,
    received int, inserted_rows int, updated_rows int, rejected_rows int, ignored_rows int,
    error_detail nvarchar(2048)
);
CREATE TABLE bronze.crm_cust_info (buyer_id int NOT NULL, customer_ref varchar(24) NOT NULL);
CREATE TABLE bronze.crm_prd_info (sku int NOT NULL, item varchar(70) NOT NULL);
CREATE TABLE bronze.erp_customer_location (external_ref varchar(24) NOT NULL, city varchar(40) NOT NULL);
CREATE TABLE bronze.erp_product_category (item_ref varchar(20) NOT NULL, family varchar(24) NOT NULL);
CREATE TABLE bronze.crm_sales_details (
    run_id int NOT NULL REFERENCES audit.loads(run_id),
    src_row int NOT NULL, line_id int NOT NULL, revision int NOT NULL,
    order_id int NOT NULL, sold_on date NOT NULL, buyer_id int NOT NULL,
    sku int NOT NULL, channel varchar(20) NOT NULL, units int NOT NULL,
    returned int NOT NULL, price int NOT NULL, cost int NOT NULL,
    discount int NOT NULL, fee int NOT NULL,
    PRIMARY KEY (run_id, src_row)
);
CREATE TABLE bronze.erp_sales_changes (
    run_id int NOT NULL REFERENCES audit.loads(run_id),
    src_row int NOT NULL, line_id int NOT NULL, revision int NOT NULL,
    order_id int NOT NULL, sold_on date NOT NULL, buyer_id int NOT NULL,
    sku int NOT NULL, channel varchar(20) NOT NULL, units int NOT NULL,
    returned int NOT NULL, price int NOT NULL, cost int NOT NULL,
    discount int NOT NULL, fee int NOT NULL,
    PRIMARY KEY (run_id, src_row)
);
GO
CREATE OR ALTER VIEW bronze.events AS
SELECT * FROM bronze.crm_sales_details
UNION ALL
SELECT * FROM bronze.erp_sales_changes;
GO
