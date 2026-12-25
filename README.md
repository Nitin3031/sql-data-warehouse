# Roastline · Incremental sales warehouse

**How do you correct a September sale when the refund arrives in October?** A date-only filter can miss the refund. Appending every row counts the original sale twice. This SQL Server warehouse stores both revisions and sends just the latest valid version to reporting.

![Two feeds, 39,248 input rows, 39,185 current lines and 20,595 orders](02_docs/data_architecture.png)

Roastline is a fictional Indian coffee retailer. The [six CRM and ERP files](01_datasets) contain simulated buyers, products and orders for 2024 and 2025. All amounts are whole rupees. The [companion analysis](https://github.com/Nitin3031/sql-sales-analytics) uses the resulting sales lines to compare margins and customer retention.

## Follow one correction

On 21 September 2025, a customer paid ₹441 for a bag of coffee after a ₹49 discount. The next feed included a full refund for that item. Under the model's assumptions the seller absorbs the ₹245 cost and ₹71 fee.

![A line originally contributing 125 rupees now contributes negative 316 rupees after a full refund](02_docs/ETL.png)

```sql
SELECT e.line_id, e.revision, e.returned, e.price, e.discount,
       e.cost, e.fee, l.feed_name
FROM bronze.events AS e
JOIN audit.loads AS l ON l.run_id = e.run_id
WHERE e.line_id = 28771
ORDER BY e.revision;

SELECT line_id, net_sales, contribution
FROM gold.fact_sales WHERE line_id = 28771;
```

The sales fact assigns the correction to the original sale date. It answers how much the September order ultimately contributed. A cash-flow report would require a separate refund date.

## Run the project in SQL Server

Use SQL Server 2019 or later with SQL Server Management Studio (SSMS). The [setup guide](00_setup/SETUP%20GUIDE%20-%20read%20me%20first.pdf) includes an optional Docker setup. Use an empty database named `RoastlineWarehouse` or let the initialization script create it. SQL Server needs permission to read the CSVs and the login needs bulk import access.

1. Run [init_database.sql](03_scripts/init_database.sql) once to prepare the database and schemas.
2. Run [Bronze tables](03_scripts/bronze/ddl_bronze.sql), then [Bronze loader](03_scripts/bronze/proc_load_bronze.sql).
3. Run [Silver tables and rules](03_scripts/silver/ddl_silver.sql), then [Silver loader](03_scripts/silver/proc_load_silver.sql).
4. Create the [Gold views](03_scripts/gold/ddl_gold.sql).
5. In SSMS, set the folder below to the **server-side** location of `01_datasets`. Keep the two source subfolders intact. The included Docker setup uses `/input`.

```sql
USE RoastlineWarehouse;
DECLARE @root nvarchar(1600) = N'C:\sql\sql-data-warehouse\01_datasets';
EXEC bronze.load_bronze @root, 'history';
EXEC silver.load_silver;
EXEC bronze.load_bronze @root, 'changes';
EXEC silver.load_silver;
```

6. Run [Silver checks](04_tests/quality_checks_silver.sql) and [Gold checks](04_tests/quality_checks_gold.sql). To test a replay, repeat just the delivery block and the two checks.

## What changed on the second delivery?

| Input | Received | Inserted | Updated | Rejected | Ignored |
| --- | ---: | ---: | ---: | ---: | ---: |
| History | 29,736 | 29,736 | 0 | 0 | 0 |
| Q4 changes | 9,512 | 9,449 | 49 | 5 | 9 |

Of the new lines, **134 belong to earlier orders**. Filtering solely by order date would lose those sales. The loader checks whether it has seen the file and compares the revision number for each line. A rejected input keeps its source row and reason.

![Sales fact and its two dimensions](02_docs/data_model.png)

## Verification

On SQL Server Express, both deliveries produced 39,185 current lines and 20,595 orders. Net sales reached **₹34,263,551**, with **₹10,650,365** left after product costs and fees. Replaying both deliveries added no sales.

### What happens if an order has two buyers?

After loading both sample deliveries, select `RoastlineWarehouse` in a new SSMS query window and run the [split-order rollback test](04_tests/test_split_order_rollback.sql). It stages two valid lines for order 900001 with the same date and channel but different buyers.

I ran the test twice on SQL Server Express. Both times, Silver raised error `51003`, rolled back both lines and recorded the failure in `audit.loads`. The test confirmed that the Gold line count, order count, net sales and contribution stayed the same. It then removed its test rows, including the temporary audit entry.

[Business requirements](02_docs/requirements.md) · [Data catalog](02_docs/data_catalog.md) · [Naming conventions](02_docs/naming_conventions.md) · [Source flow](02_docs/data_flow.png) · [Key mapping](02_docs/data_integration.png) · [Worked examples](02_docs/Project_Notes_Sketches.pdf)

## Credits

I learned the Bronze, Silver and Gold warehouse design from Baraa Khatib Salkini’s Udemy course and his [SQL Data Warehouse project](https://github.com/DataWithBaraa/sql-data-warehouse-project). I built the Roastline warehouse with AI assistance for the simulated data, SQL loaders, tests and documentation.
