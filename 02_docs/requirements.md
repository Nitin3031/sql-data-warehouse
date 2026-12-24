# Sales warehouse brief

The input is a snapshot of six CRM and ERP exports. The output is a sales model for reporting on purchase patterns, category mix and customer activity.

## Questions the model must answer

- Which products and customers belong to an order?
- Does joining the dimensions preserve the number and value of sales lines?
- How much sales value falls outside date-based reports?
- Which source record explains a corrected line amount?

## Acceptance checks

| Question | Expected on the supplied files | How to verify |
| --- | --- | --- |
| Did all source sales arrive? | 60,398 rows in each sales layer | Compare the CRM file with Bronze, Silver and Gold. |
| Is each order counted once? | 27,659 unique order numbers | Count distinct orders separately from lines. |
| Can a sale be grouped by product and customer? | 0 missing dimension matches | Run the [Gold checks](../04_tests/quality_checks_gold.sql). |
| Do the reports reconcile? | 29,351,258 with dates + 4,992 without dates = 29,356,250 | Group sales by whether the order date is null. |

## Scope

The model refreshes the entire snapshot. It uses current catalog values to describe earlier sales. It does not maintain historical dimension keys. Pricing rules assume purchases, and the source does not identify the currency. The setup scripts are for an isolated database.

[Printable brief](Project_Requirements.pdf) / [Sales model](data_model.png) / [Warehouse overview](../README.md)
