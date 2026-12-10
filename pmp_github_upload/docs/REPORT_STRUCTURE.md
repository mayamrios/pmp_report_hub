# PMP Pipeline Report: structure and how to change it

The report is one HTML file (`PMP_Pipeline_Report.html`, kept on your Desktop) with three sections. Each section is a row of tabs; the section bar sits in the banner, the tabs sit under it.

| Section | Audience | Tab | What it answers | Data |
|---|---|---|---|---|
| **Executive** | Leadership | **Overview** | Yield visibility, delivered, Outlook, to find and needed per day; run rate; daily revenue by bucket; visibility vs Outlook vs projection over time; YoY; pacing by bucket with Political separate; detail by pipeline bucket / marketplace / holdco | week models, DAILY (incl. pipeline visibility history) |
| | | **Budget** | PMP Direct Sales 2024 to 2027: budget vs latest forecast vs delivered, year over year, budget accuracy, volume and price | DAILY.bud (view12, fcst_sub) |
| **Operations** | Yield analytics | **Outlook Check-in** (first tab) | The planning table at the top (editable Current Outlook / R/O by bucket, Submit changes; its "Week of" dropdown is the only week control in the report and picks which week that table edits), then live: headline cards, key signals (ex-Political gap, Political scenario, bucket shortfalls / upside, 7-day swings, YoY trend and acceleration, Outlook vs trend), biggest advertiser YoY swings, bucket detail table (Outlook, YoY, QTD, pace, step-up, status), marketplace and holdco, a forecast-health strip, Outlook / pace / prior-year charts, Outlook history, pace over time | DAILY, week models, weekly_inputs.csv |
| | | **Pacing & Predictions** | Pace over time by bucket, run rates vs needed, landing by method, Political scenario | DAILY, week models |
| | | **Daily Drivers** | Yesterday vs prior day / 7-day avg, movers, volume vs price | DAILY |
| | | **Forecast Health** | Where the SF table and delivery table disagree, attribute completeness, items to fix | SALES |
| **Sales** | Sales team | **Account Pacing** | One table: SF forecast vs FreeWheel delivery by account, with filters (AE, AM, opp owner, holdco, agency, marketplace, pipeline bucket, sold type, bucket) | SALES |
| | | **Breakdowns** | The same pacing cut nine ways; click a row to open it in Account Pacing | SALES |
| | | **Data Issues** | Flag list for sales: spending with $0 forecast, no deal id, no opportunity id, duplicate deal id / opportunity, forecast not delivering, closed-month forecast, delivered over forecast, missing AE / advertiser; by AE, with CSV download | SALES (rules in diItems(), thresholds in DI) |
| | | **Risk & Opportunity** | At risk, upside, delivering with no forecast, stale forecast, slowing / speeding up, AE scorecard | SALES |

Hidden tab: **Drill-down** (reached by clicking names on the Overview): KPIs, daily trend, advertisers and cross-cuts for one bucket, marketplace, holdco or advertiser.

## Where things live
**HTML, in script order:** week data (`WEEKS`) > live data blocks (`DAILY`, `SALES`) > formatters and helpers > Executive code (Overview, Snapshot) > Sales module > Operations module > **app shell** (the `SECTIONS` list and `render()`).

**`refresh/` folder:**
- `weekly_inputs.csv`, `weekly_looker.csv` : numbers you set (Outlook, R/O, PY). Weeks are created automatically each Monday.
- `view12.sql` : budget and forecast by year from yield_analytics.fcst_sub (budget = F1/BUD/B4; forecast = highest plain F-number snapshot; LATEST for 2027). `view11.sql` : pipeline visibility history.
- `view1-3.sql` : bucket and sales-type pacing, Political daily. `view4` daily by bucket/marketplace + PY. `view5` movers. `view6` SF pace by deal. `view7` marketplace/holdco cuts. `view8` drill-down cube. `view9` **sales deal grain** (feeds all of Sales and Forecast Health).
- `refresh_report.ps1` : runs everything and rebuilds the HTML. `new_week.ps1` : manual new week. `README.txt` : weekly routine.

## Common changes
| I want to... | Do this |
|---|---|
| Add, rename, reorder or remove a tab | Edit the `SECTIONS` list in the app shell. A tab is `{id, label, render, bind, live}`. Write its `render(m)` function in the matching module. |
| Move a tab to another section | Move its entry between `tabs` arrays. Links use ids, so they keep working. |
| Change what "at risk" means | `CFG.risk` (behind / watch / ahead / upside as % of forecast, `minFc` ignores tiny forecasts). |
| Change the "slowing down" test | `CFG.decel`. Data-quality warn / fix levels: `CFG.dq`. Rows shown by default: `CFG.topN`. |
| Add a Sales filter | Add a line to `SF_DIMS` (and the field must be in the deal data, below). |
| Add a Breakdowns table | Add a line to `BD_DIMS`: `[field, label, rowsToShow]`. |
| Add a field to the deal data | Add the column in `view9.sql`, add its name to the dimension list in `refresh_report.ps1` (or the number list), then add it to the `salesModel()` decode in the HTML. |
| Change the Political scenario default | `SCENARIO` (slow %, start date). It is also editable on Operations > Pacing & Predictions. |

## How the numbers are built
- **Sales basis:** actuals (QTD, 7-day run-rate) come from the delivery table, one row per deal, so nothing is double counted; forecast comes from the Salesforce pace table; missing SF attributes are backfilled from the delivery table. BET is excluded (the SF basis excludes BET and MaxPreps).
- **7-day pace** = QTD + last-7-day average x days remaining. **Pace %** = 7-day pace / SF forecast for the account. Status uses `CFG.risk`.
- **AM** comes from the pipeline snapshot and is assigned on only about 30% of revenue; **Opp owner** covers about 85%. Both are shown with "Unassigned" visible rather than hidden.
- The Operations pace chart recalculates what the pace would have read at the end of each day from the daily revenue, so there is no separate history to maintain.

## Refresh and cost
`refresh_report.ps1` runs at logon. Light queries (bucket pacing) run every time; the heavy daily and sales queries re-run at most every 6 hours (`-HeavyHours`). A heavy refresh scans roughly 320 GB of BigQuery. Use `-SkipQuery` to rebuild from the CSVs and saved data without BigQuery.

## Known gaps and next steps
- Overview follows the Data Studio "Video PMP Delivery" layout. Yield visibility = weighted visible pipeline (VCBS_pipeline_daily, latest snapshot); it runs about $0.4M above the Data Studio tile (likely a MaxPreps or deal-type filter we do not apply).
- No prior-year view at account level yet (deal ids do not persist year over year; needs an account-name mapping).
- Dropped from the navigation: the manual Looker Delivery tab, and the old Pacing / vs Prior Year / Weekly Trend tabs, whose content now lives in Operations and the Overview.
- Table owner fixes would improve Sales accuracy: duplicate deal ids, null advertiser/AE/marketplace on one-to-many deals, forecast with no opportunity id (see `QA_VCBS_PMP_QTD_fw_sf_pace.md`).


