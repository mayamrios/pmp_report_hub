# Shared helpers: read the weekly CSVs, merge saved pacing, and build the WEEKS data block for the report.
# Dot-sourced by refresh_report.ps1 and new_week.ps1.

function Read-Shared([string]$path){
  # Opens with FileShare.ReadWrite so it still works while the CSV is open in Excel
  $fs = [IO.File]::Open($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::ReadWrite)
  try { $sr = New-Object IO.StreamReader($fs,[Text.Encoding]::UTF8,$true); return $sr.ReadToEnd() } finally { $fs.Dispose() }
}

function Norm-Week($v){
  # Excel likes to turn 10/12 into a date, so accept the common spellings and return MM/dd
  $s = ([string]$v).Trim(); if(-not $s){ return "" }
  $mon = @{jan=1;feb=2;mar=3;apr=4;may=5;jun=6;jul=7;aug=8;sep=9;oct=10;nov=11;dec=12}
  if($s -match '^(\d{1,2})/(\d{1,2})(/\d{2,4})?$'){ return ("{0:00}/{1:00}" -f [int]$Matches[1],[int]$Matches[2]) }
  if($s -match '^(\d{1,2})-([A-Za-z]{3})$'){ return ("{0:00}/{1:00}" -f $mon[$Matches[2].ToLower()],[int]$Matches[1]) }
  if($s -match '^([A-Za-z]{3})-(\d{1,2})$'){ return ("{0:00}/{1:00}" -f $mon[$Matches[1].ToLower()],[int]$Matches[2]) }
  if($s -match '^\d{4}-(\d{2})-(\d{2})'){ return ("{0}/{1}" -f $Matches[1],$Matches[2]) }
  return $s
}

function IsBlank($v){ return [string]::IsNullOrWhiteSpace([string]$v) }

function Num($v){
  # Accepts 68506993, $68,506,993, (5,000,000), 5m, 500k, 12.5%
  if(IsBlank $v){ return [double]0 }
  $s = ([string]$v).Trim(); $neg = $false
  if($s -match '^\(.*\)$'){ $neg = $true; $s = $s.Trim('(',')') }
  $pct = $s.EndsWith('%'); $s = $s -replace '[\$,%\s]',''
  $k = 1.0
  if($s -match '[mM]$'){ $k = 1e6; $s = $s.Substring(0,$s.Length-1) } elseif($s -match '[kK]$'){ $k = 1e3; $s = $s.Substring(0,$s.Length-1) }
  $n = 0.0
  if(-not [double]::TryParse($s,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$n)){ throw "Cannot read number '$v'" }
  if($pct){ $n = $n / 100 }
  $n = $n * $k; if($neg){ $n = -$n }
  return $n
}

function Load-Inputs([string]$dir){
  $rows = (Read-Shared (Join-Path $dir "weekly_inputs.csv")) | ConvertFrom-Csv
  $weeks = [ordered]@{}
  foreach($r in $rows){
    $w = Norm-Week $r.Week; if(-not $w){ continue }
    if(-not $weeks.Contains($w)){ $weeks[$w] = New-Object System.Collections.ArrayList }
    $r.Week = $w; [void]$weeks[$w].Add($r)
  }
  return $weeks
}

function Is-BlankWeek($rows){
  foreach($r in $rows){ if($r.Type -eq "Category" -and -not (IsBlank $r.CurrentOutlook)){ return $false } }
  return $true
}

function Last-PopulatedWeek($inputs){
  $last = $null; foreach($k in $inputs.Keys){ if(-not (Is-BlankWeek $inputs[$k])){ $last = $k } }; return $last
}

function Load-LookerRows([string]$dir){
  $p = Join-Path $dir "weekly_looker.csv"; $out = @{}
  if(-not (Test-Path $p)){ return $out }
  foreach($r in ((Read-Shared $p) | ConvertFrom-Csv)){ $w = Norm-Week $r.Week; if($w){ $out[$w] = $r } }
  return $out
}

function ConvertTo-Hash($o){
  if($o -is [System.Management.Automation.PSCustomObject]){ $h = [ordered]@{}; foreach($p in $o.PSObject.Properties){ $h[$p.Name] = ConvertTo-Hash $p.Value }; return $h }
  if($o -is [System.Array]){ return ,@($o | ForEach-Object { ConvertTo-Hash $_ }) }
  return $o
}

function Load-History([string]$dir){
  $p = Join-Path $dir "pacing_history.json"
  if(-not (Test-Path $p)){ return [ordered]@{} }
  $h = ConvertTo-Hash ((Read-Shared $p) | ConvertFrom-Json)
  if($h -eq $null){ return [ordered]@{} }
  return $h
}

function Save-History([string]$dir,$history){
  [IO.File]::WriteAllText((Join-Path $dir "pacing_history.json"),($history | ConvertTo-Json -Depth 8),(New-Object Text.UTF8Encoding $false))
}

function Looker-Obj($r){
  $daily = @()
  if(-not (IsBlank $r.Daily)){ foreach($pair in ($r.Daily -split ';')){ $kv = $pair -split '=',2; if($kv.Count -eq 2){ $daily += ,@($kv[0].Trim(),(Num $kv[1])) } } }
  return [ordered]@{
    delivered=(Num $r.Delivered); pipeline=(Num $r.Pipeline); toFind=(Num $r.ToFind); reqPerDay=(Num $r.ReqPerDay)
    yesterday=(Num $r.Yesterday); yesterdayVsPrev=(Num $r.YesterdayVsPrev); avg7=(Num $r.Avg7); vs7=(Num $r.Vs7); qtdAvg=(Num $r.QtdAvg)
    projSL=(Num $r.ProjSL); projL7=(Num $r.ProjL7); yoy=(Num $r.YoY)
    impressions=(Num $r.Impressions); impsYoY=(Num $r.ImpsYoY); cpm=(Num $r.CPM); cpmYoY=(Num $r.CpmYoY)
    daily=$daily
  }
}

function Build-WeeksJs($inputs,$lookerRows,$history){
  $weeks = @(); $lastLooker = $null; $lastLookerThru = ""
  foreach($id in $inputs.Keys){
    $rows = $inputs[$id]; $blank = Is-BlankWeek $rows
    # weeks with no pacing of their own (new or blank) use the most recent refresh
    $hist = if($history.Contains($id)){ $history[$id] } elseif($history.Contains("_latest")){ $history["_latest"] } else { $null }
    $cats = @(); $sts = @()
    foreach($r in $rows){
      if($r.Type -eq "Category"){
        $c = [ordered]@{ name=$r.Name }
        if($r.Name -eq "Upfront"){ $c.short = "UF" }
        $c.core = @("Upfront","Scatter","P&G") -contains $r.Name
        $c.py = Num $r.PY; $c.outlook = Num $r.CurrentOutlook; $c.ro = Num $r.CurrentRO; $c.uro = Num $r.UpdatedRO
        $p = if($hist -and $hist.cats -and $hist.cats.Contains($r.Name)){ $hist.cats[$r.Name] } else { $null }
        $c.sl = if($p){ [double]$p.sl } else { 0 }; $c.l7 = if($p){ [double]$p.l7 } else { 0 }
        if($p -and $p.Contains("dod") -and $p.dod -ne $null){ $c.dod = [double]$p.dod; $c.d3 = [double]$p.d3 }
        if($r.Name -eq "Political"){ $c.political = $true; $c.note = "Pacing runs well above the outlook. Confirm whether the Political outlook should be raised." }
        $cats += ,$c
      } elseif($r.Type -eq "SalesType"){
        $s = [ordered]@{ name=$r.Name; outlook=(Num $r.CurrentOutlook) }
        $p = if($hist -and $hist.salesTypes -and $hist.salesTypes.Contains($r.Name)){ $hist.salesTypes[$r.Name] } else { $null }
        $s.sl = if($p){ [double]$p.sl } else { 0 }; $s.l7 = if($p){ [double]$p.l7 } else { 0 }
        if($p -and $p.Contains("dod") -and $p.dod -ne $null){ $s.dod = [double]$p.dod; $s.d3 = [double]$p.d3 }
        $sts += ,$s
      }
    }
    $q = "Q" + [math]::Ceiling([int]($id.Split('/')[0]) / 3)
    $w = [ordered]@{ id=$id; label="Week of $id"; dataThru=$(if($hist -and $hist.dataThru){ $hist.dataThru } else { "" }); quarter=$q }
    if($blank){ $w.blank = $true }
    if($hist -and $hist.asOf){ $w.asOf = $hist.asOf }
    $w.cats = $cats; $w.salesTypes = $sts
    if($hist -and $hist.political){ $w.political = $hist.political }
    if($blank){ $w.looker = [ordered]@{} }
    elseif($lookerRows.ContainsKey($id)){
      $w.looker = Looker-Obj $lookerRows[$id]; $lastLooker = $w.looker; $lastLookerThru = $lookerRows[$id].LookerThru
    } elseif($lastLooker){
      $copy = [ordered]@{}; foreach($k in $lastLooker.Keys){ $copy[$k] = $lastLooker[$k] }
      $copy.asOf = $lastLookerThru; $w.looker = $copy      # carried: the page shows an "as of" banner
    } else { $w.looker = [ordered]@{ delivered=0; pipeline=0; toFind=0; reqPerDay=0; yesterday=0; yesterdayVsPrev=0; avg7=0; vs7=0; qtdAvg=0; projSL=0; projL7=0; yoy=0; impressions=0; impsYoY=0; cpm=0; cpmYoY=0; daily=@(); asOf="no Looker data entered" } }
    $weeks += ,$w
  }
  return "const WEEKS = " + (ConvertTo-Json -InputObject $weeks -Depth 10 -Compress) + ";"
}

function Downloads-Path{
  try { $p = (New-Object -ComObject Shell.Application).NameSpace('shell:Downloads').Self.Path; if($p -and (Test-Path $p)){ return $p } } catch {}
  return (Join-Path $env:USERPROFILE "Downloads")
}

function Get-AllRows($inputs){
  $all = New-Object System.Collections.ArrayList
  foreach($k in $inputs.Keys){ foreach($r in $inputs[$k]){ [void]$all.Add($r) } }
  return ,$all
}

function Save-Rows([string]$dir,$rows){ $rows | Export-Csv (Join-Path $dir "weekly_inputs.csv") -NoTypeInformation -Encoding UTF8 }

# Applies PMP_decision_*.json files (from the report's "Submit changes" button) to weekly_inputs.csv.
# The newest file per week wins; a file is applied once (tracked in ingested.json).
function Ingest-Decisions([string]$dir,[scriptblock]$Logger,[string]$dl){
  if(-not $dl){ $dl = Downloads-Path }
  $statePath = Join-Path $dir "ingested.json"
  $state = [ordered]@{}
  if(Test-Path $statePath){ $s = ConvertTo-Hash ((Read-Shared $statePath) | ConvertFrom-Json); if($s){ $state = $s } }
  $latest = @{}
  foreach($f in (Get-ChildItem $dl -Filter "PMP_decision_*.json" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime)){
    try { $d = ConvertTo-Hash ((Read-Shared $f.FullName) | ConvertFrom-Json); $w = Norm-Week $d.week; if($w){ $latest[$w] = @{ file=$f; dec=$d } } } catch {}
  }
  $changed = $false
  foreach($w in @($latest.Keys)){
    $f = $latest[$w].file; $d = $latest[$w].dec; $stamp = [string]$f.LastWriteTimeUtc.Ticks
    if($state.Contains($w) -and $state[$w] -eq $stamp){ continue }
    $inputs = Load-Inputs $dir; $all = Get-AllRows $inputs
    $prevId = $null
    foreach($k in $inputs.Keys){ if($k -eq $w){ break }; if(-not (Is-BlankWeek $inputs[$k])){ $prevId = $k } }
    $rows = @(); if($inputs.Contains($w)){ $rows = @($inputs[$w]) }
    foreach($c in $d.categories){
      $r = $rows | Where-Object { $_.Type -eq "Category" -and $_.Name -eq $c.name } | Select-Object -First 1
      if(-not $r){ $r = [pscustomobject][ordered]@{ Week=$w; Type="Category"; Name=$c.name; PY=""; CurrentOutlook=""; CurrentRO=""; UpdatedRO="" }; [void]$all.Add($r); $rows += $r }
      if($c.py -ne $null -and [double]$c.py -ne 0){ $r.PY = [string][double]$c.py }
      elseif((IsBlank $r.PY) -and $prevId){ $pr = $inputs[$prevId] | Where-Object { $_.Type -eq "Category" -and $_.Name -eq $c.name } | Select-Object -First 1; if($pr){ $r.PY = $pr.PY } }
      $r.CurrentOutlook = [string][double]$c.currentOutlook; $r.CurrentRO = [string][double]$c.currentRO; $r.UpdatedRO = [string][double]$c.updatedRO
    }
    if($prevId){
      foreach($ps in @($inputs[$prevId] | Where-Object { $_.Type -eq "SalesType" })){
        $r = $rows | Where-Object { $_.Type -eq "SalesType" -and $_.Name -eq $ps.Name } | Select-Object -First 1
        if(-not $r){ $r = [pscustomobject][ordered]@{ Week=$w; Type="SalesType"; Name=$ps.Name; PY=""; CurrentOutlook=$ps.CurrentOutlook; CurrentRO=""; UpdatedRO="" }; [void]$all.Add($r); $rows += $r }
        elseif(IsBlank $r.CurrentOutlook){ $r.CurrentOutlook = $ps.CurrentOutlook }
      }
    }
    try { Save-Rows $dir $all }
    catch { & $Logger "INGEST pending for week ${w}: close weekly_inputs.csv in Excel ($($_.Exception.Message))"; continue }
    $state[$w] = $stamp; $changed = $true; & $Logger "INGEST applied $($f.Name) to week $w"
  }
  if($changed){ [IO.File]::WriteAllText($statePath,($state | ConvertTo-Json),(New-Object Text.UTF8Encoding $false)) }
}
function J($v){
  # JSON literal for a string / number / null (used to build the compact Daily Analytics data)
  if($v -eq $null){ return "null" }
  if($v -is [string]){ return ($v | ConvertTo-Json -Compress) }
  return [string]::Format([Globalization.CultureInfo]::InvariantCulture,"{0}",$v)
}
# Creates any missing weeks up to the current Monday by carrying the last populated week forward:
#   next Current Outlook = Current Outlook + Current R/O + Updated R/O ; next R/O columns start blank.
# Runs at the start of every refresh, so each Monday's week appears on its own.
function Ensure-Weeks([string]$dir,[scriptblock]$Logger){
  $inputs = Load-Inputs $dir; $last = Last-PopulatedWeek $inputs; if(-not $last){ return }
  $inv = [Globalization.CultureInfo]::InvariantCulture
  $today = (Get-Date).Date; $mon = $today.AddDays(-(([int]$today.DayOfWeek + 6) % 7))
  $p = $last.Split('/'); $ld = New-Object DateTime $today.Year,([int]$p[0]),([int]$p[1])
  if($ld -gt $today){ $ld = $ld.AddYears(-1) }
  $all = Get-AllRows $inputs; $prevId = $last; $created = @(); $d = $ld.AddDays(7)
  while($d -le $mon){
    $id = $d.ToString("MM/dd",$inv)
    if(-not $inputs.Contains($id) -or (Is-BlankWeek $inputs[$id])){
      $prev = @($all | Where-Object { $_.Week -eq $prevId })
      for($i = $all.Count - 1; $i -ge 0; $i--){ if($all[$i].Week -eq $id){ $all.RemoveAt($i) } }   # drop blank placeholder rows
      foreach($r in $prev){
        $o = [pscustomobject][ordered]@{ Week=$id; Type=$r.Type; Name=$r.Name; PY=$r.PY; CurrentOutlook=""; CurrentRO=""; UpdatedRO="" }
        if($r.Type -eq "Category"){ $o.CurrentOutlook = [string]((Num $r.CurrentOutlook) + (Num $r.CurrentRO) + (Num $r.UpdatedRO)) }
        else { $o.CurrentOutlook = [string](Num $r.CurrentOutlook) }
        [void]$all.Add($o)
      }
      $created += "$id (from $prevId)"
    }
    $prevId = $id; $d = $d.AddDays(7)
  }
  if($created.Count){
    try { Save-Rows $dir $all; & $Logger ("AUTO created week " + ($created -join ", ")) }
    catch { & $Logger "AUTO week creation pending: close weekly_inputs.csv in Excel ($($_.Exception.Message))" }
  }
}