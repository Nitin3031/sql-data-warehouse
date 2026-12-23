# Retail sales warehouse

Can six CRM and ERP exports be joined without losing orders or counting revenue twice?

The finished star schema preserves **60,398 sales lines across 27,659 orders**. Correcting 23 inconsistent or missing line totals increased the sales total by **748** in the dataset's currency units. Another 12 lines needed a unit price but already had a usable total.

```mermaid
flowchart LR
  C[CRM customers] --> D[Customer dimension]
  E[ERP profiles and locations] --> D
  P[CRM products] --> I[Product dimension]
  K[ERP categories] --> I
  S[CRM sales] --> F[Sales fact]
  D -->|customer ID| F
  I -->|SKU| F
  F --> R[Sales detail and audit reports]
```

## How the warehouse handles imperfect inputs

| Issue | Decision | Check on the reference data |
|---|---|---|
| Duplicate customer IDs | Retain the latest dated row with `ROW_NUMBER()`. Keep superseded rows available for audit. | 18,494 rows yield 18,484 customers, 6 earlier versions and 4 missing IDs. |
| Inconsistent account codes | Remove the ERP prefix or embedded hyphen before joining. Map country aliases to a standard label. | 337 customers have no usable country and remain in an Unknown group. |
| Multiple product versions | Use the most recent catalog record for each SKU. Keep the transaction price separate from catalog attributes. | 397 versions resolve to 295 SKUs. |
| Pricing errors | Prefer positive unit price times units. If the price is unusable, derive it from a positive reported total. Keep both reported fields. | 35 rows require a correction. |
| Unusable order dates | Keep the original row and leave its date null. | 19 rows, worth 4,992, stay in the ledger. |

These rules assume a purchases-only extract. A returns feed would require a return indicator before changing negative values. The current catalog describes historical sales using today's classification. It cannot answer what a product was called on a past order date.

## Trace a correction

```sql
SELECT order_number, sku, units, reported_price, unit_price,
       reported_amount, revenue, price_action
FROM retail_wh.fact_sales
WHERE price_action <> 'Unchanged'
ORDER BY order_number, sku;
```

The fact table has one row per order number and SKU in this snapshot. The checks reject duplicate pairs and confirm that the dimension joins preserve both line count and revenue. The reporting view excludes customer names and dates of birth.

## Run the analysis

From the repository directory, use Python 3.10 or newer in a virtual environment.

```sh
python -m pip install -r requirements.txt
python run.py
```

The first run downloads the CSVs listed in [sources.json](sources.json) from pinned Git commits and verifies each SHA-256 checksum. The runner caches inputs locally, runs [model.sql](model.sql), executes [13 checks](checks.sql) and prints the [reports](reports.sql). A failed check rolls back the database changes. Later DuckDB runs can work offline. Open `.cache/portfolio.duckdb` to explore the `retail_wh` schema.

### SQL Server option

The source queries use T-SQL. The local DuckDB runner adapts the view declaration and date interval syntax. For SQL Server 2019 or newer, install `pyodbc` and Microsoft ODBC Driver 18, set `PORTFOLIO_ODBC` to a connection string for a scratch database and run `python run.py --sql-server`. Use an account with permission to create schemas, tables and views. This option refuses to overwrite an existing `retail_wh` schema. The reference results below were tested with DuckDB 1.5.6.

## Revenue reconciliation

| Price action | Lines | Raw amount | Corrected amount | Change |
|---|---:|---:|---:|---:|
| Unchanged | 60,363 | 29,352,489 | 29,352,489 | 0 |
| Rebuilt total | 23 | 205 | 953 | +748 |
| Derived price | 12 | 2,808 | 2,808 | 0 |
| **Total** | **60,398** | **29,355,502** | **29,356,250** | **+748** |

Missing raw amounts contribute zero to this comparison only. Inspect `retail_wh.customer_versions` for earlier records and `retail_wh.sales_detail` for analysis by country, category or product.

The [sales analysis](https://github.com/Nitin3031/sql-sales-analytics) explores what changed in the order mix and how to handle undated lines in yearly reporting.
