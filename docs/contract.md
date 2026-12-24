# Sales data contract

## Inputs

The generator uses seed 314159. It starts with 6,400 fictional buyer IDs across six cities and 24 items in four families. Customers receive a preferred channel and a repeat-purchase probability. Transactions include multiple quantities, yearly changes in buyer acquisition, channel-specific fees and discounts. No names, contact details or real transactions appear in the data.

Run `python tools/generate.py` to regenerate the four CSVs from the repository root. This replaces the bundled input files. Keep the supplied inputs to reproduce the documented figures. Use a new output directory or a new checkout for a different simulation.

| File | Key | What one row represents |
| --- | --- | --- |
| buyers.csv | buyer_id | A customer profile with a fixed home city |
| catalog.csv | sku | A sellable product with an item name and family |
| history.csv | line_id, revision | An initial line snapshot dated before 1 October 2025 |
| changes.csv | line_id, revision | A newly delivered snapshot, possibly backdated or repeated |

The two sales files share a fixed column order. A snapshot includes all the values needed for a line. There is no separate decrement event. Deleting an item from a later file has no effect. The two lookups are insert-only in this example.

## Storage model

| Object | Grain and keys |
| --- | --- |
| audit.loads | One attempt, identified by run_id. A skipped attempt has no row counts. |
| bronze.events | One delivered row per run_id and src_row. The header occupies row 1. |
| audit.rejections | One reason per rejected source row, joined back by run_id and src_row. |
| silver.lines | Latest valid record per line_id with its source run_id. |
| gold.fact_sales | One current line. buyer_id and sku reference the two dimensions. |
| gold.dim_customer, gold.dim_product | One row per buyer or product. |
| gold.sales | Descriptive export combining a line with the customer city, item and family. |

A sale has one order_id, buyer_id, sold_on and channel per basket. Products may repeat in a basket. The independent line_id prevents those items from collapsing into one row. Within a batch the highest valid revision wins, with the last source row breaking ties. Across batches equal or older revisions are ignored. Producers must increment revision whenever a line changes.

## Financial definitions

- List value equals units multiplied by the original unit price. Cost is the unit cost at sale.
- The line discount applies once. A refund returns the full discounted value for a line. Partial returns are outside this model.
- Net sales equal list value less discounts and refunds. Contribution also deducts units multiplied by cost and the original channel fee.
- The generator rounds discounts and fees to the nearest rupee, with half rupees rounded up. Web, Store and Marketplace charge 3%, 1% and 16% respectively on the discounted sale.
- The inventory cost and channel fee remain on returned items. All adjustments are attributed back to the sale date. No overhead, paid acquisition, logistics or tax is included.

## Failure boundaries

Business-rule exceptions enter quarantine. An unknown SKU, for example, is visible in both Bronze and the reject log. Unparseable dates and values that cannot fit the typed schema fail the delivery. An inconsistency across an order or a failed reconciliation rolls back changes and leaves a failure record. The single-writer portable runner is intended for a local exercise. SQL Server serializes cooperating writers inside the stored procedure.

The SQL Server version enforces the reference between Bronze events and the audit run. DuckDB does not support this cross-schema constraint, so the test suite checks for orphaned events. The sample sends a whole feed as JSON on SQL Server. Large production feeds would require chunking or a bulk staging process.
