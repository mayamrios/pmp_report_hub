# Starts a new week in weekly_inputs.csv by carrying forward last week's decision.
# Usage: powershell -File new_week.ps1 [-Week 11/02] [-DecisionDir <folder>] [-NoOpen]
#
# Carry-forward (per category):
#   next Current Outlook = this week's Updated Outlook (Current Outlook + Current R/O + Updated R/O)
#   next Current R/O and Updated R/O start blank
# If you clicked "Submit changes" in the report, the downloaded PMP_decision_MM-DD.json is used (and
# written back into last week's rows so the CSV matches what you decided). Sales-type outlooks carry as-is.
param(
  [string]$Week,
  [string]$DecisionDir = (Join-Path $env:USERPROFILE "Downloads"),
  [switch]$NoOpen
)
$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $here "weeks_lib.ps1")
$csv = Join-Path $here "weekly_inputs.csv"

$inputs = Load-Inputs $here
$prev = Last-PopulatedWeek $inputs
if(-not $prev){ throw "No populated week to carry forward" }

# Which week to create: given, else the first blank week after $prev, else prev + 7 days
$ids = @($inputs.Keys)
if(-not $Week){
  $after = $ids | Where-Object { [array]::IndexOf($ids,$_) -gt [array]::IndexOf($ids,$prev) } | Select-Object -First 1
  if($after){ $Week = $after } else {
    $pd = [datetime]::ParseExact(("{0}/{1}" -f (Get-Date).Year,$prev),"yyyy/MM/dd",$null)
    $Week = $pd.AddDays(7).ToString("MM/dd")
  }
}
$Week = Norm-Week $Week
if($inputs.Contains($Week) -and -not (Is-BlankWeek $inputs[$Week])){ throw "Week $Week already has numbers in weekly_inputs.csv" }

# Optional decision file from the report's Submit button
$dec = $null
$pat = "PMP_decision_" + $prev.Replace("/","-") + "*.json"
$f = Get-ChildItem $DecisionDir -Filter $pat -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if($f){ $dec = ConvertTo-Hash ((Read-Shared $f.FullName) | ConvertFrom-Json); Write-Host "Using decision file: $($f.FullName)" }
else { Write-Host "No decision file for $prev in $DecisionDir; carrying the CSV values (Outlook + Current R/O - Updated R/O)." }

$all = New-Object System.Collections.ArrayList
foreach($k in $inputs.Keys){ foreach($r in $inputs[$k]){ [void]$all.Add($r) } }
$prevRows = @($all | Where-Object { $_.Week -eq $prev })

# Record last week's decision in the CSV so the history matches
if($dec){
  foreach($c in $dec.categories){
    $r = $prevRows | Where-Object { $_.Type -eq "Category" -and $_.Name -eq $c.name } | Select-Object -First 1
    if($r){ $r.CurrentOutlook = [string][double]$c.currentOutlook; $r.CurrentRO = [string][double]$c.currentRO; $r.UpdatedRO = [string][double]$c.updatedRO }
  }
}

# Build the new week's rows
$new = @()
foreach($r in $prevRows){
  $o = [pscustomobject][ordered]@{ Week=$Week; Type=$r.Type; Name=$r.Name; PY=$r.PY; CurrentOutlook=""; CurrentRO=""; UpdatedRO="" }
  if($r.Type -eq "Category"){ $o.CurrentOutlook = [string]((Num $r.CurrentOutlook) + (Num $r.CurrentRO) + (Num $r.UpdatedRO)) }
  else { $o.CurrentOutlook = [string](Num $r.CurrentOutlook) }
  $new += $o
}

# Write back: replace the target week's (blank) rows, or append
$out = @(); $placed = $false
foreach($r in $all){
  if($r.Week -eq $Week){ if(-not $placed){ $out += $new; $placed = $true } } else { $out += $r }
}
if(-not $placed){ $out += $new }
try { $out | Export-Csv $csv -NoTypeInformation -Encoding UTF8 }
catch { throw "Could not write weekly_inputs.csv. Close it in Excel and try again. ($($_.Exception.Message))" }

Write-Host ""
Write-Host "Week $Week created from ${prev}:"
$new | Where-Object { $_.Type -eq "Category" } | ForEach-Object { "  {0,-10} Current Outlook {1,14:N0}   Current R/O {2,12:N0}" -f $_.Name,[double]$_.CurrentOutlook,[double]$_.CurrentRO } | Write-Host
Write-Host ""
Write-Host "Next: edit weekly_inputs.csv if anything changed (it opens now), save and close, then run refresh_report.ps1 (or log on again)."
if(-not $NoOpen){ Start-Process $csv }
