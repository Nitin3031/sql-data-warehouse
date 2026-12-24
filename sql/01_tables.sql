-- One-time install in an empty project database. Inputs are fully typed snapshots.
CREATE SCHEMA audit;
GO
CREATE SCHEMA bronze;
GO
CREATE SCHEMA silver;
GO
CREATE SCHEMA gold;
GO
CREATE TABLE audit.loads (
    run_id varchar(36) PRIMARY KEY, feed_name varchar(80) NOT NULL,
    fingerprint char(64) NOT NULL, started_at datetime2 NOT NULL,
    ended_at datetime2, outcome varchar(12) NOT NULL,
    received int, inserted_rows int, updated_rows int, rejected_rows int, ignored_rows int,
    error_detail varchar(2048)
);
CREATE TABLE silver.buyers (buyer_id int PRIMARY KEY, city varchar(40) NOT NULL);
CREATE TABLE silver.catalog (sku int PRIMARY KEY, item varchar(70) NOT NULL, family varchar(24) NOT NULL);
CREATE TABLE bronze.events (
    run_id varchar(36) NOT NULL REFERENCES audit.loads(run_id), src_row int NOT NULL,
    line_id int NOT NULL, revision int NOT NULL, order_id int NOT NULL, sold_on date NOT NULL,
    buyer_id int NOT NULL, sku int NOT NULL, channel varchar(20) NOT NULL,
    units int NOT NULL, returned int NOT NULL, price int NOT NULL, cost int NOT NULL,
    discount int NOT NULL, fee int NOT NULL, PRIMARY KEY (run_id, src_row)
);
CREATE TABLE silver.lines (
    line_id int PRIMARY KEY, revision int NOT NULL, order_id int NOT NULL, sold_on date NOT NULL,
    buyer_id int NOT NULL REFERENCES silver.buyers(buyer_id),
    sku int NOT NULL REFERENCES silver.catalog(sku), channel varchar(20) NOT NULL,
    units int NOT NULL, returned int NOT NULL, price int NOT NULL, cost int NOT NULL,
    discount int NOT NULL, fee int NOT NULL, run_id varchar(36) NOT NULL
);
CREATE TABLE audit.rejections (
    run_id varchar(36) NOT NULL, src_row int NOT NULL, reason varchar(40) NOT NULL,
    PRIMARY KEY (run_id, src_row)
);
GO
