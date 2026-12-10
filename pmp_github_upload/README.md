# PMP Pipeline Report

Single-file HTML report of Paramount Skydance PMP pipeline pacing, backed by BigQuery.

**Keep this repo private** - the weekly CSVs and pacing history contain internal revenue/outlook figures.

## Update the report
1. Install the Google Cloud SDK and sign in: `gcloud auth login --force` (expires overnight).
2. Run `powershell -File update_report.ps1` (writes `PMP_Pipeline_Report.html` to your Desktop).
   - `-Force` re-runs the heavy daily queries; `-SkipQuery` rebuilds from cached data without BigQuery.

`PMP_Pipeline_Report.html` in this repo is the clean template (no embedded data). The refresh injects the data
into a copy, so always edit the template, never the Desktop copy.

## Layout
- `PMP_Pipeline_Report.html` - report template (HTML/JS/CSS)
- `update_report.ps1` - copy template + refresh
- `refresh/` - `refresh_report.ps1`, `weeks_lib.ps1`, `new_week.ps1`, `view1..24.sql` (one per data section), `weekly_inputs.csv`, `weekly_looker.csv`, `pacing_history.json`; see `refresh/README.txt`
- `queries/` - standalone BigQuery queries (Fixed vs Floor, scheduled PMP pace table)
- `docs/` - report structure and QA notes

Cache files (`refresh/*_latest.json`) and the log are git-ignored and rebuilt on the next refresh.
