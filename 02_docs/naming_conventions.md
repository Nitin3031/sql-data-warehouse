# Naming conventions

Schemas and object names use lowercase words separated by underscores.

| Pattern | Meaning | Example |
| --- | --- | --- |
| bronze.crm_ or bronze.erp_ | Source system plus entity | `bronze.crm_sales_details` |
| silver | Validated identifiers and current records | `silver.lines` |
| gold.dim_ | Descriptive lookup | `gold.dim_products` |
| gold.fact_ | Measurable event | `gold.fact_sales` |
| audit | Load attempts, rejects and reconciliations | `audit.loads` |
| ddl_ | Table and view definitions | `ddl_silver.sql` |
| proc_load_ | Import or transformation procedure | `proc_load_bronze.sql` |

The column `line_id` identifies a sale item across revisions. The order identifier can repeat across lines and the same SKU can appear more than once. Use `run_id` with `src_row` to locate a source record within one delivery.
