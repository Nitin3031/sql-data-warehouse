"""Run the warehouse on DuckDB or a dedicated SQL Server database."""
import argparse
import csv
import hashlib
import json
import re
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parent
DATA = ROOT / "data"
OUT = ROOT / "out"


def install(con, sqlserver):
    for name in ("01_tables", "02_views", "03_load_feed") if sqlserver else ("01_tables", "02_views"):
        text = (ROOT / "sql" / (name + ".sql")).read_text(encoding="utf-8")
        if not sqlserver:
            text = text.replace("datetime2", "TIMESTAMP")
            # DuckDB cannot enforce a foreign key across schemas. The loader writes
            # the parent first and tests verify the event-to-run relationship.
            text = text.replace(" REFERENCES audit.loads(run_id)", "")
        for statement in re.split(r"(?im)^GO\s*$", text):
            if statement.strip():
                con.execute(statement)


def run_duck(con, feed, run_id, fingerprint):
    """Local equivalent of the T-SQL transaction. The classification and fact SQL are shared."""
    con.execute("""INSERT INTO audit.loads(run_id,feed_name,fingerprint,started_at,outcome)
                   VALUES (?,?,?,current_timestamp,'running')""", [run_id, feed.name, fingerprint])
    con.execute("BEGIN")
    try:
        if con.execute("SELECT 1 FROM audit.loads WHERE fingerprint=? AND outcome='ok'",
                       [fingerprint]).fetchone():
            con.execute("UPDATE audit.loads SET outcome='skipped',ended_at=current_timestamp WHERE run_id=?",
                        [run_id])
            con.execute("COMMIT")
            return
        for name, key in (("buyers", "buyer_id"), ("catalog", "sku")):
            con.execute(f"""INSERT INTO silver.{name} SELECT * FROM read_csv(?,header=true)
                            ON CONFLICT ({key}) DO NOTHING""", [str(DATA / (name + ".csv"))])
        con.execute("""INSERT INTO bronze.events
                       SELECT ?,ordinality+1, * EXCLUDE (ordinality)
                       FROM read_csv(?,header=true,all_varchar=true) WITH ORDINALITY""",
                    [run_id, str(feed)])
        con.execute("CREATE OR REPLACE TEMP TABLE actions AS SELECT * FROM bronze.assessed WHERE run_id=?",
                    [run_id])
        counts = dict(con.execute("SELECT decision, COUNT(*) FROM actions GROUP BY decision").fetchall())
        if not counts:
            raise ValueError("Empty feed")
        con.execute("""INSERT INTO audit.rejections
                       SELECT run_id,src_row,reason FROM actions WHERE decision='reject'""")
        con.execute("""INSERT OR REPLACE INTO silver.lines
                       SELECT line_id,revision,order_id,sold_on,buyer_id,sku,channel,
                              units,returned,price,cost,discount,fee,run_id
                       FROM actions WHERE decision IN ('insert','update')""")
        if con.execute("SELECT 1 FROM audit.split_orders").fetchone():
            raise ValueError("An order spans multiple buyers, dates or channels")
        if any(con.execute("SELECT * FROM audit.reconciliation").fetchone()):
            raise ValueError("Gold reconciliation failed")
        con.execute("""UPDATE audit.loads SET ended_at=current_timestamp,outcome='ok',
                       received=?,inserted_rows=?,updated_rows=?,rejected_rows=?,ignored_rows=?
                       WHERE run_id=?""", [sum(counts.values()), *[counts.get(k, 0) for k in
                                           ("insert", "update", "reject", "ignore")], run_id])
        con.execute("COMMIT")
    except Exception as exc:
        con.execute("ROLLBACK")
        con.execute("""UPDATE audit.loads SET outcome='failed',ended_at=current_timestamp,
                       error_detail=? WHERE run_id=?""", [str(exc)[:2048], run_id])
        raise


def rows(path):
    with path.open(newline="", encoding="utf-8-sig") as f:
        return json.dumps([dict(row, src_row=i) for i, row in enumerate(csv.DictReader(f), 2)],
                          separators=(",", ":"))


def load(con, feed, sqlserver=False):
    run_id = str(uuid.uuid4())
    signature = hashlib.sha256(feed.read_bytes()).hexdigest()
    if sqlserver:
        con.execute("EXEC audit.load_feed ?,?,?,?,?,?", run_id, feed.name, signature,
                    rows(DATA / "buyers.csv"), rows(DATA / "catalog.csv"), rows(feed))
    else:
        run_duck(con, feed, run_id, signature)
    result = con.execute("""SELECT outcome,received,inserted_rows,updated_rows,rejected_rows,ignored_rows
                            FROM audit.loads WHERE run_id=?""", [run_id]).fetchone()
    print(feed.name, tuple(result))
    return tuple(result)


def connect(args):
    if args.server:
        import pyodbc
        if not re.fullmatch(r"Roastline[A-Za-z0-9_]*", args.database) or ";" in args.server:
            raise ValueError("Use a dedicated database whose name starts with Roastline")
        tls = "yes" if args.trust_local_cert else "no"
        con = pyodbc.connect(f"DRIVER={{ODBC Driver 18 for SQL Server}};SERVER={args.server};"
                             f"DATABASE={args.database};Trusted_Connection=yes;Encrypt=yes;"
                             f"TrustServerCertificate={tls}", autocommit=True)
        if args.install:
            if con.execute("SELECT 1 FROM sys.tables WHERE is_ms_shipped=0").fetchone():
                raise ValueError("Installation requires an empty database")
            install(con, True)
        return con
    import duckdb
    db = OUT / "roastline.duckdb"
    first = not db.exists()
    con = duckdb.connect(str(db))
    if first:
        con.execute("BEGIN")
        try:
            install(con, False)
            con.execute("COMMIT")
        except Exception:
            con.execute("ROLLBACK")
            con.close()
            db.unlink(missing_ok=True)
            raise
    return con


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--server", help="SQL Server host and optional instance name")
    parser.add_argument("--database", default="RoastlineLab")
    parser.add_argument("--install", action="store_true", help="Install in a new, empty SQL Server database")
    parser.add_argument("--trust-local-cert", action="store_true", help="For a local test instance only")
    parser.add_argument("--feed", type=Path, nargs="+", default=[DATA / "history.csv", DATA / "changes.csv"])
    args = parser.parse_args()
    OUT.mkdir(exist_ok=True)
    con = connect(args)
    try:
        for path in args.feed:
            load(con, path, bool(args.server))
        cursor = con.execute("SELECT * FROM gold.sales ORDER BY line_id")
        with (OUT / "sales.csv").open("w", newline="", encoding="utf-8") as f:
            writer = csv.writer(f, lineterminator="\n")
            writer.writerow([c[0] for c in cursor.description])
            while chunk := cursor.fetchmany(5000):
                writer.writerows(chunk)
        print("Line, order, net sales and contribution gaps",
              tuple(con.execute("SELECT * FROM audit.reconciliation").fetchone()))
    finally:
        con.close()


if __name__ == "__main__":
    main()
