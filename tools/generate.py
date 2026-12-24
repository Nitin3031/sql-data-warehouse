"""Create the fictional Roastline POS feed. Standard library only, no outside data."""
import csv
from datetime import date, timedelta
from pathlib import Path
from random import Random

ROOT = Path(__file__).resolve().parents[1] / "data"
COLS = "line_id revision order_id sold_on buyer_id sku channel units returned price cost discount fee".split()
SEED = 314159
START = date(2024, 1, 1)
STOP = date(2026, 1, 1)
CUT = date(2025, 10, 1)

# Display name, family, unit price, landed cost. Monetary inputs are whole INR.
ITEMS = [
    ("Coorg medium roast", "Beans", 540, 292), ("Araku light roast", "Beans", 620, 340),
    ("Chikmagalur dark roast", "Beans", 490, 245), ("Monsoon espresso", "Beans", 650, 376),
    ("House decaf", "Beans", 780, 485), ("Estate sampler", "Beans", 920, 536),
    ("South blend", "Ground", 320, 169), ("Classic filter", "Ground", 290, 145),
    ("French press blend", "Ground", 425, 207), ("Chicory blend", "Ground", 265, 118),
    ("Cold brew pack", "Ground", 460, 233), ("Drip bags", "Ground", 390, 214),
    ("Steel filter", "Brewers", 850, 551), ("Glass pour over", "Brewers", 1390, 909),
    ("Moka pot", "Brewers", 2490, 1645), ("Travel press", "Brewers", 1990, 1175),
    ("Ceramic dripper", "Brewers", 1290, 796), ("Hand grinder", "Brewers", 2890, 2050),
    ("Filter papers", "Accessories", 220, 89), ("Steel scoop", "Accessories", 240, 84),
    ("Cleaning brush", "Accessories", 180, 68), ("Travel mug", "Accessories", 990, 462),
    ("Dosing cup", "Accessories", 390, 149), ("Storage jar", "Accessories", 670, 287),
]
CHANNELS = ("Web", "Store", "Marketplace")


def save(name, fields, rows):
    with (ROOT / (name + ".csv")).open("w", newline="", encoding="utf-8") as handle:
        writer = csv.writer(handle, lineterminator="\n")
        writer.writerow(fields)
        writer.writerows(rows)


def generate():
    rng = Random(SEED)
    ROOT.mkdir(exist_ok=True)
    save("catalog", ["sku", "item", "family"],
         [(i, name, family) for i, (name, family, _, _) in enumerate(ITEMS, 1)])
    buyers, visits = [], []
    for buyer in range(1, 6401):
        city = rng.choice(("Bengaluru", "Pune", "Hyderabad", "Delhi", "Kolkata", "Mumbai"))
        buyers.append((buyer, city))
        # Increase new customer volume over time. Generate repeat visits by propensity.
        when = START + timedelta(days=int((STOP - START).days * rng.triangular(0, 1, 0.86)))
        primary = rng.choices(CHANNELS, [43, 32, 25] if when.year == 2024 else [38, 25, 37])[0]
        loyalty = rng.choices([0.25, 0.68, 0.93], [27, 39, 34])[0]
        visit = 0
        while when < STOP:
            ch = primary if rng.random() < .79 else rng.choice(CHANNELS)
            visits.append((when, buyer, ch, visit))
            if rng.random() >= loyalty:
                break
            visit += 1
            when += timedelta(days=rng.randint(12, 74))
    save("buyers", ["buyer_id", "city"], buyers)
    history, delta = [], []
    line_id = 0
    for order, (when, buyer, ch, visit) in enumerate(sorted(visits), 100001):
        batch = delta if when >= CUT else history
        rate = {"Web": 3, "Store": 1, "Marketplace": 16}[ch]
        promo = rng.choice([0, 0, 5, 10] if ch != "Marketplace" else [5, 10, 15, 20])
        weights = [38, 28, 24, 10] if not visit else [47, 34, 5, 14]
        for _ in range(rng.choices([1, 2, 3, 4], [39, 36, 20, 5])[0]):
            line_id += 1
            group = rng.choices(range(4), weights)[0]
            sku = group * 6 + rng.randrange(1, 7)
            _, _, price, cost = ITEMS[sku - 1]
            units = 1 if group == 2 else rng.choice([1, 1, 1, 2, 2, 3])
            discount = (units * price * promo + 50) // 100
            fee = ((units * price - discount) * rate + 50) // 100
            row = [line_id, 1, order, when.isoformat(), buyer, sku, ch, units, 0, price, cost, discount, fee]
            # Older returns are already known. Some September refunds arrive in Q4.
            risk = (.065 if group == 2 else .018) + (.035 if ch == "Marketplace" else 0)
            if rng.random() < risk and when < STOP - timedelta(days=10):
                if CUT - timedelta(days=10) <= when < CUT:
                    batch.append(row.copy())
                    batch = delta
                    row[1] = 2
                row[8] = units
            batch.append(row)
            batch = delta if when >= CUT else history
    # Hold complete orders back to exercise late arrivals without making a partial basket.
    held = {r[2] for r in history if r[2] % 211 == 0 and r[3] < "2025-09-01"}
    extra = [r for r in history if r[2] in held]
    history = [r for r in history if r[2] not in held]
    delta += extra
    # Explicit replay, out-of-order revision and 5 rejected rows.
    delta.extend(r.copy() for r in history[:8])
    stale = history[9].copy()
    history[9][1] = 2
    delta.append(stale)
    for i, (index, value) in enumerate([(4, -1), (5, 999), (7, 0), (8, 99), (11, 90000)]):
        bad = history[100 + i].copy()
        bad[0] = 900001 + i
        bad[index] = value
        delta.append(bad)
    save("history", COLS, history)
    save("changes", COLS, delta)
    print(f"{len(visits):,} orders, {line_id:,} unique lines, {len(extra)} late lines")


if __name__ == "__main__":
    generate()
