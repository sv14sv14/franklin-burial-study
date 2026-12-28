# build_final_map.ps1
# Builds docs/index.html, the public interactive map, from the project's tables.
#
#   powershell -ExecutionPolicy Bypass -File scripts\build_final_map.ps1
#
# The page is scripts/final_map_template.html with one block of data put in the place of
# its __DATA__ marker. Nothing is fetched from the network, by this script or by the page.
#
# Reads (and never changes):
#   scripts/final_map_template.html        the page: HTML, CSS and JavaScript
#   data/final_map_areas.json              the text of the click panels
#   data/scoring_weights.json              runs, report areas, weights, decisions, accounts
#   gis/scoring/run_*_cells.csv            the score of every 500 m cell, runs A and B
#   gis/scoring/run_*_areas.csv            the same added up by area (the figures shown)
#   gis/zones.geojson                      the 22 search zones
#   gis/searched_areas.geojson             which expedition searched which zone
#   gis/coastline/region_land.geojson      Natural Earth 1:10m land, cut to the region
#   gis/anchor_points.csv                  place names
#   gis/map_measurements.csv, gis/maps_measured.csv   the Terror wreck, read off a map
#   data/gazetteer.csv, data/gazetteer_links.csv      where each evidence row is placed
#   data/evidence_review.csv               which rows are of the Victory Point Note
#   docs/evidence_public.csv               the text of the evidence rows (public copy)
#   docs/searched_areas_public.csv         the text of the search rows (public copy)
#   results/ranked_sites.csv               the ranked single sites: the numbered pins
# Writes:
#   docs/index.html
#
# Text of an evidence or search row is taken only from the public copies in docs/, so a
# quotation withheld there is withheld here. The notes column is not used at all.
# The script stops with an error if an area of final_map_areas.json has no row in the
# areas tables or the reverse, if a figure of the areas tables disagrees with the cells,
# or if a row cited on the page is not in the public tables. It also stops if
# results/ranked_sites.csv is missing, has no scored row, names a zone that is not an area,
# or gives a site a figure or a position that disagrees with the cells.

param([string]$Root = '')
$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }
$watch = [Diagnostics.Stopwatch]::StartNew()
$inv = [Globalization.CultureInfo]::InvariantCulture
Add-Type -AssemblyName System.Web
$utf8NoBom = New-Object Text.UTF8Encoding $false

function Get-Full([string]$rel) { Join-Path $Root $rel }
function Read-All([string]$rel) { [IO.File]::ReadAllText((Get-Full $rel), [Text.Encoding]::UTF8) }
function To-Num([string]$s) { [double]::Parse($s, $inv) }
function Q([string]$s) { [System.Web.HttpUtility]::JavaScriptStringEncode($s, $true) }
function Fmt([double]$v, [int]$dec) {
    if ($dec -le 0) { return [Math]::Round($v).ToString('0', $inv) }
    return [Math]::Round($v, $dec).ToString('0.' + ('#' * $dec), $inv)
}
$script:urlsCut = 0
function Clean([string]$s) {
    # text for the page: trimmed, and with no web address in it (the page makes no outside request
    # and names none; the sources table in docs/ has the addresses)
    if ($null -eq $s) { return '' }
    $t = $s.Trim()
    if ($t.IndexOf('http') -ge 0) {
        $n = [regex]::Matches($t, 'https?://\S+').Count
        if ($n) { $script:urlsCut += $n; $t = [regex]::Replace($t, '\s*:?\s*https?://\S+', '') }
    }
    return $t
}
function Cap([string]$s) { if ($s.Length) { return $s.Substring(0, 1).ToUpper($inv) + $s.Substring(1) } return $s }
function Voice([string]$s) {
    # the weights file speaks of 'Claude' and 'the user'; the page speaks of the analyst and the project owner
    $t = $s
    $t = $t.Replace('against CLAUDE.md rule 3', "against the project's rule that Inuit testimony is weighted heavily")
    $t = $t.Replace('CLAUDE.md: inference rows', "The project's rules: inference rows")
    $t = $t.Replace('CLAUDE.md', "the project's rules")
    $t = $t.Replace('Claude', 'the analyst')
    $t = $t.Replace('the user', 'the project owner')
    return $t
}

Write-Host 'Building docs/index.html'

# ---------------------------------------------------------------- 1. weights, runs, areas
$weights = (Read-All 'data\scoring_weights.json') | ConvertFrom-Json
$runIds = @($weights.runs | ForEach-Object { $_.id })
if (($runIds -join ',') -ne 'A,B') { throw "scoring_weights.json: expected runs A and B, found $($runIds -join ',')" }
$runFile = @{}
foreach ($r in $weights.runs) { $runFile[$r.id] = $r.file }

$areas = [ordered]@{}
$areaOrder = New-Object Collections.Generic.List[string]
foreach ($run in $runIds) {
    $rows = @(Import-Csv (Get-Full "gis\scoring\$($runFile[$run])_areas.csv") -Encoding UTF8)
    $byId = [ordered]@{}
    foreach ($r in $rows) { $byId[$r.id] = $r; if ($run -eq 'A') { $areaOrder.Add($r.id) } }
    $areas[$run] = $byId
}
if (((@($areas.A.Keys) | Sort-Object) -join ',') -ne ((@($areas.B.Keys) | Sort-Object) -join ',')) { throw 'The areas tables of run A and run B do not list the same areas.' }
$groupIds = @($areas.A.Values | Where-Object { $_.part_of } | ForEach-Object { $_.part_of } | Select-Object -Unique)
$leafIds = @($areaOrder | Where-Object { $groupIds -notcontains $_ })
$leafIndex = @{}
for ($i = 0; $i -lt $leafIds.Count; $i++) { $leafIndex[$leafIds[$i]] = $i }

# ---------------------------------------------------------------- 2. panels: tokens and the two-way check
$panelRaw = Read-All 'data\final_map_areas.json'
$tokErr = New-Object Collections.Generic.List[string]
$tokCount = 0
$tokRe = [regex]'\{([AB])\.([A-Z][A-Z0-9]*)\.([a-z][a-z_0-9]*)(?:\.([A-Z]+))?(?::(\d))?\}'
$panelText = $tokRe.Replace($panelRaw, [Text.RegularExpressions.MatchEvaluator] {
        param($m)
        $run = $m.Groups[1].Value; $id = $m.Groups[2].Value; $f = $m.Groups[3].Value
        $sub = $m.Groups[4].Value; $dec = $m.Groups[5].Value
        $row = $areas[$run][$id]
        if ($null -eq $row) { $tokErr.Add("$($m.Value): no area $id in run $run"); return $m.Value }
        $script:tokCount++
        if ($f -eq 'from') {
            $mm = [regex]::Match($row.testimony_from, "\b$sub (\d+)%")
            if (-not $mm.Success) { $tokErr.Add("$($m.Value): '$($row.testimony_from)' has no $sub"); return $m.Value }
            return $mm.Groups[1].Value
        }
        $v = $row.$f
        if ($null -eq $v -or $v -eq '') { $tokErr.Add("$($m.Value): no column $f"); return $m.Value }
        if ($dec -ne '') { return [Math]::Round((To-Num $v), [int]$dec, [MidpointRounding]::AwayFromZero).ToString('F' + $dec, $inv) }
        return $v
    })
if ($tokErr.Count) { throw ("final_map_areas.json: tokens that could not be filled:`n  " + ($tokErr -join "`n  ")) }
$panels = $panelText | ConvertFrom-Json
if ($panelText -match '\{[AB]\.') { throw 'final_map_areas.json: a token in braces was left unfilled.' }

$panelAreaIds = @($panels.areas | Where-Object { $_.kind -eq 'area' } | ForEach-Object { $_.id })
$missingText = @($areaOrder | Where-Object { $panelAreaIds -notcontains $_ })
$missingRow = @($panelAreaIds | Where-Object { $areaOrder -notcontains $_ })
if ($missingText.Count) { throw "Areas in the areas tables with no entry in final_map_areas.json: $($missingText -join ', ')" }
if ($missingRow.Count) { throw "Areas in final_map_areas.json with no row in the areas tables: $($missingRow -join ', ')" }
foreach ($p in $panels.areas) {
    if ($p.kind -ne 'area') { continue }
    foreach ($run in $runIds) {
        if ($areas[$run][$p.id].name -ne $p.name) { throw "Area $($p.id): the name in final_map_areas.json is not the name in the areas table of run $run." }
    }
}
foreach ($need in 'SEA', 'ABOARD', 'OUTSIDE') {
    if (@($panels.areas | Where-Object { $_.id -eq $need }).Count -ne 1) { throw "final_map_areas.json: entry $need is missing." }
}
foreach ($k in $panels.written_for.PSObject.Properties) {
    $parts = $k.Name.Split('.')
    $now = $areas[$parts[0]][$parts[1]].($parts[2])
    if ($now -ne $k.Value) { Write-Warning "final_map_areas.json was written when $($k.Name) was $($k.Value); it is now $now. Read the panel text again: figures typed as plain numbers may be out of date." }
}
$panelOut = [ordered]@{ against_all = $panels.against_all; apart_note = $panels.apart_note; areas = $panels.areas }

# ---------------------------------------------------------------- 3. cells
# EPSG:3413: WGS 84, polar stereographic, true at 70 N, central meridian 45 W (as scripts/GeoTiff.cs)
$ellA = 6378137.0; $ellE = 0.0818191908426215; $rad = [Math]::PI / 180
function Ts([double]$p) { [Math]::Tan([Math]::PI / 4 - $p / 2) / [Math]::Pow((1 - $ellE * [Math]::Sin($p)) / (1 + $ellE * [Math]::Sin($p)), $ellE / 2) }
$kPolar = $ellA * [Math]::Cos(70 * $rad) / [Math]::Sqrt(1 - $ellE * $ellE * [Math]::Pow([Math]::Sin(70 * $rad), 2)) / (Ts (70 * $rad))
$px = [double]$weights.grid.cell_m
$cellKm2 = $px * $px / 1e6

$cellsA = @(Import-Csv (Get-Full "gis\scoring\$($runFile.A)_cells.csv") -Encoding UTF8)
$cellsB = @(Import-Csv (Get-Full "gis\scoring\$($runFile.B)_cells.csv") -Encoding UTF8)
$n = $cellsA.Count
if ($cellsB.Count -ne $n) { throw "Run A has $n cells and run B has $($cellsB.Count)." }
$landKm2 = 0.0
foreach ($c in $cellsA) { $landKm2 += (To-Num $c.land_share) * $cellKm2 }

$cr = New-Object int[] $n; $cc = New-Object int[] $n; $ca = New-Object int[] $n
$csA = New-Object int[] $n; $csB = New-Object int[] $n; $cte = New-Object int[] $n; $cdi = New-Object int[] $n
$ctA = New-Object int[] $n; $ctB = New-Object int[] $n; $cvi = New-Object int[] $n; $cse = New-Object int[] $n
$sumScore = @{ A = @{}; B = @{} }; $sumLand = @{}
foreach ($id in $leafIds) { $sumScore.A[$id] = 0.0; $sumScore.B[$id] = 0.0; $sumLand[$id] = 0.0 }
$sx = 0.0; $sy = 0.0; $xs = New-Object double[] $n; $ys = New-Object double[] $n
$maxCol = 0; $maxRow = 0
for ($i = 0; $i -lt $n; $i++) {
    $a = $cellsA[$i]; $b = $cellsB[$i]
    if ($a.row -ne $b.row -or $a.col -ne $b.col -or $a.report_area -ne $b.report_area) { throw "Cell $i differs between run A and run B (row, column or area)." }
    if (-not $leafIndex.ContainsKey($a.report_area)) { throw "Cell $($a.row),$($a.col): area '$($a.report_area)' is not in the areas table." }
    $row = [int]$a.row; $col = [int]$a.col
    $cr[$i] = $row; $cc[$i] = $col; $ca[$i] = $leafIndex[$a.report_area]
    if ($col -gt $maxCol) { $maxCol = $col }; if ($row -gt $maxRow) { $maxRow = $row }
    $scA = To-Num $a.score; $scB = To-Num $b.score; $ls = To-Num $a.land_share
    # the score of the cell against an average cell that is all land
    $csA[$i] = [int][Math]::Round($scA * $landKm2 / $cellKm2 * 100)
    $csB[$i] = [int][Math]::Round($scB * $landKm2 / $cellKm2 * 100)
    $cte[$i] = [int][Math]::Round((To-Num $a.terrain) * 100); $cdi[$i] = [int][Math]::Round((To-Num $a.distance) * 100)
    $ctA[$i] = [int][Math]::Round((To-Num $a.testimony) * 100); $ctB[$i] = [int][Math]::Round((To-Num $b.testimony) * 100)
    $cvi[$i] = [int][Math]::Round((To-Num $a.visibility) * 100); $cse[$i] = [int][Math]::Round((To-Num $a.searches) * 100)
    $sumScore.A[$a.report_area] += $scA; $sumScore.B[$a.report_area] += $scB; $sumLand[$a.report_area] += $ls * $cellKm2
    # where the grid sits: EPSG:3413 of the cell centre, less its column and row
    $lat = To-Num $a.lat_estimate; $lon = To-Num $a.lon_estimate
    $r = $kPolar * (Ts ($lat * $rad)); $l = ($lon + 45) * $rad
    $xs[$i] = $r * [Math]::Sin($l) - ($col + 0.5) * $px
    $ys[$i] = - $r * [Math]::Cos($l) + ($row + 0.5) * $px
    $sx += $xs[$i]; $sy += $ys[$i]
}
$x0 = $sx / $n; $y0 = $sy / $n
$worst = 0.0
for ($i = 0; $i -lt $n; $i++) { $d = [Math]::Max([Math]::Abs($xs[$i] - $x0), [Math]::Abs($ys[$i] - $y0)); if ($d -gt $worst) { $worst = $d } }
if ($worst -gt 30) { throw "The cells do not sit on a square grid in EPSG:3413 (worst misfit $([Math]::Round($worst)) m)." }
$gridW = $maxCol + 1; $gridH = $maxRow + 1

# the areas tables against the cells
$figErr = New-Object Collections.Generic.List[string]
foreach ($run in $runIds) {
    foreach ($id in $areaOrder) {
        $parts = @($leafIds | Where-Object { $_ -eq $id -or $areas[$run][$_].part_of -eq $id })
        $s = 0.0; $ld = 0.0
        foreach ($p in $parts) { $s += $sumScore[$run][$p]; $ld += $sumLand[$p] }
        $t = $areas[$run][$id]
        if ([Math]::Abs($s * 100 - (To-Num $t.share_pct)) -gt 0.0501) { $figErr.Add("run $run, $id`: share $($t.share_pct)% in the table, $([Math]::Round($s * 100, 2))% from the cells") }
        if ([Math]::Abs($ld - (To-Num $t.land_km2)) -gt 0.501) { $figErr.Add("run $run, $id`: land $($t.land_km2) km2 in the table, $([Math]::Round($ld, 1)) km2 from the cells") }
    }
}
if ($figErr.Count) { throw ("The areas tables disagree with the cells:`n  " + ($figErr -join "`n  ")) }
foreach ($need in 'N', 'S1', 'S2', 'U1', 'U2') { if (-not $areas.A.Contains($need)) { throw "The page text names area $need, which is not in the areas tables." } }
$pairs = [ordered]@{}
foreach ($run in $runIds) {
    $s = $sumScore[$run].S1 + $sumScore[$run].S2; $ld = $sumLand.S1 + $sumLand.S2
    $pairs[$run] = [ordered]@{ share = [Math]::Round($s * 100, 1); land = [Math]::Round($ld); times = [Math]::Round($s / ($ld / $landKm2), 2) }
}
$check = New-Object Collections.ArrayList
foreach ($i in 0, [int]($n / 5), [int](2 * $n / 5), [int](3 * $n / 5), [int](4 * $n / 5), ($n - 1)) {
    [void]$check.Add(@($cr[$i], $cc[$i], (To-Num $cellsA[$i].lat_estimate), (To-Num $cellsA[$i].lon_estimate)))
}
$cellsJson = '{"r":[' + ($cr -join ',') + '],"c":[' + ($cc -join ',') + '],"a":[' + ($ca -join ',') + '],"sA":[' + ($csA -join ',') + '],"sB":[' + ($csB -join ',') +
    '],"te":[' + ($cte -join ',') + '],"di":[' + ($cdi -join ',') + '],"tA":[' + ($ctA -join ',') + '],"tB":[' + ($ctB -join ',') + '],"vi":[' + ($cvi -join ',') + '],"se":[' + ($cse -join ',') + ']}'

# ---------------------------------------------------------------- 4. coastline
$landRaw = Read-All 'gis\coastline\region_land.geojson'
$rings = New-Object Collections.Generic.List[string]
$landPts = 0
foreach ($m in [regex]::Matches($landRaw, '"coordinates":\[(\[\[.*?\]\])\]\}')) {
    foreach ($ring in [regex]::Split($m.Groups[1].Value, '\]\],\[\[')) {
        $t = '[[' + $ring.Trim('[', ']') + ']]'
        $rings.Add($t); $landPts += [regex]::Matches($t, '\],\[').Count + 1
    }
}
if ($rings.Count -eq 0) { throw 'No coastline read from gis/coastline/region_land.geojson.' }
$landJson = '[' + ($rings -join ',') + ']'
$box = @(-105.5, 66.8, -92.0, 71.2)   # the box the coastline was cut to (scripts/clip_coastline.ps1)

# ---------------------------------------------------------------- 5. search zones and search rows
$sr = @(Import-Csv (Get-Full 'docs\searched_areas_public.csv') -Encoding UTF8)
$srById = @{}
foreach ($r in $sr) { $srById[$r.id] = $r }
$zoneGeo = (Read-All 'gis\zones.geojson') | ConvertFrom-Json
$exGeo = (Read-All 'gis\searched_areas.geojson') | ConvertFrom-Json
$exByZone = @{}
foreach ($f in $exGeo.features) {
    $p = $f.properties
    if (-not $exByZone.ContainsKey($p.zone)) { $exByZone[$p.zone] = New-Object Collections.ArrayList }
    $ids = @($p.rows -split '\s+' | Where-Object { $_ })
    foreach ($id in $ids) { if (-not $srById.ContainsKey($id)) { throw "gis/searched_areas.geojson names search row $id, which is not in docs/searched_areas_public.csv." } }
    $yr = 0; $ym = [regex]::Match([string]$p.years, '\d{4}'); if ($ym.Success) { $yr = [int]$ym.Value }
    [void]$exByZone[$p.zone].Add([pscustomobject]@{ name = [string]$p.expedition; years = [string]$p.years; yr = $yr; weight = [int]$p.weight_against_grave; ground = [string]$p.ground_state; ids = $ids })
}
$zoneParts = New-Object Collections.Generic.List[string]
$zoneIds = New-Object Collections.Generic.List[string]
foreach ($f in ($zoneGeo.features | Sort-Object { $_.properties.zone })) {
    $p = $f.properties; $g = $f.geometry
    if ($g.type -eq 'Point') { $shape = 'point'; $coords = '[[' + (Fmt ([double]$g.coordinates[0]) 4) + ',' + (Fmt ([double]$g.coordinates[1]) 4) + ']]' }
    elseif ($g.type -eq 'LineString') { $shape = 'line'; $coords = '[' + (($g.coordinates | ForEach-Object { '[' + (Fmt ([double]$_[0]) 4) + ',' + (Fmt ([double]$_[1]) 4) + ']' }) -join ',') + ']' }
    elseif ($g.type -eq 'Polygon') { $shape = 'polygon'; $coords = '[' + (($g.coordinates[0] | ForEach-Object { '[' + (Fmt ([double]$_[0]) 4) + ',' + (Fmt ([double]$_[1]) 4) + ']' }) -join ',') + ']' }
    else { throw "Zone $($p.zone): geometry $($g.type) is not handled." }
    $hw = 0.0; if ($shape -ne 'polygon') { $hw = [double]$p.half_width_km }
    $exs = @(); if ($exByZone.ContainsKey($p.zone)) { $exs = @($exByZone[$p.zone] | Sort-Object yr, name) }
    $exJson = ($exs | ForEach-Object { '{"name":' + (Q $_.name) + ',"years":' + (Q $_.years) + ',"weight":' + $_.weight + ',"ground":' + (Q $_.ground) + ',"ids":[' + (($_.ids | ForEach-Object { Q $_ }) -join ',') + ']}' }) -join ','
    $zoneParts.Add('{"id":' + (Q $p.zone) + ',"name":' + (Q (Clean $p.name)) + ',"shape":"' + $shape + '","c":' + $coords + ',"w":' + (Fmt $hw 2) +
        ',"clear":' + ([int]$p.clear_ground_searches) + ',"last":' + (Q ([string]$p.last_clear_ground_search)) + ',"gap":' + (Q (Clean $p.gap)) + ',"exp":[' + $exJson + ']}')
    $zoneIds.Add($p.zone)
}
$zonesJson = '[' + ($zoneParts -join ',') + ']'

$srParts = New-Object Collections.Generic.List[string]
$srQuotes = 0
foreach ($r in $sr) {
    $q = ''; if ($r.quote_status -like 'verbatim*') { $q = $r.exact_quote; $srQuotes++ }
    $wt = 0; if ($r.weight_against_grave -ne '') { $wt = [int]$r.weight_against_grave }
    $srParts.Add((Q $r.id) + ':{"so":' + (Q $r.source) + ',"pg":' + (Q $r.page) + ',"y":' + (Q $r.year_searched) + ',"who":' + (Q (Clean $r.searcher)) +
        ',"area":' + (Q (Clean $r.area_as_written)) + ',"season":' + (Q (Clean $r.season_and_conditions)) + ',"method":' + (Q (Clean $r.method)) +
        ',"found":' + (Q (Clean $r.what_was_found)) + ',"kind":' + (Q $r.kind) + ',"why":' + (Q (Clean $r.weight_reason)) + ',"w":' + $wt +
        ',"ground":' + (Q $r.ground_state) + ',"q":' + (Q $q) + ',"qs":' + (Q $r.quote_status) + '}')
}
$srJson = '{' + ($srParts -join ',') + '}'

# ---------------------------------------------------------------- 6. evidence rows and the places they are put at
$ev = @(Import-Csv (Get-Full 'docs\evidence_public.csv') -Encoding UTF8)
$evById = @{}
foreach ($r in $ev) {
    $evById[$r.id] = $r
    if (@('firsthand', 'secondhand', 'unclear', 'inference') -notcontains $r.firsthand_or_secondhand) { throw "Evidence row $($r.id): class '$($r.firsthand_or_secondhand)' is not firsthand, secondhand, unclear or inference." }
}
$relNames = @('direct', 'practice', 'ship', 'retreat', 'search', 'exclude')
$vpRows = @{}
foreach ($r in (Import-Csv (Get-Full 'data\evidence_review.csv') -Encoding UTF8)) { if ($r.account_group -eq 'Victory Point Note') { $vpRows[$r.id] = $true } }

$gaz = @(Import-Csv (Get-Full 'data\gazetteer.csv') -Encoding UTF8)
$place = @{}
$placeOrder = New-Object Collections.Generic.List[string]
$notLocated = @{}
foreach ($g in $gaz) {
    if ($g.kind -eq 'region' -or $g.latitude -eq '') { $notLocated[$g.place_id] = $true; continue }
    if (-not $place.ContainsKey($g.place_id)) {
        $nm = $g.modern_name; if (-not $nm) { $nm = $g.name_as_written }
        $place[$g.place_id] = [pscustomobject]@{ id = $g.place_id; n = (Clean $nm); kind = $g.kind; cands = (New-Object Collections.ArrayList); rows = (New-Object 'Collections.Generic.SortedSet[string]') }
        $placeOrder.Add($g.place_id)
    }
    [void]$place[$g.place_id].cands.Add($g)
}
$rowAt = @{}; $rowWhy = @{}
$rank = @{ 'at' = 3; 'stretch' = 2; 'region' = 1; 'names no place' = 0 }
foreach ($l in (Import-Csv (Get-Full 'data\gazetteer_links.csv') -Encoding UTF8)) {
    if (-not $l.row_id.StartsWith('E') -or -not $evById.ContainsKey($l.row_id)) { continue }
    if ($l.relation -eq 'at' -and $place.ContainsKey($l.place_id)) { [void]$place[$l.place_id].rows.Add($l.row_id); $rowAt[$l.row_id] = $true; continue }
    $k = 0; if ($rank.ContainsKey($l.relation)) { $k = $rank[$l.relation] }
    if ($l.relation -eq 'at' -and $notLocated.ContainsKey($l.place_id) -and @($gaz | Where-Object { $_.place_id -eq $l.place_id -and $_.kind -eq 'region' }).Count) { $k = 1 }
    if (-not $rowWhy.ContainsKey($l.row_id) -or $rowWhy[$l.row_id] -lt $k) { $rowWhy[$l.row_id] = $k }
}
$tally = [ordered]@{ total = $ev.Count; plotted = $rowAt.Count; placesOn = 0; placesOff = 0; onMapRows = 0; offMapRows = 0; unlocated = 0; stretch = 0; region = 0; noplace = 0; byRel = [ordered]@{} }
foreach ($r in $ev) {
    if ($rowAt.ContainsKey($r.id)) { continue }
    $k = 0; if ($rowWhy.ContainsKey($r.id)) { $k = $rowWhy[$r.id] }
    if ($k -eq 3) { $tally.unlocated++ } elseif ($k -eq 2) { $tally.stretch++ } elseif ($k -eq 1) { $tally.region++ } else { $tally.noplace++ }
}
$refOf = @{ 'BESET' = 'ships'; 'USHIP' = 'EREBUS' }   # drawn by the ships' positions and by the Erebus wreck, not as an evidence mark
$needE = New-Object 'Collections.Generic.SortedSet[string]'
$onRows = @{}
$placeParts = New-Object Collections.Generic.List[string]
function Cand-Json($g) {
    $src = $g.source + ', ' + $g.page
    if ($g.source -eq 'CGNDB') { $src = 'Canadian Geographical Names Database, ' + $g.page }
    $how = (Cap (Clean $g.working)).Replace('gis\', 'gis/').TrimEnd('.')
    return '{"lat":' + (Fmt (To-Num $g.latitude) 4) + ',"lon":' + (Fmt (To-Num $g.longitude) 4) + ',"conf":' + (Q $g.confidence) + ',"m":' + (Q $g.position_method) +
    ',"how":' + (Q $how) + ',"s":' + (Q (Clean $src)) + ',"notes":' + (Q (Clean $g.notes).Replace('gis\', 'gis/')) + '}'
}
foreach ($id in $placeOrder) {
    $p = $place[$id]
    if ($p.rows.Count -eq 0) { continue }
    $cands = @($p.cands | Sort-Object { [int]$_.candidate })
    $la = To-Num $cands[0].latitude; $lo = To-Num $cands[0].longitude
    $on = ($lo -gt $box[0] -and $lo -lt $box[2] -and $la -gt $box[1] -and $la -lt $box[3])
    if ($id -eq 'BESET') { $cands = @($cands | Where-Object { [int]$_.candidate -le 6 }) }   # the seventh is Hobson's slip of the pen; the ships panel says so
    foreach ($rid in $p.rows) { [void]$needE.Add($rid); if ($on) { $onRows[$rid] = $true } }
    if ($on) { $tally.placesOn++ } else { $tally.placesOff++ }
    $ref = ''; if ($refOf.ContainsKey($id)) { $ref = $refOf[$id] }
    $placeParts.Add('{"id":' + (Q $id) + ',"n":' + (Q $p.n) + ',"kind":' + (Q $p.kind) + ',"alt":' + $(if ($id -eq 'BESET') { 'false' } else { 'true' }) + ',"on":' + $(if ($on) { 'true' } else { 'false' }) +
        ',"ref":' + (Q $ref) + ',"c":[' + (($cands | ForEach-Object { Cand-Json $_ }) -join ',') + '],"rows":[' + (($p.rows | ForEach-Object { Q $_ }) -join ',') + ']}')
}
$placesJson = '[' + ($placeParts -join ',') + ']'
$tally.onMapRows = $onRows.Count
$tally.offMapRows = $tally.plotted - $onRows.Count
foreach ($rn in $relNames) { $tally.byRel[$rn] = 0 }
foreach ($rid in $onRows.Keys) { $rl = $evById[$rid].relevance; if ($relNames -notcontains $rl) { throw "Evidence row $rid`: relevance '$rl' is not one of the six layers." }; $tally.byRel[$rl]++ }

# ---------------------------------------------------------------- 7. every row cited on the page must be in the public tables
$template = Read-All 'scripts\final_map_template.html'
$idRe = [regex]'\b(?:E\d{4}|S\d{3})\b'
$parRe = [regex]'\((?>[^()]+|\((?>[^()]*)\))*\)'
$citeWarn = New-Object Collections.Generic.List[string]
$cited = New-Object 'Collections.Generic.SortedSet[string]'
function Test-Cites([string]$text, [string]$where, [bool]$strict) {
    $covered = @{}
    foreach ($pm in $parRe.Matches($text)) {
        foreach ($im in $idRe.Matches($pm.Value)) {
            $id = $im.Value; $covered[$pm.Index + $im.Index] = $true
            $row = $null
            if ($id[0] -eq 'E') { $row = $evById[$id] } else { $row = $srById[$id] }
            if ($null -eq $row) { continue }
            $pagePart = ($row.page -split '; text L')[0]
            $line = [regex]::Match($row.page, 'text L(\d+)').Groups[1].Value
            if ($strict) {
                if ($pm.Value.IndexOf($row.source) -lt 0) { $citeWarn.Add("$where`: $id is cited without its source ($($row.source))") }
                elseif ($pm.Value.IndexOf($pagePart) -lt 0) { $citeWarn.Add("$where`: $id is cited without its page ($pagePart)") }
                elseif ($line -and $pm.Value -notmatch "L$line\b") { $citeWarn.Add("$where`: $id is cited without its line (L$line)") }
            }
        }
    }
    foreach ($im in $idRe.Matches($text)) {
        $id = $im.Value
        if ($id[0] -eq 'E') { if (-not $evById.ContainsKey($id)) { throw "$where cites $id, which is not in docs/evidence_public.csv." } }
        else { if (-not $srById.ContainsKey($id)) { throw "$where cites $id, which is not in docs/searched_areas_public.csv." } }
        [void]$cited.Add($id)
        if ($strict -and -not $covered.ContainsKey($im.Index)) { $citeWarn.Add("$where`: $id stands outside brackets, with no source and page") }
    }
}
foreach ($p in $panels.areas) {
    $texts = @($p.summary, $p.limits, $p.status) + @($p.limits_basis) + @($p.for) + @($p.against) + @($p.points) + @($p.notes)
    if ($p.sections) { foreach ($s in $p.sections) { $texts += @($s.points) } }
    foreach ($t in $texts) { if ($t) { Test-Cites $t "final_map_areas.json, $($p.id)" $true } }
}
foreach ($t in $panels.against_all.points) { Test-Cites $t 'final_map_areas.json, against_all' $true }
Test-Cites $template 'final_map_template.html' $false

$accounts = New-Object Collections.ArrayList
$arrow = [string][char]0x2192
foreach ($a in $weights.testimony.accounts) {
    $wt = [double]$weights.testimony.class_weights.($a.class) * [double]$a.relevance
    if ($a.outside_grid) { $wt = 0 }
    $o = [ordered]@{ id = $a.id; name = $a.name; cls = $a.class; weight = $wt }
    if ($wt -gt 0) {
        $o.chain = $a.chain.Replace('->', $arrow); $o.evidence = $a.evidence; $o.why = (Voice $a.relevance_basis)
        Test-Cites ($a.evidence + ' ' + $a.relevance_basis) "scoring_weights.json, account $($a.id)" $false
    }
    [void]$accounts.Add($o)
}

# ---------------------------------------------------------------- 7b. the ranked single sites: the numbered pins
# A site is the ground within $siteKm of a position, and its score is the share of the whole score on that
# ground (scripts/build_ranked_sites.ps1). Only the rows with the status 'scored' are ranked. Entries that fall
# in the same 500 m cell have the same score and rank: they are one pin, named after the best-fixed of them,
# as in the table of README.md. Types, ids and counts are taken from the file; nothing about them is assumed.
$siteKm = 1.0     # the radius the file was made with; the figures are checked against the cells with it, below
$siteTopN = 20    # the pins shown at first and listed in the home panel: the best positions
$siteFile = Get-Full 'results\ranked_sites.csv'
if (-not (Test-Path $siteFile)) { throw 'results/ranked_sites.csv is missing: the map has no ranked sites to draw. Make it with scripts\build_ranked_sites.ps1, then build the map again.' }
$siteAll = @(Import-Csv $siteFile -Encoding UTF8)
if ($siteAll.Count -eq 0) { throw 'results/ranked_sites.csv has no rows.' }
$siteCols = @('rank', 'site_id', 'type', 'name', 'name_as_written', 'latitude', 'longitude', 'position_basis', 'position_confidence', 'grid_row', 'grid_col', 'zone', 'zone_name', 'search_zone',
    'score_share_pct', 'score_times_grid_average', 'rank_run_B', 'score_share_pct_run_B', 'land_km2_within_1km', 'vault_ground_km2', 'km_from_ships', 'terrain', 'distance', 'testimony', 'visibility',
    'chance_a_grave_was_missed', 'searched', 'searched_by', 'evidence_1', 'evidence_2', 'evidence_3', 'rows_naming_the_place', 'rank_best', 'rank_worst', 'rank_middle', 'runs_in_top_5', 'runs_in_top_10',
    'runs_in_top_20', 'runs_counted', 'rank_stability', 'same_ground_as', 'status')
$siteHave = @($siteAll[0].PSObject.Properties | ForEach-Object { $_.Name })
$siteLack = @($siteCols | Where-Object { $siteHave -notcontains $_ })
if ($siteLack.Count) { throw "results/ranked_sites.csv has no column: $($siteLack -join ', ')." }
$siteScored = @($siteAll | Where-Object { $_.status -eq 'scored' })
if ($siteScored.Count -eq 0) { throw 'results/ranked_sites.csv has no row with the status "scored": there is no ranked site to draw.' }

$siteErr = New-Object Collections.Generic.List[string]
$siteSeen = @{}
$siteIntCols = @('rank', 'grid_row', 'grid_col', 'rank_run_B', 'rank_best', 'rank_worst', 'rank_middle', 'runs_in_top_5', 'runs_in_top_10', 'runs_in_top_20', 'runs_counted')
$siteNumCols = @('latitude', 'longitude', 'score_share_pct', 'score_times_grid_average', 'score_share_pct_run_B', 'land_km2_within_1km', 'vault_ground_km2', 'km_from_ships', 'terrain', 'distance', 'testimony', 'visibility', 'chance_a_grave_was_missed')
$siteGood = New-Object Collections.ArrayList
for ($i = 0; $i -lt $siteScored.Count; $i++) {
    $r = $siteScored[$i]; $sid = [string]$r.site_id; $ok = $true
    if ($sid -notmatch '^[A-Za-z0-9-]+$') { $siteErr.Add("row $($i + 2) of the scored rows: the site id '$sid' is empty or has a character other than a letter, a figure or a hyphen"); continue }
    if ($siteSeen.ContainsKey($sid)) { $siteErr.Add("$sid is there twice"); continue }
    $siteSeen[$sid] = $true
    if (-not $r.name) { $siteErr.Add("$sid has no name"); $ok = $false }
    if (-not $areas.A.Contains([string]$r.zone)) { $siteErr.Add("$sid`: its zone '$($r.zone)' is not an area of the areas tables ($($areaOrder -join ', '))"); $ok = $false }
    $v = 0; $x = 0.0
    foreach ($c in $siteIntCols) { if (-not [int]::TryParse($r.$c, [ref]$v) -or $v -lt 0) { $siteErr.Add("$sid`: $c '$($r.$c)' is not a whole number"); $ok = $false } }
    foreach ($c in $siteNumCols) { if (-not [double]::TryParse($r.$c, [Globalization.NumberStyles]::Float, $inv, [ref]$x)) { $siteErr.Add("$sid`: $c '$($r.$c)' is not a number"); $ok = $false } }
    if ($ok) { [void]$siteGood.Add([pscustomobject]@{ row = $r; rank = [int]$r.rank; at = $i; cell = "$([int]$r.grid_row),$([int]$r.grid_col)" }) }
}
if ($siteErr.Count) { throw ("results/ranked_sites.csv:`n  " + ($siteErr -join "`n  ")) }

# the cells of the grid by row and column, to work the figures of a site out again
$cellIx = @{}
for ($i = 0; $i -lt $n; $i++) { $cellIx["$($cr[$i]),$($cc[$i])"] = $i }
$siteReach = [int][Math]::Ceiling($siteKm * 1000 / $px)
$siteShared = @('rank', 'zone', 'search_zone', 'score_share_pct', 'score_times_grid_average', 'rank_run_B', 'score_share_pct_run_B', 'land_km2_within_1km', 'vault_ground_km2', 'km_from_ships', 'terrain', 'distance',
    'testimony', 'visibility', 'chance_a_grave_was_missed', 'searched', 'searched_by', 'evidence_1', 'evidence_2', 'evidence_3', 'rank_best', 'rank_worst', 'rank_middle', 'runs_in_top_5', 'runs_in_top_10',
    'runs_in_top_20', 'runs_counted', 'rank_stability')
$confOrder = @{ 'high' = 0; 'medium' = 1; 'estimate' = 2; 'low' = 3 }   # the best-fixed entry names the pin, as in README.md

$siteByCell = [ordered]@{}
foreach ($g in ($siteGood | Sort-Object rank, at)) {
    if (-not $siteByCell.Contains($g.cell)) { $siteByCell[$g.cell] = New-Object Collections.ArrayList }
    [void]$siteByCell[$g.cell].Add($g.row)
}
$siteCells = New-Object Collections.ArrayList
$siteTypes = [ordered]@{}
$siteRuns = @{}
$siteWorst = @{ a = 0.0; b = 0.0; land = 0.0; off = 0.0 }
foreach ($key in @($siteByCell.Keys)) {
    $grp = @($siteByCell[$key] | Sort-Object { $o = $confOrder[[string]$_.position_confidence]; if ($null -eq $o) { 9 } else { $o } }, site_id)
    $f = $grp[0]; $ids = ($grp | ForEach-Object { $_.site_id }) -join ', '
    foreach ($c in $siteShared) { if (@($grp | ForEach-Object { [string]$_.$c } | Select-Object -Unique).Count -gt 1) { $siteErr.Add("$ids fall in the same 500 m cell but differ in $c") } }
    $row = [int]$f.grid_row; $col = [int]$f.grid_col
    # every entry of the cell must lie in the cell: the pin is drawn at the latitude and longitude, the score is of the cell
    foreach ($e in $grp) {
        $la = To-Num $e.latitude; $lo = To-Num $e.longitude
        if ($lo -le $box[0] -or $lo -ge $box[2] -or $la -le $box[1] -or $la -ge $box[3]) { $siteErr.Add("$($e.site_id)`: its position ($($e.latitude), $($e.longitude)) is outside the map"); continue }
        $rr = $kPolar * (Ts ($la * $rad)); $ll = ($lo + 45) * $rad
        $off = [Math]::Max([Math]::Abs(($rr * [Math]::Sin($ll) - $x0) / $px - ($col + 0.5)), [Math]::Abs(($y0 + $rr * [Math]::Cos($ll)) / $px - ($row + 0.5)))
        if ($off -gt $siteWorst.off) { $siteWorst.off = $off }
        if ($off -gt 0.6) { $siteErr.Add("$($e.site_id)`: its position ($($e.latitude), $($e.longitude)) is not in the cell it names (row $row, col $col): $([Math]::Round($off * $px)) m from the centre of that cell") }
    }
    # the figures of the site, worked out again from the cells of both runs
    $sA = 0.0; $sB = 0.0; $ld = 0.0
    for ($b = $row - $siteReach; $b -le $row + $siteReach; $b++) {
        for ($a = $col - $siteReach; $a -le $col + $siteReach; $a++) {
            if ((($a - $col) * ($a - $col) + ($b - $row) * ($b - $row)) * $px * $px -gt $siteKm * $siteKm * 1e6) { continue }
            $k = $cellIx["$b,$a"]; if ($null -eq $k) { continue }
            $sA += To-Num $cellsA[$k].score; $sB += To-Num $cellsB[$k].score; $ld += (To-Num $cellsA[$k].land_share) * $cellKm2
        }
    }
    $dA = [Math]::Abs($sA * 100 - (To-Num $f.score_share_pct)); $dB = [Math]::Abs($sB * 100 - (To-Num $f.score_share_pct_run_B)); $dL = [Math]::Abs($ld - (To-Num $f.land_km2_within_1km))
    if ($dA -gt $siteWorst.a) { $siteWorst.a = $dA }; if ($dB -gt $siteWorst.b) { $siteWorst.b = $dB }; if ($dL -gt $siteWorst.land) { $siteWorst.land = $dL }
    if ($dA -gt 0.002) { $siteErr.Add("$ids`: share $($f.score_share_pct)% in the file, $([Math]::Round($sA * 100, 3))% from the cells of run A") }
    if ($dB -gt 0.002) { $siteErr.Add("$ids`: share $($f.score_share_pct_run_B)% in run B in the file, $([Math]::Round($sB * 100, 3))% from the cells of run B") }
    if ($dL -gt 0.011) { $siteErr.Add("$ids`: land $($f.land_km2_within_1km) km2 in the file, $([Math]::Round($ld, 2)) km2 from the cells") }
    $own = $cellIx["$row,$col"]
    if ($null -ne $own -and $leafIds[$ca[$own]] -ne $f.zone) { $siteErr.Add("$ids`: zone $($f.zone) in the file, but the cell is in area $($leafIds[$ca[$own]])") }
    if ($areas.A[[string]$f.zone].name -ne $f.zone_name) { Write-Warning "results/ranked_sites.csv, $ids`: the name of zone $($f.zone) is not the name in the areas table. The file may be out of date." }

    $ents = New-Object Collections.ArrayList
    foreach ($e in $grp) {
        # the place of the gazetteer that a 'G-' entry is a position of, where the page has rows placed at it
        $plc = ''
        if ($e.site_id.StartsWith('G-')) {
            $rest = $e.site_id.Substring(2)
            if ($place.ContainsKey($rest)) { $plc = $rest } else { $mm = [regex]::Match($rest, '^(.+)-\d+$'); if ($mm.Success -and $place.ContainsKey($mm.Groups[1].Value)) { $plc = $mm.Groups[1].Value } }
            if ($plc -and $place[$plc].rows.Count -eq 0) { $plc = '' }
        }
        if ($e.rows_naming_the_place) { Test-Cites $e.rows_naming_the_place "results/ranked_sites.csv, $($e.site_id)" $false }
        $ty = Clean $e.type
        if ($siteTypes.Contains($ty)) { $siteTypes[$ty]++ } else { $siteTypes[$ty] = 1 }
        [void]$ents.Add([ordered]@{ id = $e.site_id; type = $ty; n = (Clean $e.name); w = (Clean $e.name_as_written); la = $e.latitude.Trim(); lo = $e.longitude.Trim()
                basis = (Clean $e.position_basis).Replace('gis\', 'gis/'); conf = (Clean $e.position_confidence); rows = (Clean $e.rows_naming_the_place); same = (Clean $e.same_ground_as); pl = $plc
            })
    }
    $evs = [string[]]@(@($f.evidence_1, $f.evidence_2, $f.evidence_3) | ForEach-Object { Clean $_ } | Where-Object { $_ })
    $bys = New-Object Collections.Generic.List[string]
    if ($f.searched_by.Trim()) { $parts = @((Clean $f.searched_by) -split '\); '); for ($q = 0; $q -lt $parts.Count; $q++) { $bys.Add($(if ($q -lt $parts.Count - 1) { $parts[$q] + ')' } else { $parts[$q] })) } }
    Test-Cites (($evs + $bys.ToArray()) -join ' ') "results/ranked_sites.csv, $($f.site_id)" $false
    $szId = ''; $mz = [regex]::Match($f.search_zone, '^(Z\d+)\s'); if ($mz.Success -and $zoneIds -contains $mz.Groups[1].Value) { $szId = $mz.Groups[1].Value }
    $siteRuns[[int]$f.runs_counted] = $true
    [void]$siteCells.Add([ordered]@{ r = $row; c = $col; rank = [int]$f.rank; top = ($siteCells.Count -lt $siteTopN); rankB = [int]$f.rank_run_B
            share = $f.score_share_pct.Trim(); shareB = $f.score_share_pct_run_B.Trim(); times = $f.score_times_grid_average.Trim()
            land = $f.land_km2_within_1km.Trim(); vault = $f.vault_ground_km2.Trim(); km = $f.km_from_ships.Trim(); zone = [string]$f.zone; sz = $szId; szName = (Clean $f.search_zone)
            f = [ordered]@{ terrain = $f.terrain.Trim(); distance = $f.distance.Trim(); testimony = $f.testimony.Trim(); visibility = $f.visibility.Trim(); searches = $f.chance_a_grave_was_missed.Trim() }
            searched = (Clean $f.searched); by = $bys.ToArray(); ev = $evs
            best = [int]$f.rank_best; worst = [int]$f.rank_worst; mid = [int]$f.rank_middle; t5 = [int]$f.runs_in_top_5; t10 = [int]$f.runs_in_top_10; t20 = [int]$f.runs_in_top_20; runs = [int]$f.runs_counted
            stab = (Clean $f.rank_stability); e = $ents.ToArray()
        })
}
if ($siteErr.Count) { throw ("results/ranked_sites.csv disagrees with itself or with the cells. If the scores were made again, run scripts\build_ranked_sites.ps1 again.`n  " + ($siteErr -join "`n  ")) }
$siteTop = [Math]::Min($siteTopN, $siteCells.Count)
$sites = [ordered]@{ km = $siteKm; top = $siteTop; n = $siteScored.Count; listed = $siteAll.Count; runs = $(if ($siteRuns.Count -eq 1) { [int]@($siteRuns.Keys)[0] } else { 0 }); types = $siteTypes; cells = $siteCells.ToArray() }

# ---------------------------------------------------------------- 8. names, wrecks, ships, weights
$anchors = New-Object Collections.ArrayList
foreach ($a in (Import-Csv (Get-Full 'gis\anchor_points.csv') -Encoding UTF8)) {
    if ($a.kind -eq 'printed') { continue }   # positions as printed in old sources: they are evidence, not place names
    $la = To-Num $a.lat; $lo = To-Num $a.lon
    if ($lo -le $box[0] -or $lo -ge $box[2] -or $la -le $box[1] -or $la -ge $box[3]) { continue }
    [void]$anchors.Add([ordered]@{ n = $a.name; lat = [Math]::Round($la, 4); lon = [Math]::Round($lo, 4) })
}
$regions = New-Object Collections.ArrayList
foreach ($rid in 'KWI', 'VSTRAIT', 'ADEL', 'BOOTHIA', 'QMG') {
    $g = $gaz | Where-Object { $_.place_id -eq $rid } | Select-Object -First 1
    if ($g -and $g.latitude) { [void]$regions.Add([ordered]@{ n = $g.modern_name; lat = (To-Num $g.latitude); lon = (To-Num $g.longitude) }) }
}
$meas = @(Import-Csv (Get-Full 'gis\map_measurements.csv') -Encoding UTF8)
$mapSrc = Import-Csv (Get-Full 'gis\maps_measured.csv') -Encoding UTF8 | Where-Object { $_.map -eq 'ST24' } | Select-Object -First 1
$tw = $meas | Where-Object { $_.map -eq 'ST24' -and $_.feature -eq 'TERRORWRECK' } | Select-Object -First 1
$ewm = $meas | Where-Object { $_.map -eq 'ST24' -and $_.feature -eq 'USHIP' } | Select-Object -First 1
$ew = $gaz | Where-Object { $_.place_id -eq 'USHIP' -and $_.candidate -eq '1' } | Select-Object -First 1
if (-not $tw -or -not $ew -or -not $ewm -or -not $mapSrc) { throw 'The wreck positions were not found (gazetteer USHIP candidate 1; map_measurements ST24 TERRORWRECK and USHIP).' }
if ($ew.latitude -ne $ewm.latitude -or $ew.longitude -ne $ewm.longitude) { throw 'Gazetteer USHIP candidate 1 is no longer the position measured on map ST24.' }
$wreckSrc = $mapSrc.source + ', ' + $mapSrc.page
$foundNote = ' (E0867, Taichman 2024, sec. Discussion; text L61). That row is a modern author' + "'" + 's statement, classed as inference, not the account of a witness.'
$wrecks = @(
    [ordered]@{ id = 'EREBUS'; name = 'Wreck of HMS Erebus'; short = 'Erebus wreck'; lat = (To-Num $ew.latitude); lon = (To-Num $ew.longitude); err = $ewm.error_km; mark = $ewm.mark; src = $wreckSrc
        found = 'The wreck of HMS Erebus was located in 2014, partly from Inuit testimony' + $foundNote
    },
    [ordered]@{ id = 'TERROR'; name = 'Wreck of HMS Terror'; short = 'Terror wreck'; lat = (To-Num $tw.latitude); lon = (To-Num $tw.longitude); err = $tw.error_km; mark = $tw.mark; src = $wreckSrc
        found = 'The wreck of HMS Terror was located in 2016, partly from Inuit testimony' + $foundNote
    })
Test-Cites $foundNote 'wreck panels' $true
$ships = New-Object Collections.ArrayList
$ship7 = $null
foreach ($g in ($gaz | Where-Object { $_.place_id -eq 'BESET' } | Sort-Object { [int]$_.candidate })) {
    $c = [int]$g.candidate
    if ($c -le 6) {
        [void]$ships.Add([ordered]@{ n = $c; lat = (To-Num $g.latitude); lon = (To-Num $g.longitude); conf = $g.confidence; m = $g.position_method
                how = (Cap (Clean $g.working)).Replace('gis\', 'gis/').TrimEnd('.'); s = ($g.source + ', ' + $g.page); notes = (Clean $g.notes)
            })
    }
    else { $ship7 = [ordered]@{ lon = (To-Num $g.longitude); s = ($g.source + ', ' + $g.page) } }
}
if ($ships.Count -ne 6) { throw "Expected six positions for the ships beset (gazetteer BESET candidates 1 to 6), found $($ships.Count)." }
if ([Math]::Abs($ships[0].lat - [double]$weights.ships.lat) -gt 0.001 -or [Math]::Abs($ships[0].lon - [double]$weights.ships.lon) -gt 0.001) { throw 'Gazetteer BESET candidate 1 is not the ships position the scoring uses.' }

$decisions = New-Object Collections.ArrayList
foreach ($dd in $weights.decisions.list) {
    $by = 'the analyst'; if ($dd.decided_by -eq 'user') { $by = 'the project owner' }
    [void]$decisions.Add([ordered]@{ call = $dd.call; question = $dd.question; was = $dd.was; now = $dd.now; by = $by; why = (Voice $dd.why) })
}
$areaZones = [ordered]@{}
foreach ($ra in $weights.report_areas.areas) {
    $zs = [string[]]@($ra.zone -split ';' | Where-Object { $zoneIds -contains $_ })
    $areaZones[$ra.id] = $zs
    if ($ra.group) { if (-not $areaZones.Contains($ra.group)) { $areaZones[$ra.group] = [string[]]@() }; $areaZones[$ra.group] = [string[]]@(@($areaZones[$ra.group]) + $zs | Select-Object -Unique) }
}
$w = [ordered]@{
    otherLand = [double]$weights.terrain.other_land; efold = [double]$weights.distance.efold_km
    cw        = [ordered]@{ firsthand = [double]$weights.testimony.class_weights.firsthand; secondhand = [double]$weights.testimony.class_weights.secondhand; unclear = [double]$weights.testimony.class_weights.unclear; inference = [double]$weights.testimony.class_weights.inference }
    floorT    = [double]$weights.testimony.floor; visRange = [double]$weights.visibility.range_km; visFloor = [double]$weights.visibility.floor
    det1      = [double]$weights.searches.detect.'1'; det2 = [double]$weights.searches.detect.'2'; hidden = [double]$weights.searches.hidden_share
    decisions = $decisions.ToArray(); accounts = $accounts.ToArray()
}

# the evidence rows the page needs: every row placed, and every row cited
foreach ($id in $cited) { if ($id[0] -eq 'E') { [void]$needE.Add($id) } }

$evParts = New-Object Collections.Generic.List[string]
$evQuotes = 0
foreach ($id in $needE) {
    $r = $evById[$id]
    $q = ''; if ($r.quote_status -like 'verbatim*') { $q = $r.exact_quote; $evQuotes++ }
    $evParts.Add((Q $id) + ':{"so":' + (Q $r.source) + ',"pg":' + (Q $r.page) + ',"y":' + (Q $r.year_recorded) + ',"inf":' + (Q (Clean $r.informant)) + ',"cl":' + (Q $r.firsthand_or_secondhand) +
        ',"rel":' + (Q $r.relevance) + ',"pl":' + (Q (Clean $r.place_name_as_written)) + ',"f":' + (Q (Clean $r.features_described)) + ',"q":' + (Q $q) + ',"qs":' + (Q $r.quote_status) +
        ',"vp":' + $(if ($vpRows.ContainsKey($id)) { 'true' } else { 'false' }) + '}')
}
$evJson = '{' + ($evParts -join ',') + '}'

# ---------------------------------------------------------------- 9. put it together
$d = [ordered]@{
    built     = (Get-Date).ToString('yyyy-MM-dd', $inv)
    grid      = [ordered]@{ w = $gridW; h = $gridH; px = $px; x0 = [Math]::Round($x0, 1); y0 = [Math]::Round($y0, 1); landKm2 = [Math]::Round($landKm2, 1); n = $n; check = $check.ToArray() }
    box       = $box
    areaIds   = [string[]]$leafIds
    areaOrder = [string[]]$areaOrder.ToArray()
    areas     = $areas
    areaZones = $areaZones
    pairs     = $pairs
    panels    = $panelOut
    anchors   = $anchors.ToArray()
    regions   = $regions.ToArray()
    tally     = $tally
    wrecks    = $wrecks
    ships     = $ships.ToArray()
    ship7     = $ship7
    sites     = $sites
    w         = $w
}
$dJson = ConvertTo-Json $d -Depth 12 -Compress
if ($dJson[$dJson.Length - 1] -ne '}') { throw 'Unexpected JSON.' }
$dJson = $dJson.Substring(0, $dJson.Length - 1) + ',"zones":' + $zonesJson + ',"srows":' + $srJson + ',"places":' + $placesJson + ',"erows":' + $evJson + '}'
$data = '{"cells":' + $cellsJson + ',"land":' + $landJson + ',"d":' + $dJson + '}'
if ($data.IndexOf('<') -ge 0) { throw 'The data block holds a "<" that was not escaped.' }

if ([regex]::Matches($template, '__DATA__').Count -ne 1) { throw 'final_map_template.html must hold the marker __DATA__ exactly once.' }
$html = $template.Replace('__DATA__', $data)

# nothing personal, and no outside address, may reach the page
$bad = New-Object Collections.Generic.List[string]
foreach ($pat in ':\\Users\\', ':/Users/', 'http', '//cdn', 'AppData') { if ($html.IndexOf($pat, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $bad.Add($pat) } }
if ($bad.Count) {
    $where = $html.IndexOf($bad[0], [StringComparison]::OrdinalIgnoreCase)
    throw "The page would hold '$($bad -join "', '")'. First at: ...$($html.Substring([Math]::Max(0, $where - 80), [Math]::Min(200, $html.Length - [Math]::Max(0, $where - 80))))..."
}
$atAll = [regex]::Matches($html, '@').Count
$atCss = [regex]::Matches($html, '@media').Count
$mail = [regex]::Matches($html, '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z]{2,}').Count

$outDir = Get-Full 'docs'
if (-not (Test-Path $outDir)) { throw "Folder not found: $outDir" }
$outFile = Join-Path $outDir 'index.html'
[IO.File]::WriteAllText($outFile, $html, $utf8NoBom)
$bytes = (Get-Item $outFile).Length

# ---------------------------------------------------------------- 10. report
Write-Host ("  cells            run A {0}, run B {1} (grid {2} by {3} of {4} m; land {5} km2)" -f $n, $cellsB.Count, $gridW, $gridH, $px, [Math]::Round($landKm2, 1))
Write-Host ("  grid fit         worst misfit of a cell centre {0} m" -f [Math]::Round($worst, 1))
Write-Host ("  areas            {0} in the tables ({1} leaf areas, {2} block), {3} panel entries, {4} figures filled in" -f $areaOrder.Count, $leafIds.Count, $groupIds.Count, @($panels.areas).Count, $tokCount)
Write-Host ("  places plotted   {0} on the map, {1} beyond its frame (listed in a panel)" -f $tally.placesOn, $tally.placesOff)
Write-Host ("  evidence rows    {0} in the public table; {1} placed: {2} on the map, {3} only at places beyond it" -f $tally.total, $tally.plotted, $tally.onMapRows, $tally.offMapRows)
Write-Host ("  not plotted      {0}: {1} name only a region, {2} only a stretch of coast, {3} no place, {4} a place that could not be located" -f ($tally.total - $tally.plotted), $tally.region, $tally.stretch, $tally.noplace, $tally.unlocated)
Write-Host ("  on the map by layer   " + (($relNames | ForEach-Object { "$_ $($tally.byRel[$_])" }) -join ', '))
Write-Host ("  rows in the page {0} evidence rows ({1} with their quotation), {2} search rows ({3} with their quotation)" -f $needE.Count, $evQuotes, $sr.Count, $srQuotes)
Write-Host ("  search zones     {0}, with {1} zone-by-expedition entries" -f $zoneIds.Count, @($exGeo.features).Count)
Write-Host ("  ranked sites     {0} entries at {1} positions (one numbered pin each); the {2} best positions are shown at first; {3} rows of the file are not ranked and not drawn" -f $siteScored.Count, $siteCells.Count, $siteTop, ($siteAll.Count - $siteScored.Count))
Write-Host ("  sites by type    " + ((@($siteTypes.Keys) | ForEach-Object { "$($siteTypes[$_]) $_" }) -join '; '))
Write-Host ("  sites checked    against the cells: share within {0:N4} (run A) and {1:N4} (run B) points of a per cent, land within {2:N3} km2, positions within {3:N0} m of the centre of their cell" -f $siteWorst.a, $siteWorst.b, $siteWorst.land, ($siteWorst.off * $px))
Write-Host ("  coastline        {0} rings, {1} points" -f $rings.Count, $landPts)
Write-Host ("  rows cited       {0} in the panel text, the template and the accounts" -f $cited.Count)
if ($script:urlsCut) { Write-Host ("  web addresses    {0} cut from the text shown" -f $script:urlsCut) }
Write-Host ("  '@' in the page  {0} ({1} are CSS @media rules; {2} look like an e-mail address)" -f $atAll, $atCss, $mail)
if ($citeWarn.Count) { Write-Warning ("Citations to look at:`n  " + ($citeWarn -join "`n  ")) }
if ($mail) { Write-Warning 'Something in the page looks like an e-mail address. Look before publishing.' }
Write-Host ("  page size        {0:N0} bytes ({1:N2} MB)" -f $bytes, ($bytes / 1MB))
if ($bytes -gt 3MB) { Write-Warning 'The page is over 3 MB.' }
Write-Host ("Wrote {0} in {1:N1} s" -f 'docs/index.html', $watch.Elapsed.TotalSeconds)
