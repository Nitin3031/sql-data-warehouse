# Gold reporting fields

[Sales model](data_model.png) / [Key mapping](data_integration.png) / [Source lineage](data_flow.png)

## gold.fact_sales

One row is one sales line. A basket containing three different products contributes three rows. Use `COUNT(DISTINCT order_number)` for orders and `SUM(quantity)` for units.

| Fields | Meaning | Reporting choice |
| --- | --- | --- |
| `order_number` | Order identifier from the CRM | Can repeat across products. |
| `customer_key`, `product_key` | Keys from the two Gold views | Check both for missing matches after each refresh. |
| `order_date`, `shipping_date`, `due_date` | Dates parsed from the three source codes | Filter on the date appropriate to the question. 19 lines lack an order date. |
| `sales_amount` | Cleaned line value | Sum directly. Multiplying by quantity again overstates revenue. |
| `quantity`, `price` | Units sold and per-unit selling price | Use a decimal result when calculating a weighted price. |

## gold.dim_customers

One current row per CRM customer ID. For each CRM number the view looks up a profile and a country in the two ERP sources.

| Fields | Meaning |
| --- | --- |
| `customer_key` | Generated key used by the sales view within this snapshot. |
| `customer_id`, `customer_number` | Numeric CRM ID for sales matching and customer code for ERP matching. |
| `first_name`, `last_name` | Trimmed names. Use keys to group customers because names can repeat. |
| `country`, `marital_status`, `gender` | Standardized labels. A known CRM gender takes precedence over ERP. |
| `birthdate`, `create_date` | ERP birth date and CRM record creation date. A future birth date becomes null. |

## gold.dim_products

One open-ended version per SKU. The view looks up the category in ERP and retains the current product attributes.

| Fields | Meaning |
| --- | --- |
| `product_key`, `product_id`, `product_number` | Snapshot key, CRM version ID and sales SKU. See [key definitions](naming_conventions.md). |
| `product_name`, `product_line` | Product description and expanded line label. |
| `category_id`, `category`, `subcategory`, `maintenance` | Category lookup key and ERP classification fields. |
| `cost`, `start_date` | Current cost and version start date. Missing costs become zero in Silver. Historical margin cannot be inferred from this field alone. |

The three objects are SQL views. The [Gold checks](../04_tests/quality_checks_gold.sql) test their logical relationships after loading.
