# Sales warehouse requirements

Roastline sells coffee and brewing equipment through stores, a website and a marketplace. Two extracts arrive at different times. A Q4 file includes older sales, refunds and duplicate deliveries.

## Questions

- Can analysts total a month by customer, channel or product and still reconcile with the sales lines?
- Can a later correction replace the original line without losing the source history?
- Can an operator identify each rejected row and safely repeat a successful delivery?

## Acceptance checks

Run the [Silver tests](../04_tests/quality_checks_silver.sql) and [Gold tests](../04_tests/quality_checks_gold.sql) after both feeds. The expected totals are 39,185 lines, 20,595 orders, ₹34,263,551 in sales and ₹10,650,365 in contribution. The join must preserve all four totals.

The four dimension extracts are fixed for this exercise. Partial refunds, physical deletions and settlement dates are outside the scope. The full refund of a line changes revenue on the original sale date. The seller retains the expense of the goods and channel fee.

[Printable brief](Project_Requirements.pdf) · [Layer reference](data_layers.pdf)
