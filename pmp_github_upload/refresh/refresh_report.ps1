# Refreshes the PMP Pipeline report: weekly inputs (weekly_inputs.csv, weekly_looker.csv) + live pacing from BigQuery.
# Usage: powershell -File refresh_report.ps1 [-Report <html path>] [-Week 10/12] [-Interactive] [-MinHours 2] [-SkipQuery]
#   -Interactive : if the Google login has expired, open the sign-in (used by the logon task)
#   -MinHours    : skip if the last successful refresh was within this many hours
#   -SkipQuery   : rebuild the report from the CSVs only (no BigQuery), e.g. right after editing numbers
param(
  [string]$Report = (Join-Path ([Environment]::GetFolderPath("Desktop")) "PMP_Pipeline_Report.html"),
  [string]$Week,
  [switch]$Interactive,
  [double]$MinHours = 0,
  [switch]$SkipQuery,
  [double]$HeavyHours = 6    # the big daily-analytics queries re-run at most this often (0 = every run)
)
$ErrorActionPreference = "Stop"
$OutputEncoding = New-Object Text.UTF8Encoding $false
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$log  = Join-Path $here "refresh.log"
. (Join-Path $here "weeks_lib.ps1")
function Log($m){ "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $m" | Add-Content $log }
function Last-Stamp($pattern){
  if(-not (Test-Path $log)){ return $null }
  $l = Get-Content $log | Where-Object { $_ -match $pattern } | Select-Object -Last 1
  if($l){ return [datetime]::ParseExact($l.Substring(0,19),"yyyy-MM-dd HH:mm:ss",$null) } else { return $null }
}

try {
  if($MinHours -gt 0 -and -not $SkipQuery){
    $last = Last-Stamp "  OK week="
    if($last -and ((Get-Date) - $last).TotalHours -lt $MinHours){ Log "SKIP refreshed $([int]((Get-Date)-$last).TotalMinutes) min ago"; return }
  }

  Ingest-Decisions $here { param($m) Log $m } $null
  Ensure-Weeks $here { param($m) Log $m }
  $inputs = Load-Inputs $here
  if(-not $Week){ $Week = Last-PopulatedWeek $inputs }
  if(-not $Week){ throw "No populated week found in weekly_inputs.csv" }
  $Week = Norm-Week $Week
  $history = Load-History $here
  $html = [IO.File]::ReadAllText($Report)

  if(-not $SkipQuery){
    $gcloud = Join-Path $env:LOCALAPPDATA "Google\Cloud SDK\google-cloud-sdk\bin\gcloud.cmd"
    $authOk = { cmd /c "`"$gcloud`" auth print-access-token >nul 2>&1"; $LASTEXITCODE -eq 0 }
    if(-not (& $authOk)){
      $lp = Last-Stamp "  LOGIN_PROMPT"
      if($Interactive -and (-not $lp -or ((Get-Date) - $lp).TotalHours -ge 4)){
        Log "LOGIN_PROMPT Google login expired, opening sign-in"
        cmd /c "`"$gcloud`" auth login --force"
      }
      if(-not (& $authOk)){ throw "Google login expired. Run: gcloud auth login --force" }
    }
    $bq = Join-Path $env:LOCALAPPDATA "Google\Cloud SDK\google-cloud-sdk\bin\bq.cmd"
    if(-not (Test-Path $bq)){ $bq = "bq" }

    function Run-Query($file){
      # Redirect a BOM-free temp copy into bq's stdin (PowerShell piping adds a BOM that BigQuery rejects)
      $sql = [IO.File]::ReadAllText((Join-Path $here $file)).TrimStart([char]0xFEFF)
      $tmp = Join-Path $env:TEMP "pmp_$file"
      [IO.File]::WriteAllText($tmp,$sql,(New-Object Text.UTF8Encoding $false))
      $out = cmd /c "`"$bq`" query --use_legacy_sql=false --format=json --max_rows=1000000 --quiet < `"$tmp`" 2>&1"
      $code = $LASTEXITCODE; Remove-Item $tmp -ErrorAction SilentlyContinue
      if($code -ne 0){ throw "bq failed for ${file}: $out" }
      $json = ($out | Out-String)
      $start = $json.IndexOf("["); if($start -lt 0){ throw "No JSON from ${file}: $json" }
      $rows = $json.Substring($start) | ConvertFrom-Json
      return @($rows | ForEach-Object { $_ } | ForEach-Object { $_ })   # bq can wrap rows in an extra array
    }
    function To-Map($rows,$rename){
      $m = [ordered]@{}
      foreach($r in $rows){
        $n = if($rename.ContainsKey($r.name)){ $rename[$r.name] } else { $r.name }
        $m[$n] = [ordered]@{ sl=[double]$r.pacing_sl; l7=[double]$r.pacing_l7; dod=[double]$r.rr_vs_yesterday_dod; d3=[double]$r.rr_vs_3d_ago }
      }
      return $m
    }
    $v1 = Run-Query "view1.sql"; $v2 = Run-Query "view2.sql"; $v3 = @(Run-Query "view3.sql")
    $d = @($v1)[0].data_thru
    $thru = if($d -is [datetime]){ $d } else { [datetime]::Parse([string]$d,[Globalization.CultureInfo]::InvariantCulture) }
    $history[$Week] = [ordered]@{
      dataThru   = $thru.ToString("MMM d, yyyy")
      asOf       = (Get-Date).ToString("MMM d, yyyy h:mm tt")
      cats       = To-Map $v1 @{ "UF"="Upfront" }
      salesTypes = To-Map $v2 @{}
      political  = [ordered]@{
        qStart=[string]$v3[0].q_start; qEnd=[string]$v3[0].q_end; dataThru=[string]$v3[0].data_thru
        daily=@($v3 | ForEach-Object { [ordered]@{ d=[string]$_.d; r=[double]$_.r } })
      }
    }
    $history["_latest"] = $history[$Week]
    Save-History $here $history

    # WBD political delivery detail (view13): runs every refresh so the report can hold it out of every view up to the weekly data date
    $v13 = @(Run-Query "view13.sql")
    $sbw = New-Object Text.StringBuilder
    [void]$sbw.Append("{""meta"":{""asOf"":" + (J ((Get-Date).ToString("MMM d, yyyy h:mm tt"))) + ",""dataThru"":" + (J $thru.ToString("yyyy-MM-dd")) + ",""qStart"":" + (J ([string]$v3[0].q_start)) + ",""qEnd"":" + (J ([string]$v3[0].q_end)) + "},""rows"":[")
    [void]$sbw.Append((($v13 | ForEach-Object { "[" + (J ([string]$_.d)) + "," + (J ([int]$_.py)) + "," + (J ([string]$_.seg)) + "," + (J ([string]$_.mkt)) + "," + (J ([string]$_.holdco)) + "," + (J ([string]$_.adv)) + "," + (J ([string]$_.deal)) + "," + (J ([double]$_.rev)) + "," + (J ([double]$_.imps)) + "]" }) -join ","))
    [void]$sbw.Append("]}")
    [IO.File]::WriteAllText((Join-Path $here "wbd_latest.json"),$sbw.ToString(),(New-Object Text.UTF8Encoding $false))
    Log "WBD political delivery: $($v13.Count) rows"

    # Omnicom ad hoc (view21 daily by account x bucket, view22 by deal): small, runs every refresh
    $v21 = @(Run-Query "view21.sql"); $v22 = @(Run-Query "view22.sql")
    $sbo = New-Object Text.StringBuilder
    [void]$sbo.Append("{""meta"":{""asOf"":" + (J ((Get-Date).ToString("MMM d, yyyy h:mm tt"))) + ",""dataThru"":" + (J $thru.ToString("yyyy-MM-dd")) + ",""qStart"":" + (J ([string]$v3[0].q_start)) + "},""daily"":[")
    [void]$sbo.Append((($v21 | ForEach-Object { "[" + (J ([string]$_.d)) + "," + (J ([int]$_.py)) + "," + (J ([string]$_.adv)) + "," + (J ([string]$_.bucket)) + "," + (J ([double]$_.rev)) + "," + (J ([double]$_.imps)) + "]" }) -join ","))
    [void]$sbo.Append("],""deals"":[")
    [void]$sbo.Append((($v22 | ForEach-Object { "[" + (J ([string]$_.deal)) + "," + (J ([string]$_.name)) + "," + (J ([string]$_.adv)) + "," + (J ([string]$_.agency)) + "," + (J ([string]$_.bucket)) + "," + (J ([string]$_.mkt)) + "," + (J ([double]$_.qtd)) + "," + (J ([double]$_.qi)) + "," + (J ([double]$_.pq)) + "," + (J ([double]$_.pqi)) + "," + (J ([double]$_.l7)) + "," + (J ([double]$_.l7i)) + "," + (J ([double]$_.p7)) + "," + (J ([double]$_.p7i)) + "]" }) -join ","))
    [void]$sbo.Append("]}")
    [IO.File]::WriteAllText((Join-Path $here "omc_latest.json"),$sbo.ToString(),(New-Object Text.UTF8Encoding $false))
    Log "Omnicom ad hoc: $($v21.Count) daily rows, $($v22.Count) deals"

    # Daily Analytics: daily revenue by bucket (+PY), advertiser movers, SF account pacing, drill-down cube
    $dj0 = Join-Path $here "daily_latest.json"
    $heavy = (-not (Test-Path $dj0)) -or (((Get-Date) - (Get-Item $dj0).LastWriteTime).TotalHours -ge $HeavyHours) -or ((Get-Content $dj0 -Raw) -notmatch '"cube"') -or ((Get-Content $dj0 -Raw) -notmatch '"ov":') -or ((Get-Content $dj0 -Raw) -notmatch '"qoq":') -or ((Get-Content $dj0 -Raw) -notmatch '"ovd":') -or ((Get-Content $dj0 -Raw) -notmatch '"ovh":') -or (-not (Test-Path (Join-Path $here "sales_latest.json"))) -or ((Get-Content (Join-Path $here "sales_latest.json") -Raw) -notmatch '"fl":')
    if(-not $heavy){ Log "SKIP heavy daily queries (daily_latest.json is under $HeavyHours h old)" }
    if($heavy){
    $v4 = @(Run-Query "view4.sql"); $v5 = @(Run-Query "view5.sql"); $v6 = @(Run-Query "view6.sql"); $v7 = @(Run-Query "view7.sql"); $v8 = @(Run-Query "view8.sql"); $v9 = @(Run-Query "view9.sql"); $v11 = @(Run-Query "view11.sql"); $v12 = @(Run-Query "view12.sql"); $v14 = @(Run-Query "view14.sql"); $v15 = @(Run-Query "view15.sql"); $v16 = @(Run-Query "view16.sql"); $v17 = @(Run-Query "view17.sql"); $v18 = @(Run-Query "view18.sql"); $v19 = @(Run-Query "view19.sql"); $v20 = @(Run-Query "view20.sql"); $v23 = @(Run-Query "view23.sql"); $v24 = @(Run-Query "view24.sql")
    $curDates = @($v4 | Where-Object { [string]$_.py -eq "0" } | ForEach-Object { [string]$_.d } | Sort-Object)
    $dailyThru = $curDates[-1]
    $sb = New-Object Text.StringBuilder
    [void]$sb.Append("{")
    [void]$sb.Append("""asOf"":" + (J ((Get-Date).ToString("MMM d, yyyy h:mm tt"))))
    [void]$sb.Append(",""dataThru"":" + (J $dailyThru) + ",""qStart"":" + (J ([string]$v3[0].q_start)) + ",""qEnd"":" + (J ([string]$v3[0].q_end)) + ",""today"":" + (J ((Get-Date).ToString("yyyy-MM-dd"))))
    [void]$sb.Append(",""daily"":[" + (($v4 | ForEach-Object { "[" + (J ([string]$_.d)) + "," + (J ([int]$_.py)) + "," + (J ([string]$_.bucket)) + "," + (J ([string]$_.mkt)) + "," + (J ([double]$_.rev)) + "," + (J ([double]$_.imps)) + "]" }) -join ",") + "]")
    [void]$sb.Append(",""movers"":[" + (($v5 | ForEach-Object { "[" + (J ([string]$_.adv)) + "," + (J ([double]$_.rev_t0)) + "," + (J ([double]$_.rev_t1)) + "," + (J ([double]$_.avg7)) + "]" }) -join ",") + "]")
    [void]$sb.Append(",""acct"":[" + (($v6 | ForEach-Object { "[" + (J ([string]$_.adv)) + "," + (J ([string]$_.deal)) + "," + (J ([string]$_.opp)) + "," + (J ([string]$_.mkt)) + "," + (J ([string]$_.ae)) + "," + (J ([double]$_.qtd)) + "," + (J ([double]$_.l7)) + "," + (J ([double]$_.fc)) + "]" }) -join ",") + "]")
    [void]$sb.Append(",""dims"":[" + (($v7 | ForEach-Object { "[" + (J ([string]$_.dim)) + "," + (J ([string]$_.k)) + "," + $(if($_.pol -eq $null -or [string]$_.pol -eq ""){ "null" } else { J ([int]$_.pol) }) + "," + (J ([double]$_.v1)) + "," + (J ([double]$_.v2)) + "," + $(if($_.v3 -eq $null -or [string]$_.v3 -eq ""){ "null" } else { J ([double]$_.v3) }) + "]" }) -join ",") + "]")
    [void]$sb.Append(",""cube"":[" + (($v8 | ForEach-Object { "[" + (J ([string]$_.bucket)) + "," + (J ([string]$_.mkt)) + "," + (J ([string]$_.holdco)) + "," + (J ([string]$_.adv)) + "," + (J ([double]$_.qtd)) + "," + (J ([double]$_.py_qtd)) + "," + (J ([double]$_.l7)) + "]" }) -join ",") + "]")
    [void]$sb.Append(",""vis"":[" + (($v11 | ForEach-Object { "[" + (J ([string]$_.d)) + "," + (J ([double]$_.vis_w)) + "," + (J ([double]$_.vis_unw)) + "]" }) -join ",") + "]")
    [void]$sb.Append(",""bud"":[" + (($v12 | ForEach-Object { "[" + (J ([int]$_.year)) + "," + (J ([string]$_.kind)) + "," + (J ([string]$_.snap)) + "," + (J ([string]$_.quarter)) + "," + (J ([double]$_.rev)) + "," + (J ([double]$_.imps)) + "]" }) -join ",") + "]")
    # Executive Overview filter data (dictionary-encoded): daily grain (view14) and account grain (view15)
    $od = @{}; foreach($dn in "bucket","mkt","holdco","product","platform"){ $od[$dn] = New-Object System.Collections.Generic.List[string] }
    function OIdx($n,$v){ $l=$od[$n]; $i=$l.IndexOf([string]$v); if($i -lt 0){ $l.Add([string]$v); $i=$l.Count-1 }; return $i }
    $q0d = [datetime]::ParseExact([string]$v3[0].q_start,"yyyy-MM-dd",$null)
    $combo = @{}; $comboList = New-Object System.Collections.Generic.List[string]
    $orows = New-Object System.Collections.Generic.List[string]
    foreach($r in $v14){
      $key = "" + (OIdx "bucket" $r.bucket) + "," + (OIdx "mkt" $r.mkt) + "," + (OIdx "holdco" $r.holdco) + "," + (OIdx "product" $r.product) + "," + (OIdx "platform" $r.platform)
      if(-not $combo.ContainsKey($key)){ $combo[$key] = $comboList.Count; $comboList.Add($key) }
      $off = ([datetime]::ParseExact([string]$r.d,"yyyy-MM-dd",$null) - $q0d).Days
      $orows.Add("[" + ($off*2 + [int]$r.py) + "," + $combo[$key] + "," + [string][math]::Round([double]$r.rev) + "," + [string][math]::Round([double]$r.imps/1000) + "]")
    }
    $arows = New-Object System.Collections.Generic.List[string]; $adv = New-Object System.Collections.Generic.List[string]
    foreach($r in $v15){
      $ai = $adv.IndexOf([string]$r.adv); if($ai -lt 0){ $adv.Add([string]$r.adv); $ai = $adv.Count-1 }
      $arows.Add("[" + $ai + "," + (OIdx "bucket" $r.bucket) + "," + (OIdx "mkt" $r.mkt) + "," + (OIdx "holdco" $r.holdco) + "," + (OIdx "product" $r.product) + "," + (OIdx "platform" $r.platform) + "," + [string][double]$r.qtd + "," + [string][double]$r.py_qtd + "," + [string][double]$r.l7 + "," + [string][double]$r.t0 + "," + [string][double]$r.t1 + "]")
    }
    # historic lookback (Executive Overview): monthly grain by combo (view23) and by advertiser x bucket (view24); shares the dictionaries above
    $hmo = @(($v23 | ForEach-Object { [string]$_.mo }) + ($v24 | ForEach-Object { [string]$_.mo }) | Sort-Object -Unique)
    $hcombo = @{}; $hcomboList = New-Object System.Collections.Generic.List[string]; $hrows = New-Object System.Collections.Generic.List[string]
    foreach($r in $v23){
      $key = "" + (OIdx "bucket" $r.bucket) + "," + (OIdx "mkt" $r.mkt) + "," + (OIdx "holdco" $r.holdco) + "," + (OIdx "product" $r.product) + "," + (OIdx "platform" $r.platform)
      if(-not $hcombo.ContainsKey($key)){ $hcombo[$key] = $hcomboList.Count; $hcomboList.Add($key) }
      $hrows.Add("[" + [array]::IndexOf($hmo,[string]$r.mo) + "," + $hcombo[$key] + "," + [string][math]::Round([double]$r.rev) + "," + [string][math]::Round([double]$r.imps/1000) + "]")
    }
    $harows = New-Object System.Collections.Generic.List[string]
    foreach($r in $v24){
      $ai = $adv.IndexOf([string]$r.adv); if($ai -lt 0){ $adv.Add([string]$r.adv); $ai = $adv.Count-1 }
      $harows.Add("[" + [array]::IndexOf($hmo,[string]$r.mo) + "," + $ai + "," + (OIdx "bucket" $r.bucket) + "," + [string][math]::Round([double]$r.rev) + "]")
    }
    $ovhJson = ",""ovh"":{""mo"":[" + (($hmo | ForEach-Object { J $_ }) -join ",") + "],""combo"":[" + (($hcomboList | ForEach-Object { "[" + $_ + "]" }) -join ",") + "],""rows"":[" + ($hrows -join ",") + "],""acct"":[" + ($harows -join ",") + "]}"
    $dj = { param($l) "[" + (($l | ForEach-Object { J $_ }) -join ",") + "]" }
    [void]$sb.Append(",""ov"":{""dict"":{""bucket"":" + (& $dj $od["bucket"]) + ",""mkt"":" + (& $dj $od["mkt"]) + ",""holdco"":" + (& $dj $od["holdco"]) + ",""product"":" + (& $dj $od["product"]) + ",""platform"":" + (& $dj $od["platform"]) + ",""adv"":" + (& $dj $adv) + "},""combo"":[" + (($comboList | ForEach-Object { "[" + $_ + "]" }) -join ",") + "],""rows"":[" + ($orows -join ",") + "],""acct"":[" + ($arows -join ",") + "]}")
    [void]$sb.Append(",""qoq"":[" + (($v16 | ForEach-Object { "[" + (J ([string]$_.d)) + "," + (J ([int]$_.py)) + "," + (J ([string]$_.bucket)) + "," + (J ([double]$_.rev)) + "]" }) -join ",") + "]")
    # external deal id filter (Executive Overview): deal attributes + deal x day revenue
    $ovdIdx = @{}; $ovdDeals = New-Object System.Collections.Generic.List[string]
    foreach($r in $v19){ $ovdIdx[[string]$r.k] = $ovdDeals.Count; $a = $r.a; $ovdDeals.Add("[" + (J ([string]$r.k)) + "," + (J ([string]$a.adv)) + "," + (J ([string]$a.nm)) + "," + (J ([string]$a.bucket)) + "," + (J ([string]$a.mkt)) + "," + (J ([string]$a.holdco)) + "," + (J ([string]$a.product)) + "," + (J ([string]$a.platform)) + "," + [string][math]::Round([double]$r.tot) + "," + [string][math]::Round([double]$r.qtd) + "," + (J ([string]$a.gadv)) + "," + (J ([string]$r.dtyp)) + "," + (J ([string]$r.sold)) + "," + (J ([string]$r.sgrp)) + "," + (J ([string]$r.dae)) + "," + (J ([string]$r.pae)) + "," + (J ([string]$r.buyer)) + "," + (J ([string]$r.agcy)) + "," + (J ([string]$r.sect)) + "," + (J ([string]$r.dist)) + "," + (J ([string]$r.strm)) + "," + (J ([string]$r.pbkt)) + "," + [int]$r.fast + "," + [int]$r.bet + "," + [int]$r.mp + "]") }
    $ovdRows = New-Object System.Collections.Generic.List[string]
    foreach($r in $v18){ $di = $ovdIdx[[string]$r.k]; if($di -ne $null){ $ovdRows.Add("[" + $di + "," + [int]$r.o + "," + [string][double]$r.rev + "," + [string][double]$r.imps + "]") } }
    [void]$sb.Append(",""ovd"":{""deals"":[" + ($ovdDeals -join ",") + "],""rows"":[" + ($ovdRows -join ",") + "]}")
    Log "Overview deal filter: $($ovdDeals.Count) deals, $($ovdRows.Count) deal-days"
    [void]$sb.Append($ovhJson)
    Log "Overview lookback: $($hmo.Count) months, $($hrows.Count) combo rows, $($harows.Count) account rows"
    [void]$sb.Append("}")
    [IO.File]::WriteAllText((Join-Path $here "daily_latest.json"),$sb.ToString(),(New-Object Text.UTF8Encoding $false))

    # Sales deal grain, string columns dictionary-encoded to keep the file small
    $dimNames = "adv","ae","am","owner","agency","holdco","mkt","sold","seg","bkt"
    $dict = @{}; foreach($dn in $dimNames){ $dict[$dn] = New-Object System.Collections.Generic.List[string] }
    $idx = @{};  foreach($dn in $dimNames){ $idx[$dn] = @{} }
    $ix = { param($dn,$val) $val = [string]$val; if(-not $idx[$dn].ContainsKey($val)){ $idx[$dn][$val] = $dict[$dn].Count; $dict[$dn].Add($val) }; $idx[$dn][$val] }
    $sbs = New-Object Text.StringBuilder
    [void]$sbs.Append("{""meta"":{""asOf"":" + (J ((Get-Date).ToString("MMM d, yyyy h:mm tt"))) + ",""dataThru"":" + (J $dailyThru) + ",""qStart"":" + (J ([string]$v3[0].q_start)) + ",""qEnd"":" + (J ([string]$v3[0].q_end)) + ",""today"":" + (J ((Get-Date).ToString("yyyy-MM-dd"))) + "},")
    $rowsJs = New-Object System.Collections.Generic.List[string]
    foreach($x in $v9){
      $small = (([double]$x.qtd) + ([double]$x.fc)) -lt 5000
      $cells = @()
      foreach($dn in $dimNames){ $cells += [string](& $ix $dn $x.$dn) }
      $cells += (J ([string]$x.deal)); $cells += $(if($small){ "null" } else { J ([string]$x.opp) })
      foreach($n in "has_opp","src","qtd","l7","m1","m2","m3","pqtd","fc","f1","f2","f3","pace_rows"){ $cells += (J ([double]$x.$n)) }
      $rowsJs.Add("[" + ($cells -join ",") + "]")
    }
    $dictJs = ($dimNames | ForEach-Object { """$_"":[" + (($dict[$_] | ForEach-Object { J $_ }) -join ",") + "]" }) -join ","
    [void]$sbs.Append("""dict"":{" + $dictJs + "},")
    [void]$sbs.Append("""f"":[""adv"",""ae"",""am"",""owner"",""agency"",""holdco"",""mkt"",""sold"",""seg"",""bkt"",""deal"",""opp"",""has_opp"",""src"",""qtd"",""l7"",""m1"",""m2"",""m3"",""pqtd"",""fc"",""f1"",""f2"",""f3"",""pace_rows""],")
    [void]$sbs.Append("""rows"":[" + ($rowsJs -join ",") + "],")
    # daily revenue by deal (view17): deal keys dictionary-encoded, [keyIndex, dayOffset, revenue]
    $dk = New-Object System.Collections.Generic.List[string]; $dkIdx = @{}; $dly = New-Object System.Collections.Generic.List[string]
    foreach($x in $v17){ $kk = [string]$x.k; if(-not $dkIdx.ContainsKey($kk)){ $dkIdx[$kk] = $dk.Count; $dk.Add($kk) }; $dly.Add("[" + $dkIdx[$kk] + "," + [int]$x.off + "," + [string][double]$x.rev + "]") }
    $fl = New-Object System.Collections.Generic.List[string]; foreach($x in $v20){ $kk = [string]$x.k; if($dkIdx.ContainsKey($kk)){ $fl.Add((J $kk) + ":[" + (J ([string]$x.sf_s)) + "," + (J ([string]$x.sf_e)) + "," + (J ([string]$x.f)) + "," + (J ([string]$x.l)) + "," + (J ([string]$x.oid)) + "]") } }
    [void]$sbs.Append("""dk"":[" + (($dk | ForEach-Object { J $_ }) -join ",") + "],""dly"":[" + ($dly -join ",") + "],""fl"":{" + ($fl -join ",") + "}}")
    [IO.File]::WriteAllText((Join-Path $here "sales_latest.json"),$sbs.ToString(),(New-Object Text.UTF8Encoding $false))
    }
  }

  $js = "/*WEEKS_START*/ " + (Build-WeeksJs $inputs (Load-LookerRows $here) $history) + " /*WEEKS_END*/"
  if($html -notmatch '/\*WEEKS_START\*/'){ throw "WEEKS markers not found in report" }
  $new = [regex]::Replace($html,'/\*WEEKS_START\*/.*?/\*WEEKS_END\*/', { param($x) $js }, 'Singleline')
  $dj = Join-Path $here "daily_latest.json"
  if((Test-Path $dj) -and ($new -match '/\*DAILY_START\*/')){
    $dailyJs = "/*DAILY_START*/ const DAILY = " + ([IO.File]::ReadAllText($dj)) + "; /*DAILY_END*/"
    $new = [regex]::Replace($new,'/\*DAILY_START\*/.*?/\*DAILY_END\*/', { param($x) $dailyJs }, 'Singleline')
  }
  $wj = Join-Path $here "wbd_latest.json"
  if((Test-Path $wj) -and ($new -match '/\*WBD_START\*/')){
    $wbdJs = "/*WBD_START*/ const WBD = " + ([IO.File]::ReadAllText($wj)) + "; /*WBD_END*/"
    $new = [regex]::Replace($new,'/\*WBD_START\*/.*?/\*WBD_END\*/', { param($x) $wbdJs }, 'Singleline')
  }
  $oj = Join-Path $here "omc_latest.json"
  if((Test-Path $oj) -and ($new -match '/\*OMC_START\*/')){
    $omcJs = "/*OMC_START*/ const OMC = " + ([IO.File]::ReadAllText($oj)) + "; /*OMC_END*/"
    $new = [regex]::Replace($new,'/\*OMC_START\*/.*?/\*OMC_END\*/', { param($x) $omcJs }, 'Singleline')
  }
  $sj = Join-Path $here "sales_latest.json"
  if((Test-Path $sj) -and ($new -match '/\*SALES_START\*/')){
    $salesJs = "/*SALES_START*/ const SALES = " + ([IO.File]::ReadAllText($sj)) + "; /*SALES_END*/"
    $new = [regex]::Replace($new,'/\*SALES_START\*/.*?/\*SALES_END\*/', { param($x) $salesJs }, 'Singleline')
  }
  [IO.File]::WriteAllText($Report,$new,(New-Object Text.UTF8Encoding $false))
  if($SkipQuery){ Log "REBUILD from CSV (weeks: $($inputs.Keys -join ', ')) -> $Report" }
  else { Log "OK week=$Week dataThru=$($history[$Week].dataThru) -> $Report" }
} catch {
  Log "FAILED: $($_.Exception.Message)"
  throw
}
