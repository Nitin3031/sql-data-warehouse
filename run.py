"""Rebuild this project's reporting views and check the pinned input snapshot."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import csv
import hashlib
import json
import os
from pathlib import Path
import re
import time
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parent
SCHEMA = 'retail_wh'
SOURCES = json.loads((ROOT / 'sources.json').read_text(encoding='utf8'))
CACHE = ROOT / '.cache'


def obtain(name):
    """Only the exact inputs in sources.json can be used for a reference run."""
    item = SOURCES[name]
    path = CACHE / (name + '.csv')
    for attempt in range(3):
        try:
            if path.exists():
                payload = path.read_bytes()
            else:
                with urlopen(item['url'], timeout=60) as response:
                    payload = response.read()
            if hashlib.sha256(payload).hexdigest() != item['sha256']:
                raise ValueError(f'Checksum mismatch for {name}. Check {path} before retrying.')
            if not path.exists():
                path.write_bytes(payload)
            with path.open(encoding='utf-8-sig', newline='') as f:
                header = [field.lower() for field in next(csv.reader(f))]
            if header != item['columns']:
                raise ValueError(f'Unexpected header in {name}')
            return name, path
        except OSError:
            if attempt == 2:
                raise
            time.sleep(2 ** attempt)


def statements(path, portable):
    text = (ROOT / path).read_text(encoding='utf8')
    if portable:
        text = text.replace('CREATE OR ALTER VIEW', 'CREATE OR REPLACE VIEW')
        text = re.sub(r'DATEDIFF\((month|day),', r"DATEDIFF('\1',", text)
    for part in re.split(r'(?im)^GO\s*$', text):
        if part.strip():
            yield part.strip()


def load_sql_server(cur, name, path):
    table = f'{SCHEMA}.src_{name}'
    columns = SOURCES[name]['columns']
    definition = ', '.join(f'[{col}] nvarchar(255)' for col in columns)
    cur.execute(f'CREATE TABLE {table} ({definition})')
    template = ', '.join('?' for _ in columns)
    with path.open(encoding='utf-8-sig', newline='') as f:
        rows = csv.reader(f)
        next(rows)
        cur.fast_executemany = True
        cur.executemany(f'INSERT INTO {table} VALUES ({template})',
                        [tuple(v if v else None for v in row) for row in rows])
        cur.fast_executemany = False


def display(cur):
    names = [col[0] for col in cur.description]
    records = cur.fetchall()
    print(' | '.join(names))
    for row in records:
        print(' | '.join('' if x is None else str(x) for x in row))
    print()
    return records


def build(server=False):
    CACHE.mkdir(exist_ok=True)
    with ThreadPoolExecutor(max_workers=3) as pool:
        inputs = dict(pool.map(obtain, SOURCES))
    if server:
        import pyodbc
        conn = pyodbc.connect(os.environ['PORTFOLIO_ODBC'], autocommit=False)
        cur = conn.cursor()
    else:
        import duckdb
        conn = duckdb.connect(str(CACHE / 'portfolio.duckdb'))
        cur = conn
        cur.execute('BEGIN TRANSACTION')
    try:
        if server:
            # Fail safely in an existing schema. No drop, truncate or overwrite.
            if cur.execute('SELECT SCHEMA_ID(?)', SCHEMA).fetchone()[0] is not None:
                raise RuntimeError(f'Use a fresh database. Schema {SCHEMA} already exists.')
            cur.execute(f'CREATE SCHEMA {SCHEMA}')
        else:
            cur.execute(f'CREATE SCHEMA IF NOT EXISTS {SCHEMA}')
        for name, path in inputs.items():
            if server:
                load_sql_server(cur, name, path)
            else:
                cur.execute(f'CREATE OR REPLACE TABLE {SCHEMA}.src_{name} AS '
                            'SELECT * FROM read_csv(?, all_varchar = true, header = true)',
                            [str(path)])
        for stmt in statements('model.sql', not server):
            cur.execute(stmt)
        checks = []
        for stmt in statements('checks.sql', not server):
            checks.extend(display(cur.execute(stmt)))
        failures = [row[0] for row in checks if row[1] != row[2]]
        if not checks or failures:
            raise ValueError(f'Failed checks: {failures}')
        for stmt in statements('reports.sql', not server):
            display(cur.execute(stmt))
        conn.commit()
        print(f'{len(checks)} checks passed. Schema: {SCHEMA}')
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--sql-server', action='store_true',
                        help='Use an empty schema on SQL Server via PORTFOLIO_ODBC')
    build(parser.parse_args().sql_server)
