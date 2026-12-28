# Builds the gazetteer and links every evidence and search row to it. Run again after any edit.
#   in : gis\gazetteer_places.txt (the hand-made list), gis\cgndb_lookups.csv, data\evidence.csv,
#        data\searched_areas.csv, data\sources.csv, text\*
#   out: data\gazetteer.csv        one row per place per candidate position
#        data\gazetteer_links.csv  one row per evidence or search row per place it names
# No coordinate is typed here. A position is copied from the database or a printed source, or worked
# out from one by a cited distance and bearing, and then it is marked as an estimate.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$inv = [Globalization.CultureInfo]::InvariantCulture
function ConvertTo-Num($s) { [double]::Parse($s, $inv) }
$ev = @(Import-Csv "$root\data\evidence.csv" -Encoding UTF8)
$sa = @(Import-Csv "$root\data\searched_areas.csv" -Encoding UTF8)
$row = @{}; foreach ($r in $ev + $sa) { $row[$r.id] = $r }
$src = @{}; foreach ($s in Import-Csv "$root\data\sources.csv" -Encoding UTF8) { $k = @($s.PSObject.Properties)[0].Value; $src[$k] = $s }
$db = @{}; foreach ($d in Import-Csv "$root\gis\cgndb_lookups.csv" -Encoding UTF8) { $db[$d.id] = $d }
$mp = @{}; if (Test-Path "$root\gis\map_measurements.csv") { foreach ($d in Import-Csv "$root\gis\map_measurements.csv" -Encoding UTF8) { $mp["$($d.map),$($d.feature)"] = $d } }
$errors = @()

# --- read the hand-made list
$places = New-Object Collections.ArrayList; $byId = @{}; $cur = $null; $hand = @{}
foreach ($l in [IO.File]::ReadAllLines("$root\gis\gazetteer_places.txt", [Text.Encoding]::UTF8)) {
    if (-not $l.Trim() -or $l.StartsWith('#')) { continue }
    if ($l.StartsWith('!')) { $f = $l.Substring(1).Split('|'); foreach ($i in $f[0].Split(' ')) { $hand[$i] = @($f[1].Split(' ')) }; continue }
    if ($l.StartsWith('@')) {
        $f = $l.Substring(1).Split([char[]]'|', 6)
        if ($byId.ContainsKey($f[0])) { throw "place $($f[0]) listed twice" }
        $cur = [pscustomobject]@{ id = $f[0]; name = $f[1]; variants = $f[2]; modern = $f[3]; kind = $f[4]; pats = @(); cands = @(); no = $places.Count }
        # split the pattern on | but not inside brackets
        $depth = 0; $buf = ''
        foreach ($ch in $f[5].ToCharArray()) {
            if ($ch -eq '(' -or $ch -eq '[') { $depth++ } elseif ($ch -eq ')' -or $ch -eq ']') { $depth-- }
            if ($buf.EndsWith('\')) { if ($ch -eq '(') { $depth-- } elseif ($ch -eq ')') { $depth++ } }
            if ($ch -eq '|' -and $depth -eq 0) { $cur.pats += $buf; $buf = '' } else { $buf += $ch }
        }
        if ($buf) { $cur.pats += $buf }
        [void]$places.Add($cur); $byId[$cur.id] = $cur; continue
    }
    $f = $l.Split([char[]]'|', 6)
    if ($f.Count -lt 5 -or $f[0] -ne 'c') { throw "bad line: $l" }
    $cur.cands += [pscustomobject]@{ m = $f[1]; source = $f[2]; page = $f[3]; conf = $f[4]; note = [string]$f[5]; lat = $null; lon = $null; method = ''; working = ''; km = $null; done = $false }
}

# --- positions
function ConvertFrom-Dms($s) { $p = @($s.Trim().Split(' ') | ForEach-Object { ConvertTo-Num $_ }); $v = $p[0]; if ($p.Count -gt 1) { $v += $p[1] / 60 }; if ($p.Count -gt 2) { $v += $p[2] / 3600 }; $v }
function Get-Km($a, $b) { $c = [Math]::Cos(($a.lat + $b.lat) / 2 * [Math]::PI / 180); [Math]::Sqrt([Math]::Pow(($a.lat - $b.lat) * 111.2, 2) + [Math]::Pow(($a.lon - $b.lon) * 111.2 * $c, 2)) }
function Resolve-First($id, $depth) { if (-not $byId.ContainsKey($id)) { throw "unknown place $id" }; if ($depth -gt 8) { throw "circular position at $id" }; Resolve-Cand $byId[$id].cands[0] $id ($depth + 1); $byId[$id].cands[0] }
function Resolve-Cand($c, $id, $depth) {
    if ($c.done) { return }
    $kind, $arg = $c.m.Split([char[]]':', 2)
    switch ($kind) {
        'un' { $c.method = 'unlocated'; $c.working = 'no position could be worked out from the sources held' }
        'db' {
            if (-not $db.ContainsKey($arg)) { throw "$id`: $arg is not in cgndb_lookups.csv" }
            $d = $db[$arg]; $c.lat = ConvertTo-Num $d.lat; $c.lon = ConvertTo-Num $d.lon
            $c.method = 'database'; $c.working = "position of '$($d.name)', record $arg, Canadian Geographical Names Database"
        }
        'pr' {
            $a = $arg.Split(','); $c.lat = ConvertFrom-Dms $a[0]; $c.lon = - (ConvertFrom-Dms $a[1])
            $c.method = 'printed in source'; $c.working = "as printed: $($a[0]) N, $($a[1]) W (degrees minutes seconds)"
        }
        'nr' {
            $a = $arg.Split(','); $p = Resolve-First $a[0] $depth; $c.lat = $p.lat; $c.lon = $p.lon; $c.km = $a[1]
            $c.method = 'estimate: near a named place'; $c.working = "put at $($byId[$a[0]].modern) ($($a[0])); the true spot is taken to be within about $($a[1]) km"
        }
        'bd' {
            $a = $arg.Split(','); $p = Resolve-First $a[0] $depth; $b = (ConvertTo-Num $a[1]) * [Math]::PI / 180; $k = ConvertTo-Num $a[2]
            $c.lat = $p.lat + $k * [Math]::Cos($b) / 111.2; $c.lon = $p.lon + $k * [Math]::Sin($b) / (111.2 * [Math]::Cos($p.lat * [Math]::PI / 180))
            $c.method = 'estimate: bearing and distance'; $c.working = "$($a[2]) km on true bearing $($a[1]) from $($byId[$a[0]].modern) ($($a[0]))"
        }
        'to' {
            $a = $arg.Split(','); $p = Resolve-First $a[0] $depth; $q = Resolve-First $a[1] $depth; $w = (ConvertTo-Num $a[2]) / (Get-Km $p $q)
            $c.lat = $p.lat + ($q.lat - $p.lat) * $w; $c.lon = $p.lon + ($q.lon - $p.lon) * $w
            $c.method = 'estimate: distance between named places'; $c.working = "$($a[2]) km from $($byId[$a[0]].modern) ($($a[0])) in a straight line toward $($byId[$a[1]].modern) ($($a[1]))"
        }
        'mp' {
            if (-not $mp.ContainsKey($arg)) { throw "$id`: $arg is not in map_measurements.csv" }
            $d = $mp[$arg]; $c.lat = ConvertTo-Num $d.latitude; $c.lon = ConvertTo-Num $d.longitude; $c.km = $d.error_km
            $c.method = 'estimate: measured on a map'; $c.working = "read off the map ($($d.mark)) and fitted to modern fixed points; the map misses its nearest fixed points by about $($d.error_km) km (gis\map_errors.csv, map $($d.map))"
        }
        'mr' {
            $a = $arg.Split(','); foreach ($k in 1, 2) { if (-not $mp.ContainsKey("$($a[0]),$($a[$k])")) { throw "$id`: $($a[0]),$($a[$k]) is not in map_measurements.csv" } }
            $f = $mp["$($a[0]),$($a[1])"]; $g = $mp["$($a[0]),$($a[2])"]; $p = Resolve-First $a[3] $depth
            $c.lat = $p.lat + (ConvertTo-Num $f.latitude) - (ConvertTo-Num $g.latitude); $c.lon = $p.lon + (ConvertTo-Num $f.longitude) - (ConvertTo-Num $g.longitude)
            $c.method = 'estimate: offset measured on a map'; $c.working = "the step between two marks on one map ($($g.mark); $($f.mark)), laid off from $($byId[$a[3]].modern) ($($a[3])), so the map's own shift drops out (map $($a[0]))"
        }
        default { throw "$id`: unknown method $kind" }
    }
    $c.done = $true
}
$lines = @{}
function Get-TextLine($source, $page) {
    $n = [int][regex]::Match($page, 'text L(\d+)').Groups[1].Value; if (-not $n) { return $null }
    if (-not $lines.ContainsKey($source)) {
        $file = @($src[$source].PSObject.Properties | ForEach-Object { [regex]::Match([string]$_.Value, '[\w\-]+\.txt').Value } | Where-Object { $_ })[0]
        if (-not $file) { return $null }; $lines[$source] = [IO.File]::ReadAllLines("$root\text\$file", [Text.Encoding]::UTF8)
    }
    $x = $lines[$source]; ($x[($n - 1)..([Math]::Min($n + 3, $x.Count - 1))] -join ' ')
}
$out = @()
foreach ($p in $places) {
    if (-not $p.cands) { $errors += "$($p.id): no candidate line"; continue }
    $i = 0
    foreach ($c in $p.cands) {
        $i++; Resolve-Cand $c $p.id 0
        $page = $c.page; $source = $c.source; $note = $c.note
        if ($page -match '^[ES]\d+$') {
            if (-not $row.ContainsKey($page)) { $errors += "$($p.id).$i cites missing row $page"; continue }
            $r = $row[$page]; if ($r.source -ne $source) { $errors += "$($p.id).$i says $source but $page is $($r.source)" }
            $note = "Row $page. $note".Trim(); $page = $r.page
        }
        if ($c.method -eq 'database' -and $source -eq 'CGNDB') { $page = 'record ' + $page.Replace('id ', '') }
        elseif ($source -and -not $src.ContainsKey($source)) { $errors += "$($p.id).$i source '$source' is not in sources.csv" }
        if (-not $source -and $c.method -ne 'unlocated') { $errors += "$($p.id).$i has a position but no source" }
        if ($c.method -eq 'printed in source') {
            $t = Get-TextLine $source $page
            $ocr = [regex]::Match($note, 'misreads (\d+) as (\d+)'); if ($ocr.Success -and $t) { $t = $t.Replace($ocr.Groups[2].Value, $ocr.Groups[1].Value) }   # only a misreading declared in the note
            if (-not $t) { $errors += "$($p.id).$i printed figure: text line not found" }
            else { foreach ($half in $c.m.Substring(3).Split(',')) { foreach ($v in $half.Split(' ')) { if ($v -ne '0' -and $t -notmatch "(?<!\d)0?$v(?!\d)") { $errors += "$($p.id).$i figure $v is not in the cited text ($source, $page)" } } } }
        }
        if ($c.conf -notin 'high', 'medium', 'low') { $errors += "$($p.id).$i confidence '$($c.conf)'" }
        if ($null -ne $c.lat -and ($c.lat -lt 60 -or $c.lat -gt 80 -or $c.lon -gt -60 -or $c.lon -lt -120)) { $errors += "$($p.id).$i lies outside the Arctic area" }
        $out += [pscustomobject][ordered]@{
            place_id = $p.id; candidate = $i; of = $p.cands.Count; name_as_written = $p.name; variant_spellings = $p.variants; modern_name = $p.modern; kind = $p.kind
            latitude = $(if ($null -ne $c.lat) { $c.lat.ToString('0.0000', $inv) } else { '' }); longitude = $(if ($null -ne $c.lon) { $c.lon.ToString('0.0000', $inv) } else { '' })
            position_method = $c.method; working = $c.working; source = $source; page = $page; confidence = $c.conf; notes = $note
        }
    }
}

# --- links
$strong = @(); $weak = @()
foreach ($p in $places) { foreach ($x in $p.pats) { $w = $x.StartsWith('~'); if ($w) { $x = $x.Substring(1) }; $only = ''; if ($x -cmatch '^[ES]:') { $only = $x[0]; $x = $x.Substring(2) }; $e = @($p, [regex]$x, [string]$only); if ($w) { $weak += , $e } else { $strong += , $e } } }
function Find-Places($text, $sets) {
    $hit = @{}
    foreach ($s in $sets) { if ($s[2] -and $s[2] -ne $tab) { continue }; $m = $s[1].Match($text); if ($m.Success -and $m.Length) { $k = $s[0].id; if (-not $hit.ContainsKey($k) -or $m.Index -lt $hit[$k].at) { $hit[$k] = [pscustomobject]@{ p = $s[0]; at = $m.Index; end = $m.Index + $m.Length; len = $m.Length; text = $m.Value } } } }
    # drop a match that lies inside a longer one ("Cape Felix" inside "south of Cape Felix")
    $all = @($hit.Values); $keep = foreach ($h in $all) { $in = $false; foreach ($g in $all) { if ($g -ne $h -and $g.at -le $h.at -and $g.end -ge $h.end -and ($g.len -gt $h.len -or $g.p.no -lt $h.p.no)) { $in = $true } }; if (-not $in) { $h } }
    @($keep | Sort-Object @{e = { [int]($_.p.kind -eq 'region') } }, at, @{e = { $_.p.no } })
}
$stretch = '(?i)^(from|between|von|zwi.chen)\b|\bbetween\b.+\band\b|\bfrom\b.+\bto\b|zwi.chen .+ und |\bvon\b.+\bbis\b|\bto and from\b'
$links = @(); $none = @(); $cache = @{}
foreach ($r in $ev + $sa) {
    $isE = $r.id[0] -eq 'E'
    $name = if ($isE) { $r.place_name_as_written } else { $r.area_as_written }
    $est = ($r.modern_location_estimate -replace '\s*\(estimate[^)]*\)\s*$', '').Trim()
    $tab = [string]$r.id[0]; $key = "$tab$name`n$est"
    if (-not $cache.ContainsKey($key)) {
        $res = @(); $ord = 0
        foreach ($seg in $name.Split(';')) {
            $seg = $seg.Trim(); $by = 'name'; $h = @(Find-Places $seg $strong)
            if ($h.Count) { $isS = $seg -match $stretch -and $h.Count -gt 1; $take = if ($isS) { $h } else { @($h[0]) }; foreach ($q in $take) { $res += [pscustomobject]@{ id = $q.p.id; k = $q.p.kind; rel = $(if ($isS) { 'stretch' } else { 'at' }); by = $by; t = $q.text } } }
        }
        if (-not $res.Count -or -not @($res | Where-Object { $_.k -ne 'region' }).Count) {
            # nothing, or only a whole region: see whether the row's own estimate is closer
            $h = @(Find-Places $est $strong); $isS = $est -match $stretch -and $h.Count -gt 1
            if ($h.Count -and ($h[0].p.kind -ne 'region' -or -not $res.Count)) { $take = if ($isS) { @($h | Where-Object { $_.p.kind -ne 'region' }) } else { @($h[0]) }; if (-not $take) { $take = @($h[0]) }; $res = @(foreach ($q in $take) { [pscustomobject]@{ id = $q.p.id; k = $q.p.kind; rel = $(if ($isS) { 'stretch' } else { 'at' }); by = 'modern estimate'; t = $q.text } }) + $res }
        }
        if (-not $res.Count) { $h = @(Find-Places $name $weak); if ($h.Count) { $res += [pscustomobject]@{ id = $h[0].p.id; k = $h[0].p.kind; rel = 'at'; by = 'phrase'; t = $h[0].text } } }
        $seen = @{}; $cache[$key] = @($res | Where-Object { if ($seen[$_.id]) { $false } else { $seen[$_.id] = 1; $true } })
    }
    $n = 0
    $mine = $cache[$key]; if ($hand.ContainsKey($r.id)) { $mine = @($hand[$r.id] | ForEach-Object { if (-not $byId.ContainsKey($_)) { throw "hand link to unknown place $_" }; [pscustomobject]@{ id = $_; k = $byId[$_].kind; rel = 'at'; by = 'by hand'; t = '' } }) }
    foreach ($q in $mine) { $n++; $links += [pscustomobject][ordered]@{ row_id = $r.id; n = $n; place_id = $q.id; relation = $(if ($q.k -eq 'region') { 'region' } else { $q.rel }); matched_on = $q.by; matched_text = $q.t; name_as_written = $name } }
    if (-not $n) { $none += $r; $links += [pscustomobject][ordered]@{ row_id = $r.id; n = 0; place_id = ''; relation = 'names no place'; matched_on = ''; matched_text = ''; name_as_written = $name } }
}
if ($errors) { $errors; throw "$($errors.Count) problems; nothing written" }
$out | Export-Csv "$root\data\gazetteer.csv" -NoTypeInformation -Encoding UTF8
$links | Export-Csv "$root\data\gazetteer_links.csv" -NoTypeInformation -Encoding UTF8
"places $($places.Count), candidate rows $($out.Count), unlocated $(@($out | Where-Object { $_.position_method -eq 'unlocated' }).Count), places with several candidates $(@($places | Where-Object { $_.cands.Count -gt 1 }).Count)"
"rows $($ev.Count + $sa.Count), linked $(@($links | Where-Object { $_.place_id } | Select-Object -ExpandProperty row_id -Unique).Count), naming no place $($none.Count)"
"matched on: " + (($links | Group-Object matched_on | ForEach-Object { "$($_.Name)=$($_.Count)" }) -join ', ')
