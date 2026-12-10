# Rebuilds the report: copies the clean template to the output path, then runs the refresh (BigQuery + weekly CSVs).
# Usage:  powershell -File update_report.ps1            (normal refresh)
#         powershell -File update_report.ps1 -Force      (force fresh heavy queries)
#         powershell -File update_report.ps1 -SkipQuery  (rebuild from cached data/CSVs, no BigQuery)
param([switch]$Force,[switch]$SkipQuery,[string]$Out = (Join-Path ([Environment]::GetFolderPath("Desktop")) "PMP_Pipeline_Report.html"))
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
Copy-Item (Join-Path $here "PMP_Pipeline_Report.html") $Out -Force
$a = @{ Report = $Out }
if($Force){ $a.HeavyHours = 0 }
if($SkipQuery){ $a.SkipQuery = $true }
& (Join-Path $here "refresh\refresh_report.ps1") @a
