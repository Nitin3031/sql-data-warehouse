# Retail sales warehouse in SQL Server

**Can six CRM and ERP files become a single sales model without losing an order or counting a sale twice?** The finished warehouse has 60,398 sales lines across 27,659 orders. Every line matches a customer and a product. The joins preserve all 29,356,250 in recorded sales after cleaning.

![Warehouse architecture from six CSV files through Bronze and Silver into three Gold views](02_docs/data_architecture.png)

[Setup guide](00_setup/SETUP%20GUIDE%20-%20read%20me%20first.pdf) &nbsp; / &nbsp; [Star schema](02_docs/data_model.png) &nbsp; / &nbsp; [Data dictionary](02_docs/data_catalog.md) &nbsp; / &nbsp; [Sales analysis](https://github.com/Nitin3031/sql-sales-analytics)

## Trace an order through the pipeline

On order **SO58335**, the CRM recorded two tires at 35 each but stored 35 as the line total. The bike on the same order was correct. Keeping the raw row makes it possible to see precisely why the order total changes.

![Before and after values for a bike and two tires. The corrected order total is 2,365.](02_docs/ETL.png)

The [Silver procedure](03_scripts/silver/proc_load_silver.sql) checks whether quantity and unit price agree with the amount. Across the extract, 23 sales totals needed correction. This comparison reproduces the two lines above.

```sql
SELECT b.sls_ord_num AS order_number, b.sls_prd_key AS sku,
       b.sls_quantity AS units, b.sls_price AS unit_price,
       b.sls_sales AS raw_amount, s.sls_sales AS clean_amount
FROM bronze.crm_sales_details AS b
JOIN silver.crm_sales_details AS s
  ON s.sls_ord_num = b.sls_ord_num
 AND s.sls_prd_key = b.sls_prd_key
WHERE b.sls_ord_num = 'SO58335'
ORDER BY sku;
```

The order number and SKU together identify a line in this extract. For a source that repeats the same SKU within an order, use a line ID. For returns, check the transaction type before recalculating negative amounts.

## Decisions behind the model

| Issue | SQL rule | Result |
| --- | --- | --- |
| Several rows describe one customer | Exclude null IDs and use `ROW_NUMBER()` to retain the latest record per ID. | 18,494 input rows become 18,484 customers. Four rows lacked an ID and six were older versions. |
| Product dates overlap or run backward | Use `LEAD()` to derive the next start date and end the earlier version one day before it. | 397 versions resolve to 295 current products. Historical sales carry the current classification. |
| A location or profile uses a different customer code | Normalize ERP identifiers before the left joins. Retain customers without a location. | 337 buyers remain in the unknown country group. |
| An order date is unusable | Keep the line with a null date. | 19 lines worth 4,992 stay in all-time sales but drop out of calendar reports. |

Follow the [six source paths](02_docs/data_flow.png), inspect the [key conversions](02_docs/data_integration.png) or read the [worked examples](02_docs/Project_Notes_Sketches.pdf).

## Run the warehouse

**Use an isolated SQL Server instance.** The [initialization script](03_scripts/init_database.sql) drops and recreates `DataWarehouse` if it already exists. The load procedures replace the contents of their layers. For Docker, change the sample password and restrict the port to localhost before starting the container.

1. Follow the [Windows or Mac setup guide](00_setup/SETUP%20GUIDE%20-%20read%20me%20first.pdf). On Windows the [Bronze loader](03_scripts/bronze/proc_load_bronze.sql) expects `C:\sql\dwh_project\01_datasets\`. Change its six paths if needed.
2. Run the initialization script. Select `DataWarehouse` for every remaining file.
3. Create the [Bronze tables](03_scripts/bronze/ddl_bronze.sql) and [load procedure](03_scripts/bronze/proc_load_bronze.sql), then run `EXEC bronze.load_bronze;`.
4. Create the [Silver tables](03_scripts/silver/ddl_silver.sql) and [load procedure](03_scripts/silver/proc_load_silver.sql), then run `EXEC silver.load_silver;`. Inspect the [Silver checks](04_tests/quality_checks_silver.sql).
5. Build the [Gold views](03_scripts/gold/ddl_gold.sql) and run the [Gold checks](04_tests/quality_checks_gold.sql). Each duplicate or missing-key check should return zero rows.

## Check what the joins preserved

```sql
SELECT COUNT(*) AS lines, COUNT(DISTINCT s.order_number) AS orders,
       SUM(s.sales_amount) AS revenue,
       SUM(CASE WHEN c.customer_key IS NULL OR p.product_key IS NULL
                THEN 1 ELSE 0 END) AS unmatched_lines
FROM gold.fact_sales AS s
LEFT JOIN gold.dim_customers AS c ON c.customer_key = s.customer_key
LEFT JOIN gold.dim_products AS p ON p.product_key = s.product_key;
```

| Lines | Orders | Revenue in source units | Unmatched lines |
| ---: | ---: | ---: | ---: |
| 60,398 | 27,659 | 29,356,250 | 0 |

The [project brief](02_docs/requirements.md), [acceptance criteria](02_docs/Project_Requirements.pdf), [layer reference](02_docs/data_layers.pdf) and [naming guide](02_docs/naming_conventions.md) describe the scope. The [earlier Python and DuckDB version](https://github.com/Nitin3031/sql-data-warehouse/tree/portfolio-v1) remains available for comparison.

[MIT license](LICENSE)
