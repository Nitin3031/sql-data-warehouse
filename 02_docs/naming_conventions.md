# Reading the warehouse names

Follow the same order number through the [ETL example](ETL.png) and the field names become easier to distinguish.

| Object | Convention in the SQL | Example |
| --- | --- | --- |
| Source copy | Bronze schema, source prefix, file stem | `bronze.crm_sales_details` |
| Standardized record | Same table name in Silver | `silver.crm_sales_details` |
| Batch procedure | Load followed by layer | `silver.load_silver` |
| Customer or product | Gold view with the dim prefix | `gold.dim_products` |
| Sales line | Gold view with the fact prefix | `gold.fact_sales` |

## Three keys that look alike

- `sls_prd_key` is the SKU from the order line, such as `TI-M823`. It joins to `product_number`.
- `product_id` identifies one CRM catalog record. A single SKU can have several records with different start dates.
- `product_key` is the numeric key generated in the current Gold view. It connects sales to the product dimension within the same snapshot.

Use `order_number` to count purchases and the combination of order number and product key to check line uniqueness in this extract. Do not reuse generated keys to compare two separately refreshed snapshots. See the [field guide](data_catalog.md).
