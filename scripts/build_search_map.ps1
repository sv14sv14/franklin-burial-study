# Builds the map of searched areas from the tables. Run it again after any edit to them.
#   in : data\searched_areas.csv, data\searched_areas_review.csv, gis\anchor_points.csv, gis\zones.csv
#        gis\coastline\region_land.geojson (made by clip_coastline.ps1)
#        data\evidence.csv, data\evidence_review.csv, data\gazetteer.csv, data\gazetteer_links.csv
#   out: gis\zones.geojson, gis\searched_areas.geojson, gis\evidence_points.geojson, gis\searched_areas_map.html
# No coordinate is typed in this script. Every position comes from gis\anchor_points.csv, where
# each point cites its source, or, for evidence, from data\gazetteer.csv. Zones are corridors drawn between those points: estimates.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$inv = [Globalization.CultureInfo]::InvariantCulture
$utf8 = New-Object Text.UTF8Encoding($false)
$pts = @(Import-Csv "$root\gis\anchor_points.csv" -Encoding UTF8)
$zones = @(Import-Csv "$root\gis\zones.csv" -Encoding UTF8)
$rows = @(Import-Csv "$root\data\searched_areas.csv" -Encoding UTF8)
$rev = @(Import-Csv "$root\data\searched_areas_review.csv" -Encoding UTF8)
$pt = @{}; foreach ($p in $pts) { $pt[$p.name] = @([double]::Parse($p.lon, $inv), [double]::Parse($p.lat, $inv)) }
$row = @{}; foreach ($r in $rows) { $row[$r.id] = $r }

# --- checks: stop rather than draw something wrong
$known = @{}; foreach ($z in $zones) { $known[$z.zone] = 1 }
foreach ($z in $zones) { foreach ($a in $z.anchors.Split(';')) { if (-not $pt.ContainsKey($a)) { throw "$($z.zone): no anchor point named '$a'" } } }
if ($rev.Count -ne $rows.Count) { throw "review has $($rev.Count) lines, table has $($rows.Count)" }
foreach ($v in $rev) {
    if (-not $row.ContainsKey($v.id)) { throw "review line $($v.id) has no row" }
    foreach ($q in $v.zones.Split(';')) { if ($q -notin 'GEN', 'OUT' -and -not $known.ContainsKey($q)) { throw "$($v.id): unknown zone $q" } }
}

function Get-Geometry($z) {
    $c = @(); foreach ($a in $z.anchors.Split(';')) { $c += , $pt[$a] }
    if ($z.shape -eq 'point') { return [ordered]@{ type = 'Point'; coordinates = $c[0] } }
    if ($z.shape -eq 'polygon') { $c += , $c[0]; return [ordered]@{ type = 'Polygon'; coordinates = @(, $c) } }
    return [ordered]@{ type = 'LineString'; coordinates = $c }
}
# Years of search only: "before 1948" and dates of publication are not search years.
function Get-Years($lines) {
    $out = @()
    foreach ($v in $lines) {
        $y = $row[$v.id].year_searched
        if ($y -match 'dates of the works|published') { continue }
        $y = $y -replace 'before \d{4}', ''
        if ($y -match '^(\d{2})(\d{2})-(\d{2})$') { $y = "$($matches[1])$($matches[2]) $($matches[1])$($matches[3])" }
        $out += [regex]::Matches($y, '\d{4}') | ForEach-Object { $_.Value }
    }
    return @($out | Sort-Object -Unique)
}
$basis = 'estimate: drawn between the named anchor points (gis/anchor_points.csv); not a surveyed boundary and not the exact ground walked'

$zf = @(); $sf = @(); $zoneOut = @()
foreach ($z in $zones) {
    $geo = Get-Geometry $z
    $mine = @($rev | Where-Object { $_.mapped -eq 'yes' -and $z.zone -in $_.zones.Split(';') })
    $exp = @()
    foreach ($g in ($mine | Group-Object expedition)) {
        $best = ($g.Group | ForEach-Object { [int]$_.weight_against_grave } | Measure-Object -Maximum).Maximum
        $years = @(Get-Years $g.Group)
        $ids = @($g.Group | ForEach-Object { $_.id })
        $span = if ($years.Count -eq 0) { 'date not given' } elseif ($years.Count -eq 1) { $years[0] } else { "$($years[0])-$($years[-1])" }
        $state = @($g.Group | ForEach-Object { $_.ground_state } | Sort-Object -Unique) -join '; '
        $e = [ordered]@{ name = $g.Name; years = $span; weight = [int]$best; ground = $state; ids = $ids }
        $exp += , $e
        $sf += , ([ordered]@{ type = 'Feature'; geometry = $geo; properties = [ordered]@{ zone = $z.zone; zone_name = $z.name; expedition = $g.Name; years = $span; weight_against_grave = [int]$best; ground_state = $state; rows = ($ids -join ' '); half_width_km = [double]$z.half_width_km; geometry_basis = $basis } })
    }
    $exp = @($exp | Sort-Object { $_.years })
    $clear = @($exp | Where-Object { $_.weight -ge 2 })
    $last = [string](@(Get-Years @($mine | Where-Object { [int]$_.weight_against_grave -ge 2 })) | Select-Object -Last 1)
    $prop = [ordered]@{ zone = $z.zone; name = $z.name; clear_ground_searches = $clear.Count; last_clear_ground_search = $last; all_expeditions = $exp.Count; gap = $z.gap; half_width_km = [double]$z.half_width_km; anchors = $z.anchors; geometry_basis = $basis }
    $zf += , ([ordered]@{ type = 'Feature'; geometry = $geo; properties = $prop })
    $zoneOut += , ([ordered]@{ id = $z.zone; name = $z.name; shape = $z.shape; w = [double]$z.half_width_km; c = @($z.anchors.Split(';') | ForEach-Object { , $pt[$_] }); clear = $clear.Count; last = $last; gap = $z.gap; exp = $exp })
}
[IO.File]::WriteAllText("$root\gis\zones.geojson", ([ordered]@{ type = 'FeatureCollection'; features = $zf } | ConvertTo-Json -Depth 12), $utf8)
[IO.File]::WriteAllText("$root\gis\searched_areas.geojson", ([ordered]@{ type = 'FeatureCollection'; features = $sf } | ConvertTo-Json -Depth 12), $utf8)

# --- evidence points: position from the gazetteer, type from the first words of features_described
function Get-Type($fd) {
    $p = ($fd -split '[;,:(]')[0].Trim().ToLower()
    if ($p -match 'by (a |the )?searcher|by searchers|later expedition|explorers and|^negative|^not a|denied|^denial|modern|map label|treatment|treated|custom|belief|^ground|search|sea burial|identity|numbers? of|provenance|reliab|older inuit|aboard|visit to ship') { return 'other' }
    if ($p -match 'vault|tomb') { return 'vault' }
    if ($p -match 'grave|burial') { return 'grave' }
    if ($p -match 'boat place') { return 'camp' }
    if ($p -match 'cairn|marker|monument|stone structure') { return 'cairn' }
    if ($p -match 'camp|landing|boat') { return 'camp' }
    if ($p -match 'body|bodies|skeleton|bones|remains') { return 'bodies' }
    if ($p -match 'relic|record|document|paper|wreckage|cache|debris|traces') { return 'relic' }
    return 'other'
}
$gaz = @(Import-Csv "$root\data\gazetteer.csv" -Encoding UTF8)
$links = Import-Csv "$root\data\gazetteer_links.csv" -Encoding UTF8 | Group-Object row_id -AsHashTable -AsString
$evidence = @(Import-Csv "$root\data\evidence.csv" -Encoding UTF8)
$relev = @{}; foreach ($q in Import-Csv "$root\data\evidence_review.csv" -Encoding UTF8) { $relev[$q.id] = $q.relevance }
$place = [ordered]@{}; foreach ($g in $gaz) { if (-not $place.Contains($g.place_id)) { $place[$g.place_id] = [ordered]@{ rows = @(); marks = @{} } }; $place[$g.place_id].rows += $g }
$tally = [ordered]@{ total = $evidence.Count; excluded = 0; other = 0; vague = 0; unlocated = 0; plotted = 0; bodies = 0 }
$ef = @()
foreach ($e in $evidence) {
    if (-not $links.ContainsKey($e.id)) { throw "$($e.id) has no line in gazetteer_links.csv: run build_gazetteer.ps1" }
    if ($relev[$e.id] -eq 'exclude') { $tally.excluded++; continue }
    $ty = Get-Type $e.features_described; if ($ty -eq 'other') { $tally.other++; continue }
    $at = @($links[$e.id] | Where-Object { $_.relation -eq 'at' }); if (-not $at) { $tally.vague++; continue }
    $at = @($at | Where-Object { $place[$_.place_id].rows[0].latitude }); if (-not $at) { $tally.unlocated++; continue }
    if ($ty -eq 'bodies') { $tally.bodies++ } else { $tally.plotted++ }
    foreach ($a in $at) {
        $p = $place[$a.place_id]; $k = "$ty|$($e.firsthand_or_secondhand)"; if (-not $p.marks.ContainsKey($k)) { $p.marks[$k] = @() }; $p.marks[$k] += $e.id
        foreach ($c in $p.rows) {
            $ef += , ([ordered]@{ type = 'Feature'; geometry = [ordered]@{ type = 'Point'; coordinates = @([double]::Parse($c.longitude, $inv), [double]::Parse($c.latitude, $inv)) }; properties = [ordered]@{ evidence = $e.id; feature_type = $ty; testimony = $e.firsthand_or_secondhand; place_id = $a.place_id; place = $c.modern_name; candidate = [int]$c.candidate; candidates = [int]$c.of; confidence = $c.confidence; position_method = $c.position_method; source = $c.source; page = $c.page } })
        }
    }
}
$evOut = @(foreach ($k in $place.Keys) {
    $p = $place[$k]; if (-not $p.marks.Count) { continue }
    [ordered]@{ id = $k; n = $p.rows[0].modern_name
        c = @($p.rows | ForEach-Object { [ordered]@{ lat = [double]::Parse($_.latitude, $inv); lon = [double]::Parse($_.longitude, $inv); conf = $_.confidence; how = $_.working; m = $_.position_method; s = "$($_.source), $($_.page)" } })
        m = @($p.marks.Keys | Sort-Object | ForEach-Object { $x = $_.Split('|'); [ordered]@{ t = $x[0]; c = $x[1]; ids = @($p.marks[$_]) } }) }
})
$fs = @($ef | ForEach-Object { ConvertTo-Json $_ -Depth 6 -Compress })
[IO.File]::WriteAllText("$root\gis\evidence_points.geojson", '{"type":"FeatureCollection","features":[' + ($fs -join ",`n") + ']}', $utf8)
$ptOut = @($pts | ForEach-Object { [ordered]@{ n = $_.name; lon = [double]::Parse($_.lon, $inv); lat = [double]::Parse($_.lat, $inv); k = $_.kind; l = $_.label } })
$count = [ordered]@{ rows = $rows.Count; mapped = @($rev | Where-Object { $_.mapped -eq 'yes' }).Count; repeats = @($rev | Where-Object { $_.kind -eq 'repeat of another row' }).Count }
$land = [IO.File]::ReadAllText("$root\gis\coastline\region_land.geojson")
$rings = [regex]::Matches($land, '"coordinates":\[(\[\[.*?\]\])\]\}') | ForEach-Object { $_.Groups[1].Value }
if (-not $rings) { throw 'no land found in region_land.geojson' }
$json = [ordered]@{ zones = $zoneOut; points = $ptOut; count = $count; ev = $evOut; tally = $tally } | ConvertTo-Json -Depth 12 -Compress
$html = [IO.File]::ReadAllText("$root\scripts\search_map_template.html", [Text.Encoding]::UTF8).Replace('/*DATA*/null', $json).Replace('/*LAND*/[]', '[' + ($rings -join ',') + ']')
[IO.File]::WriteAllText("$root\gis\searched_areas_map.html", $html, $utf8)

"$($rows.Count) rows, $($count.mapped) mapped, $($count.repeats) repeats; $($zones.Count) zones, $($sf.Count) zone-expedition features"
foreach ($z in $zoneOut) { "{0} clear-ground searches {1} (last {2}), expeditions {3}: {4}" -f $z.id, $z.clear, $z.last, $z.exp.Count, $z.name }
"evidence rows: " + (($tally.Keys | ForEach-Object { "$_ $($tally[$_])" }) -join ", ") + "; places with points $($evOut.Count), marks $(($evOut | ForEach-Object { $_.m.Count } | Measure-Object -Sum).Sum)"
