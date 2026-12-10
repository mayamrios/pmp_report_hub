AUTOMATIC WEEKS
===============
  Every refresh (logon, or refresh_report.ps1) first checks the calendar. If this week's Monday is not in
  weekly_inputs.csv yet, it creates it (and any missed Mondays) by carrying the last week forward:
    next Current Outlook = Current Outlook + Current R/O + Updated R/O ; the R/O columns start blank.
  So each Monday the new week is simply there. Adjust Outlook or R/O in the report and click Submit changes.
  The heavy daily-analytics queries re-run at most every 6 hours (refresh_report.ps1 -HeavyHours 0 forces them).

CLICK-THROUGHS
==============
  Names in the Overview bullets and tables (buckets, marketplaces, holdcos) open the Drill-down tab for
  that selection: KPIs, daily trend vs last year, top advertisers and cross-cuts. "SF visibility" and
  "QTD revenue" open the matching sections of Daily Analytics; "7-day pace" opens Pacing.
EASIEST WAY: DO IT IN THE REPORT
================================
  - On the Weekly Snapshot, every blue cell is editable: Current Outlook, Current R/O, Updated R/O.
    Totals, YoY and the Political scenario update as you type.
  - A week that has not been populated shows a "Start from <last week>" button: it carries last week's
    Updated Outlook (Current Outlook + Current R/O + Updated R/O) into the new Current Outlook.
  - Click "Submit changes" to save. It downloads PMP_decision_MM-DD.json to Downloads. At the next refresh
    (logon, or run refresh_report.ps1; -SkipQuery is enough) the numbers are written into weekly_inputs.csv
    automatically, so the CSV always matches what you decided. You never have to open the CSV.
  - Until you submit, edits live only in your browser (Reset restores the original numbers).

The sections below describe the CSV route, which still works.
PMP PIPELINE REPORT - WEEKLY ROUTINE
====================================

Where the numbers live (edit these, never the HTML):
  weekly_inputs.csv   one row per bucket per week: PY, CurrentOutlook, CurrentRO, UpdatedRO
                      Type = Category (P&G, Political, FAST, Scatter, Upfront) or SalesType (National, Local, ...)
  weekly_looker.csv   optional: Looker delivery numbers for the Delivery tab (one row per week).
                      A week with no row carries the last one forward and shows an "as of" banner.
  pacing_history.json written by the refresh (pacing per week). Do not edit.

Each Monday:
  1. In the report, play with Current R/O / Updated R/O on the Weekly Snapshot, then click "Submit changes".
     (This downloads PMP_decision_MM-DD.json to Downloads.)
  2. Run new_week.ps1  (right-click > Run with PowerShell, or:  powershell -File new_week.ps1)
     - creates next week's rows in weekly_inputs.csv:
         next Current Outlook = Updated Outlook (Current Outlook + Current R/O + Updated R/O)
         next Current R/O and Updated R/O start blank
     - uses the decision file if it finds one, and writes your decision into last week's rows
     - opens the CSV: change anything that differs (sales-type outlooks, PY), save and close.
  3. Refresh: log on again, or run refresh_report.ps1
       refresh_report.ps1 -SkipQuery   rebuilds from the CSV only (no BigQuery login needed)

Notes:
  - Excel turns "10/12" into a date; that is fine, weeks are read as 10/12, 12-Oct or 10/12/2026.
  - Amounts can be typed as 68506993, $68,506,993, 5m or 500k.
  - A week whose Category rows have no CurrentOutlook is treated as blank (shown as "not populated yet").
  - Edits made on the Snapshot page are saved in your browser. If you change that week's numbers in the CSV
    afterwards, the CSV wins and the saved page edits for that week are discarded.
  - The refresh always updates pacing for the last populated week.
  - refresh.log records every run (OK / SKIP / FAILED / LOGIN_PROMPT).
