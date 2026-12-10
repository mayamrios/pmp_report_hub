# QA: `dw_yield.VCBS_PMP_QTD_fw_sf_pace`

Run 2026-11-04 against the table as refreshed that morning. Delivery table compared: `VCBS_PMP_Daily_yield8_GDSversion2`, data through 2026-11-03.

## Table at a glance
| | |
|---|---|
| Rows / distinct `external_deal_id` / distinct opportunities | 3,492 / 3,379 / 2,911 |
| QTD delivery | $64.52M |
| SF forecast (full quarter) | $137.46M |
| 7-day run-rate (`l7_day_rev`, per day) | $2.099M |

## What checks out
- Month 1+2+3 delivery equals `full_q_delivery` on every row; month 1+2+3 forecast equals `full_q_forecast` on every row.
- No negative delivery, forecast or run-rate values. No rows that are exact copies of another row.
- No deal has run-rate without QTD delivery.

## Your two numbers, confirmed
| Column null | Rows | QTD | Forecast | Run-rate/day |
|---|---|---|---|---|
| `advertiser_nm_sfdc` | 1,045 | **$9.07M** (14% of QTD) | $0 | $0.31M |
| `opportunity_nm` | 457 | **$4.25M** | **$6.67M** | $0.13M |

### The null advertiser rows are one problem, not several
The same ~1,046 deals also have null `ae_nm`, `agency_nm_sfdc`, `marketplace` and `product_nm`, and none has an SF forecast. They are deals delivering with no usable Salesforce record. Two groups:

| Group | Deals | QTD | What it is |
|---|---|---|---|
| Opportunity id and name present, but advertiser / agency / AE / marketplace / product null | 650 | $7.38M | The opportunity exists, its account fields did not join. Largest are one-to-many deals (e.g. "Multi: THE TRADE DESK", "Multi: Polaris Campaigns"). |
| No opportunity at all | 395 | $1.68M | Delivering with no SF opportunity. |

- Not only political: of the $9.07M, **$5.66M is non-political (1,013 deals)** and $3.40M political (32 deals).
- **Recoverable from the delivery table** by deal id: `account_nm` names 649 of the 650 deals in the first group ($7.38M); holdco 647 and marketplace 649. For the 395 with no opportunity, delivery gives holdco for 349 and marketplace for 394 but a name for only 47 ($0.24M).

### The null opportunity rows are two groups
- 395 deals, $1.68M: the "no opportunity at all" group above.
- **62 deals, $2.57M QTD, with advertiser populated and $6.67M of forecast**: forecast exists but the opportunity name is blank. 21 of these ($4.27M forecast) also have no opportunity id, so the forecast cannot be traced to a record.

## Issues that change the numbers
1. **Duplicate deal ids double count delivery (about $0.56M).** 30 `external_deal_id` values sit on 142 rows (12 of them on more than one opportunity). For 13 of them, every row carries the deal's full delivery. Example: `PARA-US-1770633` (Whole Foods) has two rows of $386,986 against $386,986 in the delivery table. Forecast per row is legitimately separate; delivery is not.
2. **Deal key case mismatch.** `TATARI MPP` / `Tatari MPP` ($1.08M) and `DENTSU MPP` / `Dentsu MPP` ($31K) differ only in case between the two tables, so a plain join drops them. With `UPPER(TRIM(...))` nothing is left only in the pace table.
3. **Forecast with no delivery.** 81 deals carry **$16.6M of forecast (12% of the total) and zero delivery** ($6.0M Oct, $4.9M Nov, $5.7M Dec). 57 of them carry $6.4M of October forecast although October is closed and delivered nothing, so that forecast cannot be earned.
4. **Delivered over forecast.** 34 deals have delivered more than their full-quarter forecast, $1.86M over; the forecast is stale or low for those.
5. **No-forecast revenue is large.** About $26.0M (40% of QTD) sits on deals with no forecast: $10.7M non-political and $5.3M political on deals with an advertiser, plus the null-advertiser deals above. Only 5 political deals ($7.6M QTD) carry a forecast.

## Reconciliation to the delivery table (through 2026-11-03)
| | $M |
|---|---|
| Pace table QTD | 64.516 |
| Delivery table QTD | 64.018 |
| Difference | **+0.498** |
| of which duplicate-deal double count | +0.558 |
| of which other small per-deal differences | +0.138 |
| of which deals only in delivery (34 BET deals, excluded by design) | (0.198) |

The pace-table run-rate is $2.099M/day against $2.079M for the delivery table's last 7 days (+1.0%), consistent with the ~1% QTD gap.

## Recommendations before adding pacing to the report
1. Take QTD and run-rate from the delivery table keyed on `UPPER(TRIM(external_deal_id))`, and use the pace table only for forecast. That removes the double count and the case mismatch.
2. Backfill advertiser, holdco and marketplace from the delivery table (`account_nm`, `HoldCoMajor`, `marketplace`) when the SF fields are null, and label what is left "Unmapped". This recovers about $7.4M of the $9.1M.
3. Show "No SF forecast" as its own line (already how the report's account pacing works) and add a flag for forecast-with-zero-delivery and closed-month forecast, since they inflate "to find" and make pace look weaker than it is.
4. Ask the table owner to (a) deliver each deal once when it maps to several opportunities, (b) populate account fields for one-to-many opportunities, and (c) fill opportunity id/name on the 21 forecast-bearing deals.
5. Confirm the run-rate window (`l7_day_rev` includes or excludes the current day).

## Key queries
Null profile, duplicates, month math, reconciliation and recoverability queries are the ones run against `VCBS_PMP_QTD_fw_sf_pace` and `VCBS_PMP_Daily_yield8_GDSversion2` in this session. The reconciliation joins use `UPPER(TRIM(external_deal_id))` on both sides and filter delivery to `transaction_type = 'PMP'`, `revenue > 0`, quarter start through the table's last date.
