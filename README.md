# Retail sales data warehouse

**SQL Server, T-SQL, ETL and dimensional modeling**

How do you join six CRM and ERP extracts without losing a sale or counting it twice? This warehouse keeps one row per sales line and connects it to a single customer and product. The sample contains **60,398 lines across 27,659 distinct orders**.

[Sales analysis](https://github.com/Nitin3031/sql-sales-analytics) &nbsp; / &nbsp; [Data catalog](02_docs/data_catalog.md) &nbsp; / &nbsp; [Quality checks](04_tests)

## From raw files to a star schema

![Source systems, Bronze and Silver tables, and Gold reporting views](02_docs/data_architecture.png)

| Layer | What happens | Where to look |
| --- | --- | --- |
| Bronze | Load three CRM and three ERP files into six tables. The procedure refreshes the tables, times each load and reports errors. | [Tables](03_scripts/bronze/ddl_bronze.sql), [load procedure](03_scripts/bronze/proc_load_bronze.sql) |
| Silver | Clean customer IDs, reconcile product dates and prices, and standardize country and demographic codes. | [Tables](03_scripts/silver/ddl_silver.sql), [transformations](03_scripts/silver/proc_load_silver.sql) |
| Gold | Join profiles and locations to customers, add categories to products and look up both keys on each sales line. | [Three reporting views](03_scripts/gold/ddl_gold.sql) |

## What changed during cleaning?

- **Customers.** The CRM file has 18,494 rows. Four lack an ID. `ROW_NUMBER()` keeps the latest record for each ID, setting aside six older versions and leaving 18,484 customers.
- **Products.** The file has 397 product versions. `LEAD()` identifies the start of the next version. Selecting the open-ended version leaves 295 products. Older transactions retain their recorded prices and use the current product classification.
- **Sales.** The load checks amounts against quantity and unit price. It keeps 19 lines with no usable order date so their value of 4,992 stays in the overall total. Date-based reports exclude these lines.

![Sales fact linked to customer and product dimensions](02_docs/data_model.png)

## Run the warehouse

Use a disposable SQL Server instance. **The initialization script drops and recreates `DataWarehouse` if it exists.** The load procedures replace the contents of their respective layers. The optional Docker setup has a public example password. Keep it isolated and change the credentials before exposing the service.

1. Read the [setup guide](00_setup/SETUP%20GUIDE%20-%20read%20me%20first.pdf). For Windows, place [01_datasets](01_datasets) under `C:\sql\dwh_project\` or change the six paths in the Bronze procedure. SQL Server needs read access to those files.
2. Run [init_database.sql](03_scripts/init_database.sql). Select `DataWarehouse` for all remaining scripts.
3. Run the Bronze table script, then the Bronze procedure script. Execute `EXEC bronze.load_bronze;`.
4. Run the Silver table script, then the Silver procedure script. Execute `EXEC silver.load_silver;`. Review the [Silver checks](04_tests/quality_checks_silver.sql).
5. Create the Gold views and run the [Gold checks](04_tests/quality_checks_gold.sql). The duplicate-key and unmatched-sale queries should return no rows.

## Check the result

This query tests both joins against the original sales totals. Counting distinct orders avoids counting one purchase several times when it includes multiple products.

```sql
SELECT COUNT(*) AS sales_lines,
       COUNT(DISTINCT s.order_number) AS orders,
       SUM(s.sales_amount) AS revenue,
       SUM(CASE WHEN c.customer_key IS NULL OR p.product_key IS NULL
                THEN 1 ELSE 0 END) AS unmatched_lines
FROM gold.fact_sales AS s
LEFT JOIN gold.dim_customers AS c ON c.customer_key = s.customer_key
LEFT JOIN gold.dim_products AS p ON p.product_key = s.product_key;
```

| Sales lines | Orders | Revenue in source units | Unmatched lines |
| ---: | ---: | ---: | ---: |
| 60,398 | 27,659 | 29,356,250 | 0 |

The [requirements](02_docs/requirements.md), [data flow](02_docs/data_flow.png), [integration diagram](02_docs/data_integration.png) and [naming conventions](02_docs/naming_conventions.md) document how the sources connect.

## Earlier portfolio version

The [portfolio-v1 branch](https://github.com/Nitin3031/sql-data-warehouse/tree/portfolio-v1) preserves the Python and DuckDB version, its pricing audit and 13 validation checks.

[MIT license](LICENSE)
