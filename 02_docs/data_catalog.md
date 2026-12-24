# Roastline data catalog

All identifiers and transactions are simulated. The six files contain 2024 and 2025 retail data in whole Indian rupees. The CSVs use LF line endings, one header and no embedded commas or line breaks.

| File | Rows | Purpose |
| --- | ---: | --- |
| [Customer profiles](../01_datasets/source_crm/cust_info.csv) | 6,400 | Buyer ID and customer reference |
| [Products](../01_datasets/source_crm/prd_info.csv) | 24 | SKU and item name |
| [Initial sales](../01_datasets/source_crm/sales_details.csv) | 29,736 | First delivery through September 2025 |
| [Customer locations](../01_datasets/source_erp/customer_location.csv) | 6,400 | Normalized customer reference and city |
| [Product categories](../01_datasets/source_erp/product_category.csv) | 24 | SKU reference and product family |
| [Sales changes](../01_datasets/source_erp/sales_changes.csv) | 9,512 | New lines, revised returns, duplicates and invalid rows |

## Sales records

| Column | Definition |
| --- | --- |
| source_row | Position in the CSV, counting the header as row one. Stored as `src_row`. |
| line_id, revision | Stable sales line and its version. The latest valid version wins. |
| order_id, sold_on | Basket identifier and original sale date |
| buyer_id, sku | References to the customer and product dimensions |
| channel | Store, Web or Marketplace |
| units, returned | Units sold and quantity refunded. Refunds cover all the units on a line. |
| price, cost | Selling price and product cost per unit |
| discount, fee | Line discount and nonrefundable channel fee |

## Gold views

The [star schema](data_model.png) joins `gold.fact_sales` to `gold.dim_customers` on buyer_id and `gold.dim_products` on sku. Each dimension has one row per key. The view `gold.sales` includes item, family and city.

List value equals units multiplied by price. Net sales deduct the line discount and any full refund. Contribution deducts cost multiplied by units plus the channel fee from net sales. The seller absorbs both costs on returns. Fixed overhead, customer acquisition and delivery are excluded.

## Load behavior

Each file has a content fingerprint. When a file has already been staged or processed successfully, another attempt is recorded as skipped. The first load reads the four fixed lookup files. Silver ranks valid rows within each run by descending revision, with source row breaking ties. Equal or older revisions already in Silver are ignored.

Quarantined records remain available by joining `audit.rejections` to `bronze.events` on run_id and src_row. A malformed typed CSV stops staging. A cross-buyer order fails Silver promotion and leaves the Bronze delivery available for investigation. A failed file can be retried.
