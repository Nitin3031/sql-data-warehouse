"""End-to-end tests on a new, in-memory database. No persistent data is touched."""
import csv
import tempfile
import unittest
from pathlib import Path

import duckdb
from run import DATA, ROOT, install, load


class TestWarehouse(unittest.TestCase):
    def setUp(self):
        self.db = duckdb.connect()
        self.addCleanup(self.db.close)
        install(self.db, False)
        self.assertEqual(load(self.db, DATA / "history.csv"), ("ok", 29736, 29736, 0, 0, 0))

    def one(self, query):
        return self.db.execute(query).fetchone()

    def test_complete_feed(self):
        self.assertEqual(load(self.db, DATA / "changes.csv"), ("ok", 9512, 9449, 49, 5, 9))
        self.assertEqual(self.one("SELECT * FROM audit.reconciliation"), (0, 0, 0, 0))
        self.assertEqual(self.one("SELECT COUNT(*),COUNT(DISTINCT order_id) FROM gold.sales"), (39185, 20595))
        self.assertEqual(self.one("SELECT COUNT(*) FROM audit.split_orders"), (0,))
        self.assertEqual(self.one("SELECT COUNT(DISTINCT reason) FROM audit.rejections"), (5,))
        self.assertEqual(self.one("""SELECT COUNT(*) FROM bronze.events e LEFT JOIN audit.loads l
                                    ON e.run_id=l.run_id WHERE l.run_id IS NULL"""), (0,))
        self.assertEqual(self.one("SELECT COUNT(*) FROM bronze.events"), (39248,))
        self.assertEqual(self.one("""SELECT COUNT(*) FROM silver.lines l JOIN audit.loads a
                     ON a.run_id=l.run_id WHERE a.feed_name='changes.csv' AND sold_on<'2025-10-01'
                     AND revision=1"""), (134,))
        # Independent reconstruction, using the source CSVs only. Filter the five injected IDs.
        latest = {}
        for feed in ("changes", "history"):
            with (DATA / (feed + ".csv")).open() as f:
                for row in csv.DictReader(f):
                    key = int(row["line_id"])
                    if key < 900001 and int(row["revision"]) > int(latest.get(key, {}).get("revision", 0)):
                        latest[key] = row
        gross = costs = 0
        for r in latest.values():
            n = int(r["units"])
            if not int(r["returned"]):
                gross += n*int(r["price"])-int(r["discount"])
            costs += n*int(r["cost"])+int(r["fee"])
        self.assertEqual(self.one("SELECT SUM(net_sales),SUM(contribution) FROM gold.sales"),
                         (gross, gross-costs))
        self.assertEqual(load(self.db, DATA / "changes.csv")[0], "skipped")
        self.assertEqual(self.one("SELECT COUNT(*) FROM bronze.events"), (39248,))
        self.db.execute((ROOT / "sql" / "04_inspect.sql").read_text())

    def test_bad_batch_rollback_and_retry(self):
        with (DATA / "history.csv").open() as f:
            reader = csv.reader(f)
            header, first = next(reader), next(reader)
        first[0] = "800000"
        first[4] = "2" if first[4] != "2" else "3"
        with tempfile.TemporaryDirectory() as tmp:
            bad = Path(tmp) / "broken.csv"
            with bad.open("w", newline="") as f:
                csv.writer(f).writerows([header, first])
            for _ in range(2):
                with self.assertRaisesRegex(ValueError, "multiple buyers"):
                    load(self.db, bad)
            self.assertEqual(self.one("SELECT COUNT(*) FROM bronze.events"), (29736,))
            self.assertEqual(self.one("SELECT COUNT(*) FROM silver.lines"), (29736,))
            self.assertEqual(self.one("SELECT COUNT(*) FROM audit.loads WHERE outcome='failed'"), (2,))

    def test_valid_revision_wins_in_same_batch(self):
        with (DATA / "history.csv").open() as f:
            reader = csv.reader(f)
            header, row = next(reader), next(reader)
        row[1] = "3"
        row[8] = row[7]
        invalid = row.copy()
        invalid[1], invalid[7] = "4", "0"
        with tempfile.TemporaryDirectory() as tmp:
            feed = Path(tmp) / "mixed.csv"
            with feed.open("w", newline="") as f:
                csv.writer(f).writerows([header, row, row, invalid])
            self.assertEqual(load(self.db, feed), ("ok", 3, 0, 1, 1, 1))
            self.assertEqual(self.one("SELECT revision FROM silver.lines WHERE line_id=1"), (3,))


if __name__ == "__main__":
    unittest.main()
