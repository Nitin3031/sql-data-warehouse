# Roastline · Incremental sales warehouse

**How do you correct a September sale when the refund arrives in October?** A date-only filter can miss the refund. Appending every row counts the original sale twice. This SQL Server warehouse stores both revisions and sends just the latest valid version to reporting.

![Two feeds, 39,248 input rows, 39,185 current lines and 20,595 orders](docs/pipeline.png)

Roastline is a fictional Indian coffee retailer. The [data generator](tools/generate.py) produces two years of transactions, a product catalog and buyer profiles from a fixed seed. All amounts are whole rupees. The [companion analysis](https://github.com/Nitin3031/sql-sales-analytics) uses the resulting sales lines to compare margins and customer retention.

## Follow one correction

On 21 September 2025, a customer paid ₹441 for a bag of coffee after a ₹49 discount. The next feed included a full refund for that item. Under the model's assumptions the seller absorbs the ₹245 cost and ₹71 fee.

![A line originally contributing 125 rupees now contributes negative 316 rupees after a full refund](docs/refund.png)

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

## Run in a few minutes

The portable path uses Python 3.12 and DuckDB. Run these commands in this repository's root. No server or account is required.

```sh
python -m pip install -r requirements.txt
python run.py
python test_pipeline.py -v
```

The first run creates `out/roastline.duckdb` and exports [the sales dataset](https://github.com/Nitin3031/sql-sales-analytics/blob/main/data/sales.csv) locally as `out/sales.csv`. Run `python run.py` again to check that both feeds are skipped. To inspect each delivery separately in a fresh checkout, use `python run.py --feed data/history.csv` followed by `python run.py --feed data/changes.csv`.

| Input | Received | New lines | Updated | Rejected | Ignored |
| --- | ---: | ---: | ---: | ---: | ---: |
| History through September 2025 | 29,736 | 29,736 | 0 | 0 | 0 |
| Q4 changes | 9,512 | 9,449 | 49 | 5 | 9 |

Of the 9,449 new lines in Q4, **134 belong to older orders**. An arrival-based load catches those records even though the purchase dates precede the cutoff.

### SQL Server path

Use a new, empty development database named `RoastlineLab`, SQL Server 2019 or later, Windows authentication and Microsoft ODBC Driver 18. Create the database in SSMS before running these commands from the project folder. Substitute your instance name if it differs.

```powershell
python -m pip install -r requirements-sqlserver.txt
python run.py --server ".\SQLEXPRESS" --install
python run.py --server ".\SQLEXPRESS"
```

Use `--install` once. If a local development instance uses a self-signed certificate, the optional `--trust-local-cert` flag is available for that instance. Input travels through parameterized JSON, so the database service does not need access to folders on the client. [Inspection queries](sql/04_inspect.sql) show individual errors and revisions. Run the [sample checks](sql/05_verify.sql) in SSMS after both deliveries.

## What the pipeline checks

1. **Identify the delivery.** A content fingerprint prevents an identical file from loading again. A failed delivery can be retried.
2. **Validate before ranking.** [The classification view](sql/02_views.sql) checks keys, quantities, refunds, discounts and amounts. A newer invalid row cannot supersede a valid one. Rejected rows retain a source row number.
3. **Apply the changes.** [The T-SQL procedure](sql/03_load_feed.sql) locks the load, materializes the decisions and updates only newer revisions. It inserts new lines in the same transaction.
4. **Reconcile the output.** Split orders or differences in line count, distinct orders, net sales or contribution roll back the entire batch. The failed attempt remains visible in `audit.loads`.

[Table definitions](sql/01_tables.sql) · [Field guide and assumptions](docs/contract.md) · [Automated tests](test_pipeline.py)

## Verification

The tests rebuild the expected money totals from the CSV inputs, force a broken order, retry that failure and replay successful batches. The included sample reconciles to **₹34,263,551 in net sales** and **₹10,650,365 in contribution**.

The portable runner executes the shared views with a DuckDB transaction in Python. The SQL Server path uses a stored procedure, a transaction-scoped application lock and native error handling. The SQL Server files passed syntax checks with Microsoft ScriptDom. The automated execution tests ran on DuckDB.
