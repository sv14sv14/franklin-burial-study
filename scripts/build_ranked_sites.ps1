# Ranked list of individual candidate sites (results\ranked_sites.csv), asked for by the user on 2026-12-28.
#   in : the same inputs as scripts\build_scores.ps1, data\gazetteer.csv, data\gazetteer_links.csv, data\evidence_review.csv
#   out: results\ranked_sites.csv            one row per site, ranked by run A
#        results\site_ranks_by_variation.csv  the rank of every scored site in every variation of the stress test
#        README.md                            the table between the two 'top20' markers is rewritten
#
# A SITE is the ground within -RadiusKm (1 km) of a position. Its score is the share of the whole score that lies on that
# ground, so every site is measured the same way whatever its kind. Two kinds of site are ranked together:
#   G  every position in the gazetteer that has coordinates (a named place, or one candidate position of a place);
#   T  the best ground of the northern block (N1, N2, N3) and of the east coast area (U1): the -BlockSites and -EastSites
#      discs of that radius with the largest score in run A, no two overlapping, found by the grid's own TopDiscs.
#      The user asked for those two areas. A third group, T-X, was added by Claude on 2026-12-28: the -ElsewhereSites best
#      discs of the rest of the grid. Without it the list left out ground that outscores most of it: in 18 of the 116
#      runs, run B as set among them, the best kilometre of the whole grid lay on the coast north of Victory Point (area
#      S1), where the gazetteer has no position. -ElsewhereSites 0 gives the list exactly as asked.
# A gazetteer position outside the scored grid, at sea, or that stands for a whole region cannot be scored; it is listed
# at the end without a rank, with the reason.
#
# It runs the first part of stress_test_scores.ps1 unchanged (which itself runs the first part of build_scores.ps1), so the
# grid, Get-Score and the list of variations are the builder's and the stress test's own. Nothing in gis\scoring\ is rewritten.
# Zones stay the unit of the ranking (CLAUDE.md rule 1, as reworded on 2026-12-28): this table is a second view of the
# same scores, and it keeps the rule's four conditions (zones kept, a site is ground and not a point, each site gives its
# score, zone and stability, no site is offered as the grave).
param([double]$RadiusKm = 1.0, [int]$BlockSites = 25, [int]$EastSites = 10, [int]$ElsewhereSites = 10, [switch]$BaseOnly)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path); $Config = "$root\data\scoring_weights.json"; $Only = ''
$inv = [Globalization.CultureInfo]::InvariantCulture
function Fmt($x, $f) { ([double]$x).ToString($f, $inv) }

$src = [IO.File]::ReadAllLines("$root\scripts\stress_test_scores.ps1"); $cut = -1
for ($i = 0; $i -lt $src.Count; $i++) { if ($src[$i] -like '$rowsA = New-Object*') { $cut = $i; break } }
if ($cut -lt 0) { throw 'stress_test_scores.ps1: the start of its loop was not found' }
$head = @(for ($i = 0; $i -lt $cut; $i++) { $l = $src[$i]; if ($l -match '^param\(' -or $l -match '^\$ErrorActionPreference' -or $l -match '^\$root = ' -or $l -match '^if \(-not \$OutDir\)') { continue }; $l }) -join "`n"
. ([scriptblock]::Create($head))
if ($BaseOnly) { $vars = @($vars | Where-Object { $_.id -eq 'base' }) }
# two variations change only the radius of the old 3 km zones; no cell's score moves, so they say nothing about a site
$vars = @($vars | Where-Object { $_.id -notin 'zone_radius_2', 'zone_radius_5' })
"variations counted: $($vars.Count) for each of $(@($cfg.runs).Count) runs"

# --- tables used for the wording of each row
$evi = @{}; foreach ($r in Import-Csv "$root\data\evidence.csv" -Encoding UTF8) { $evi[$r.id] = $r }
$sea = @{}; foreach ($r in Import-Csv "$root\data\searched_areas.csv" -Encoding UTF8) { $sea[$r.id] = $r }
$rel = @{}; $isInf = @{}; foreach ($r in Import-Csv "$root\data\evidence_review.csv" -Encoding UTF8) { $rel[$r.id] = $r.relevance; $isInf[$r.id] = ($r.firsthand_or_secondhand -eq 'inference') }
$linkBy = @{}; foreach ($r in Import-Csv "$root\data\gazetteer_links.csv" -Encoding UTF8) { if ($r.relation -ne 'at') { continue }; if (-not $linkBy.ContainsKey($r.place_id)) { $linkBy[$r.place_id] = New-Object Collections.ArrayList }; if ($linkBy[$r.place_id] -notcontains $r.row_id) { $null = $linkBy[$r.place_id].Add($r.row_id) } }
$relOrder = @{ 'direct' = 0; 'practice' = 1; 'ship' = 2; 'retreat' = 3; 'search' = 4; 'exclude' = 5 }
$accName = @{ SUP = "Su-pung-er's stone-covered place"; BAYNE = 'the Bayne story of a burial in a cemented vault'; VPMON = 'the monument at Point Victory'; CFCAMP = 'the Cape Felix camp'; KLUT = "Klutschak's reasoning"; TAICH = "Taichman's reading" }
$accCite = @{}; $accClass = @{}; foreach ($a in $cfg.testimony.accounts) { $accClass[$a.id] = [string]$a.class; if ([string]$a.evidence -match '^([^()]*?)\s*\(([^)]*)\)') { $accCite[$a.id] = "$($Matches[1]): $($Matches[2])" } else { $accCite[$a.id] = [string]$a.evidence } }
$classWords = @{ 1 = 'weak: under snow, in passing or one spot'; 2 = 'on foot on clear ground, or a modern survey'; 3 = 'a known site dug' }

# --- the base runs
$cellKm2 = [Math]::Pow($g.Px / 1000, 2); $base = @{}
foreach ($run in $cfg.runs) { $base[$run.id] = Get-Score ($cfgText | ConvertFrom-Json) $run.id }
$sA = $base['A']; $landTotal = 0.0; for ($k = 0; $k -lt $n; $k++) { $landTotal += $g.Land[$k] * $cellKm2 }
# the grid's own average of each factor over the land, to say which factors lift a site
$gridMean = @{}; foreach ($f in 'terr', 'dist', 'test', 'vis') { $t = 0.0; for ($k = 0; $k -lt $n; $k++) { $t += $g.Land[$k] * $sA[$f][$k] }; $gridMean[$f] = $t / ($landTotal / $cellKm2) }

# --- the sites
$sites = New-Object Collections.ArrayList
$blockIds = @($areas | Where-Object { $_.group } | ForEach-Object { [string]$_.id }); $eastId = 'U1'
if ($blockIds.Count -lt 1 -or -not ($areas | Where-Object { $_.id -eq $eastId })) { throw 'the block or the east coast area was not found among the report areas' }
function Get-AreaId($k) { if ($area[$k] -lt 0) { '' } else { [string]$areas[$area[$k]].id } }
# T: the best ground of the block and of the east coast area
$td = $g.TopDiscs($sA.p, $RadiusKm, 2000); $nb = 0; $ne = 0; $nx = 0
for ($i = 0; $i -lt $td.Length; $i += 2) {
    $k = [int]$td[$i]; $aid = Get-AreaId $k; $id = $null
    if ($aid -in $blockIds -and $nb -lt $BlockSites) { $nb++; $id = 'T-N-{0:00}' -f $nb; $what = 'terrain site, northern block' }
    elseif ($aid -eq $eastId -and $ne -lt $EastSites) { $ne++; $id = 'T-E-{0:00}' -f $ne; $what = 'terrain site, east coast area' }
    elseif ($aid -and $aid -notin $blockIds -and $aid -ne $eastId -and $nx -lt $ElsewhereSites) { $nx++; $id = 'T-X-{0:00}' -f $nx; $what = 'terrain site, rest of the grid' }
    if (-not $id) { continue }
    $null = $sites.Add([pscustomobject]@{ id = $id; type = $what; k = $k; lat = [double]$g.Lat[$k]; lon = [double]$g.Lon[$k]; name = 'Ground ' + (Get-Name $g.Lat[$k] $g.Lon[$k]); written = ''; place = ''; conf = 'estimate'
            basis = "estimate: the centre of a 500 m cell of the scoring grid (row $([Math]::Floor($k / $g.W)), col $($k % $g.W) of gis/scoring/run_A_north_cells.csv), chosen because the ground within $RadiusKm km of it scores highest; the grid is cut from ArcticDEM (Porter et al. 2023)"; why = '' })
}
# G: every gazetteer position
foreach ($r in Import-Csv "$root\data\gazetteer.csv" -Encoding UTF8) {
    if (-not $r.latitude) { continue }
    $lat = [double]::Parse($r.latitude, $inv); $lon = [double]::Parse($r.longitude, $inv)
    $id = 'G-' + $r.place_id; if ([int]$r.of -gt 1) { $id += '-' + $r.candidate }
    $nm = [string]$r.modern_name; if ([int]$r.of -gt 1) { $nm += " (position $($r.candidate) of $($r.of))" }
    $km = $g.KmFrom($lat, $lon); $dmin = [Linq.Enumerable]::Min([float[]]$km); $k = [Array]::IndexOf($km, $dmin); $why = ''
    if ($r.kind -eq 'region') { $why = 'not scored: the entry stands for a whole region, not a position' }
    elseif ($dmin -gt 0.36) { $why = 'not scored: outside the scored grid (north-west King William Island)' }
    $basis = "$($r.position_method): $($r.working) ($($r.source), $($r.page))"; if ($r.position_method -eq 'database') { $basis = "copied: $($r.working)" }
    $null = $sites.Add([pscustomobject]@{ id = $id; type = "gazetteer position ($($r.kind))"; k = $k; lat = $lat; lon = $lon; name = $nm; written = [string]$r.name_as_written; place = [string]$r.place_id; conf = [string]$r.confidence; basis = $basis; why = $why })
}
foreach ($s in $sites) {
    $cells = if ($s.why) { @() } else { $g.Disc($s.k, $RadiusKm) }; $land = 0.0; $vault = 0.0; foreach ($q in $cells) { $land += $g.Land[$q] * $cellKm2; $vault += $g.Vault[$q] * $cellKm2 }
    if (-not $s.why -and $land -lt 0.05) { $s.why = 'not scored: at sea (no land within 1 km); a burial through the ice is set aside, not scored' }
    $s | Add-Member -NotePropertyMembers @{ cells = [int[]]$cells; land = $land; vault = $vault; scored = (-not $s.why) }
}
$scored = @($sites | Where-Object scored); "sites: $($sites.Count) ($nb in the block, $ne on the east coast, $nx elsewhere, $(@($sites | Where-Object { $_.id -like 'G-*' }).Count) gazetteer positions); scored: $($scored.Count)"

# --- every run: the share on each site, and its rank among the scored sites (equal shares share a rank)
function Get-Shares($s) { $o = New-Object double[] $scored.Count; for ($i = 0; $i -lt $scored.Count; $i++) { $t = 0.0; foreach ($q in $scored[$i].cells) { $t += $s.p[$q] }; $o[$i] = $t }; , $o }
function Get-Ranks($sh) { $ord = @(0..($sh.Count - 1) | Sort-Object { -$sh[$_] }); $rk = New-Object int[] $sh.Count; $prev = [double]::NaN; $cur = 0; for ($j = 0; $j -lt $ord.Count; $j++) { $v = $sh[$ord[$j]]; if ($v -ne $prev) { $cur = $j + 1; $prev = $v }; $rk[$ord[$j]] = $cur }; , $rk }
$ranks = [ordered]@{}; $shares = @{}; $bestListed = 0; $notListed = New-Object Collections.ArrayList   # is the best kilometre of the whole grid, in each run, on the list?
foreach ($run in $cfg.runs) {
    foreach ($v in $vars) {
        if ($v.id -eq 'base') { $s = $base[$run.id] } else { $c = $cfgText | ConvertFrom-Json; foreach ($kk in $v.set.Keys) { Set-Path $c $kk $v.set[$kk] }; $s = Get-Score $c $run.id }
        $sh = Get-Shares $s; $key = "$($run.id)|$($v.id)"; $ranks[$key] = Get-Ranks $sh; if ($v.id -eq 'base') { $shares[$run.id] = $sh }
        $kb = [int]($g.TopDiscs($s.p, $RadiusKm, 1))[0]; $near = $false
        foreach ($q in $scored) { $dx = ($q.k % $g.W) - ($kb % $g.W); $dy = [Math]::Floor($q.k / $g.W) - [Math]::Floor($kb / $g.W); if (($dx * $dx + $dy * $dy) * $g.Px * $g.Px -lt 4e6 * $RadiusKm * $RadiusKm) { $near = $true; break } }
        if ($near) { $bestListed++ } else { $null = $notListed.Add("$key ($(Get-Name $g.Lat[$kb] $g.Lon[$kb]), $(Get-AreaId $kb))") }
    }
    "run $($run.id): $($vars.Count) variations done, $([int]$sw.Elapsed.TotalSeconds) s"
}
$keys = @($ranks.Keys); $NR = $keys.Count

# --- one row per site
function Get-Cite($id) { if ($evi.ContainsKey($id)) { "$id, $($evi[$id].source), $($evi[$id].page)" } elseif ($sea.ContainsKey($id)) { "$id, $($sea[$id].source), $($sea[$id].page)" } else { throw "row $id is cited but is in neither table" } }
$rows = New-Object Collections.ArrayList
for ($i = 0; $i -lt $scored.Count; $i++) {
    $s = $scored[$i]; $k = $s.k; $m = 0.0; $acc = @{ terr = 0.0; dist = 0.0; test = 0.0; vis = 0.0; srch = 0.0 }; $pa = @{}; $fit = 0.0
    foreach ($q in $s.cells) { $pp = $sA.p[$q]; if ($pp -le 0) { continue }; $m += $pp; foreach ($f in 'terr', 'dist', 'test', 'vis', 'srch') { $acc[$f] += $pp * $sA[$f][$q] }; $fit += $sA.fit[$q]; foreach ($a in $sA.parts.Keys) { $pa[$a] = [double]$pa[$a] + $sA.wts[$a] * $sA.parts[$a][$q] } }
    $fm = @{}; foreach ($f in 'terr', 'dist', 'test', 'vis', 'srch') { $fm[$f] = $(if ($m -gt 0) { $acc[$f] / $m } else { 0 }) }
    # what lifts it: each factor against the grid's average, the largest first
    $ev = New-Object Collections.ArrayList
    $lift = @{}; foreach ($f in 'terr', 'dist', 'test', 'vis') { $lift[$f] = $fm[$f] / $gridMean[$f] }
    foreach ($f in ($lift.Keys | Sort-Object { -$lift[$_] })) {
        if ($lift[$f] -lt 1.05) { continue }; $x = Fmt $lift[$f] '0.0'
        if ($f -eq 'dist') { $null = $ev.Add("Distance ($x times the grid's average): $(Fmt $sA.km[$k] '0') km from the ships' position of 28 May 1847 as the Victory Point Note prints it (E0114, McClintock 1859, ch. XV; text L7136)") }
        elseif ($f -eq 'terr') { $null = $ev.Add("Terrain ($x times): $(Fmt (100 * $s.vault / [Math]::Max(0.01, $s.land)) '0')% of its land is vault ground, level raised ground 2 m or more above the 1847 shore (terrain layer cut from ArcticDEM, Porter et al. 2023)") }
        elseif ($f -eq 'vis') { $null = $ev.Add("Visibility ($x times): its highest spots are seen from $(Fmt (100 * [Math]::Max(0, ($fm.vis - [double]$cfg.visibility.floor) / (1 - [double]$cfg.visibility.floor))) '0')% of the sea ice within $($cfg.visibility.range_km) km (lines of sight over ArcticDEM, Porter et al. 2023)") }
        else {
            $tell = @($pa.Keys | Where-Object { $fit -gt 0 -and $pa[$_] / $fit -ge 0.15 } | Sort-Object { -$pa[$_] } | ForEach-Object { "$($accName[$_]), $($accClass[$_]), $(Fmt (100 * $pa[$_] / $fit) '0')% of the testimony here [$($accCite[$_])]" })
            if ($tell.Count) { $null = $ev.Add("Testimony ($x times): " + ($tell -join '; ')) }
        }
    }
    # who searched the ground at its centre, strongest search of each expedition
    $by = New-Object Collections.ArrayList; $best = 0
    for ($e = 0; $e -lt $exped.Count; $e++) { $bw = 0; $ids = @(); foreach ($z in $exped[$e].zones.Keys) { $key = "$($exped[$e].name)|$z"; $f = $(if ($fpIndex.ContainsKey($key)) { $fpIndex[$key] } else { $fpIndex[$z] }); if ($fpKm[$f][$k] -le $fpHalf[$f] -and $exped[$e].zones[$z].w -gt $bw) { $bw = $exped[$e].zones[$z].w; $ids = @($exped[$e].zones[$z].ids) } }
        if ($bw) { if ($bw -gt $best) { $best = $bw }; $shown = @($ids | Select-Object -First 3); foreach ($x in $shown) { if (-not $sea.ContainsKey($x)) { throw "search row $x not found" } }; $null = $by.Add([pscustomobject]@{ w = $bw; t = "$($exped[$e].name) ($($classWords[[int]$bw]); $($shown -join ', ')$(if ($ids.Count -gt 3) { ' and ' + ($ids.Count - 3) + ' more' }))" }) } }
    $searched = if ($best -ge 2) { 'yes, on clear ground or by a modern survey' } elseif ($best -eq 1) { 'yes, but only weakly (under snow, in passing or at one spot)' } else { 'no search on record covers it' }
    # the rows that name the place itself (gazetteer positions only)
    $naming = ''; if ($s.place -and $linkBy.ContainsKey($s.place)) { $l = @($linkBy[$s.place] | Sort-Object { $o = $relOrder[[string]$rel[$_]]; if ($null -eq $o) { 9 } else { $o } }, { [int][bool]$isInf[$_] }, { $_ }); $naming = "$($l.Count) row(s): " + ((@($l | Select-Object -First 4) | ForEach-Object { Get-Cite $_ }) -join ' | ') + $(if ($l.Count -gt 4) { " | and $($l.Count - 4) more" }) }
    $rk = @(foreach ($key in $keys) { $ranks[$key][$i] }); $srt = @($rk | Sort-Object); $bestR = $srt[0]; $worstR = $srt[-1]; $med = $srt[[int][Math]::Floor(($srt.Count - 1) / 2)]
    $t5 = @($rk | Where-Object { $_ -le 5 }).Count; $t10 = @($rk | Where-Object { $_ -le 10 }).Count; $t20 = @($rk | Where-Object { $_ -le 20 }).Count
    $stab = if ($worstR -le 5) { "top 5 in all $NR runs" } elseif ($worstR -le 10) { "top 10 in all $NR runs (rank $bestR to $worstR)" } elseif ($worstR -le 20) { "top 20 in all $NR runs (rank $bestR to $worstR)" } else { "rank varies $bestR to $worstR (middle run $med); top 20 in $t20 of $NR runs" }
    $aid = Get-AreaId $k; $an = if ($aid) { [string]($areas | Where-Object { $_.id -eq $aid }).name } else { '' }
    $null = $rows.Add([pscustomobject][ordered]@{
            rank = $ranks['A|base'][$i]; site_id = $s.id; type = $s.type; name = $s.name; name_as_written = $s.written
            latitude = Fmt $s.lat '0.0000'; longitude = Fmt $s.lon '0.0000'; position_basis = $s.basis; position_confidence = $s.conf
            grid_row = [int][Math]::Floor($k / $g.W); grid_col = $k % $g.W; zone = $aid; zone_name = $an; search_zone = $groupNames[$group[$k]]
            score_share_pct = Fmt (100 * $shares['A'][$i]) '0.000'; score_times_grid_average = Fmt ($shares['A'][$i] / $s.land * $landTotal) '0.00'
            rank_run_B = $ranks['B|base'][$i]; score_share_pct_run_B = Fmt (100 * $shares['B'][$i]) '0.000'
            land_km2_within_1km = Fmt $s.land '0.00'; vault_ground_km2 = Fmt $s.vault '0.00'; km_from_ships = Fmt $sA.km[$k] '0.0'
            terrain = Fmt $fm.terr '0.00'; distance = Fmt $fm.dist '0.00'; testimony = Fmt $fm.test '0.00'; visibility = Fmt $fm.vis '0.00'; chance_a_grave_was_missed = Fmt $fm.srch '0.00'
            searched = $searched; searched_by = (@($by | Sort-Object { -$_.w } | ForEach-Object { $_.t }) -join '; ')
            evidence_1 = [string]$ev[0]; evidence_2 = [string]$ev[1]; evidence_3 = [string]$ev[2]; rows_naming_the_place = $naming
            rank_best = $bestR; rank_worst = $worstR; rank_middle = $med; runs_in_top_5 = $t5; runs_in_top_10 = $t10; runs_in_top_20 = $t20; runs_counted = $NR; rank_stability = $stab
            same_ground_as = ''; status = 'scored' })
}
$rows = @($rows | Sort-Object { [int]$_.rank }, site_id)
# two sites less than twice the radius apart share ground: say which better-ranked site each one overlaps
$pos = @{}; foreach ($s in $scored) { $pos[$s.id] = $s }
for ($i = 0; $i -lt $rows.Count; $i++) { $a = $pos[$rows[$i].site_id]; for ($j = 0; $j -lt $i; $j++) { $b = $pos[$rows[$j].site_id]; $dx = ($a.k % $g.W) - ($b.k % $g.W); $dy = [Math]::Floor($a.k / $g.W) - [Math]::Floor($b.k / $g.W); $d = [Math]::Sqrt($dx * $dx + $dy * $dy) * $g.Px / 1000; if ($d -lt 2 * $RadiusKm) { $rows[$i].same_ground_as = "$($rows[$j].site_id) (rank $($rows[$j].rank)), $(Fmt $d '0.0') km away"; break } } }
foreach ($s in ($sites | Where-Object { -not $_.scored } | Sort-Object id)) {
    $o = [ordered]@{}; foreach ($p in $rows[0].PSObject.Properties.Name) { $o[$p] = '' }
    $o.site_id = $s.id; $o.type = $s.type; $o.name = $s.name; $o.name_as_written = $s.written; $o.latitude = Fmt $s.lat '0.0000'; $o.longitude = Fmt $s.lon '0.0000'; $o.position_basis = $s.basis; $o.position_confidence = $s.conf; $o.status = $s.why
    if ($s.place -and $linkBy.ContainsKey($s.place)) { $o.rows_naming_the_place = "$($linkBy[$s.place].Count) row(s)" }
    $rows += [pscustomobject]$o
}
$null = New-Item -ItemType Directory -Force "$root\results"
$rows | Export-Csv "$root\results\ranked_sites.csv" -NoTypeInformation -Encoding UTF8
$wide = for ($i = 0; $i -lt $scored.Count; $i++) { $o = [ordered]@{ site_id = $scored[$i].id }; foreach ($key in $keys) { $o[$key.Replace('|', '_')] = $ranks[$key][$i] }; [pscustomobject]$o }
$wide | Sort-Object { [int]$_.A_base } | Export-Csv "$root\results\site_ranks_by_variation.csv" -NoTypeInformation -Encoding UTF8

# --- checks
$problems = @()
$tot = 0.0; foreach ($x in $sA.p) { $tot += $x }; if ([Math]::Abs($tot - 1) -gt 1e-4) { $problems += "run A does not sum to 1 ($tot)" }
# a site's share worked out again from the published cell table, by row and column
$cellTab = @{}; foreach ($r in Import-Csv "$root\gis\scoring\run_A_north_cells.csv") { $cellTab["$($r.row),$($r.col)"] = $r }
foreach ($r in @($rows | Where-Object status -eq 'scored' | Select-Object -First 5)) {
    $s = $pos[$r.site_id]; $ci = $s.k % $g.W; $cj = [Math]::Floor($s.k / $g.W); $t = 0.0; $rc = [int][Math]::Ceiling($RadiusKm * 1000 / $g.Px)
    for ($b = $cj - $rc; $b -le $cj + $rc; $b++) { for ($a = $ci - $rc; $a -le $ci + $rc; $a++) { if ((($a - $ci) * ($a - $ci) + ($b - $cj) * ($b - $cj)) * $g.Px * $g.Px -le $RadiusKm * $RadiusKm * 1e6 -and $cellTab.ContainsKey("$b,$a")) { $t += [double]::Parse($cellTab["$b,$a"].score, $inv) } } }
    if ([Math]::Abs(100 * $t - [double]::Parse($r.score_share_pct, $inv)) -gt 0.002) { $problems += "$($r.site_id): share $($r.score_share_pct)% but the cell table gives $(Fmt (100 * $t) '0.000')%" }
    $c0 = $cellTab["$cj,$ci"]; if ($c0 -and $r.site_id -like 'T-*' -and ($c0.lat_estimate -ne $r.latitude -or $c0.lon_estimate -ne $r.longitude)) { $problems += "$($r.site_id): position differs from the cell table" }
}
if (@($rows | Where-Object { $_.status -eq 'scored' -and -not $_.evidence_1 }).Count) { "note: $(@($rows | Where-Object { $_.status -eq 'scored' -and -not $_.evidence_1 }).Count) scored site(s) have no factor above the grid's average; their evidence columns are empty" }
if ($problems.Count) { 'PROBLEMS:'; $problems | ForEach-Object { "  $_" }; exit 1 }

# --- the README table: the 20 best positions. Entries that fall in the same 500 m cell are one line, named after the
# best-fixed of them; a line marked * shares ground with a line above it (the two are less than 2 km apart).
$confOrder = @{ 'high' = 0; 'medium' = 1; 'estimate' = 2; 'low' = 3 }; $md = New-Object Collections.ArrayList; $seenCell = @{}; $lines = 0; $shown = New-Object Collections.ArrayList
$null = $md.Add('| Rank | Site | Lat | Long | Zone | Share of score | Lifted by | Searched | Rank across the stress test |'); $null = $md.Add('|---|---|---|---|---|---|---|---|---|')
foreach ($r in @($rows | Where-Object status -eq 'scored')) {
    $cell = "$($r.grid_row),$($r.grid_col)"; if ($seenCell.ContainsKey($cell)) { continue }; $seenCell[$cell] = 1; if ($lines -ge 20) { break }; $lines++
    $grp = @($rows | Where-Object { $_.status -eq 'scored' -and "$($_.grid_row),$($_.grid_col)" -eq $cell } | Sort-Object { $confOrder[[string]$_.position_confidence] }, site_id); $first = $grp[0]
    $null = $shown.Add($first); $nm = $first.name; $also = @($grp | Select-Object -Skip 1 | ForEach-Object { $_.name -replace ' \(not found\)', '' -replace ' \(position \d+ of \d+\)', '' } | Where-Object { $_ -ne $nm -and $_ -notlike 'Ground at*' } | Select-Object -Unique)
    if ($also.Count) { $nm += '. Also put here: ' + ($also -join '; ') }; if ($first.same_ground_as -and $first.same_ground_as -notlike '*, 0.0 km away') { $nm += ' *' }
    $srch = if ($first.searched -like 'yes, on clear*') { 'yes, clear ground' } elseif ($first.searched -like 'yes*') { 'weakly' } else { 'no' }
    $by = @(($first.evidence_1, $first.evidence_2, $first.evidence_3) | Where-Object { $_ } | ForEach-Object { ($_ -split ' ')[0].ToLower() }) -join ', '
    $null = $md.Add("| $($first.rank) | $nm | $($first.latitude) | $($first.longitude) | $($first.zone) | $(Fmt ([double]::Parse($first.score_share_pct, $inv)) '0.0')% | $by | $srch | $($first.rank_stability) |")
}
# the figures said about the table, worked out here so that they cannot go stale
$i1 = 0; for ($i = 0; $i -lt $scored.Count; $i++) { if ($scored[$i].id -eq $shown[0].site_id) { $i1 = $i } }; $firstIn = @($keys | Where-Object { $ranks[$_][$i1] -eq 1 }).Count
$always = @($shown | Where-Object { [int]$_.rank_worst -le 20 }).Count; $mostly = @($shown | Where-Object { [int]$_.runs_in_top_20 -ge 0.9 * $NR }).Count; $nScored = @($rows | Where-Object status -eq 'scored').Count
$zonesOfTop = @($shown | ForEach-Object { $_.zone } | Sort-Object -Unique) -join ', '
$null = $md.Add(''); $null = $md.Add("The full list has $($rows.Count) positions. $nScored lie on scored ground and are ranked; the other $($rows.Count - $nScored) cannot be scored (outside the grid, at sea, or standing for a whole region) and are listed without a rank, with the reason. The twenty above lie in $zonesOfTop. The best of them holds $($shown[0].score_share_pct)% of the score and is ranked first in $firstIn of the $NR runs counted ($($vars.Count) settings of the stress test for each of the two runs). $(if ($always) { "$always of the twenty stay" } else { 'None of the twenty stays' }) in the top 20 in every run; $mostly stay there in at least nine runs in ten. Ranks are those of the full list: a number is skipped where several entries share one position. The ranking is among the listed positions only. $(if ($bestListed -eq $NR) { "In every one of the $NR runs the best-scoring kilometre of the whole grid is one of them or overlaps one." } else { "In $bestListed of the $NR runs the best-scoring kilometre of the whole grid is one of them or overlaps one; in the other $($NR - $bestListed) it is ground that is not on the list." })")
$readme = "$root\README.md"; $rt = [IO.File]::ReadAllText($readme); $a = $rt.IndexOf('<!-- top20:start -->'); $b = $rt.IndexOf('<!-- top20:end -->')
if ($a -ge 0 -and $b -gt $a) { $nl = if ($rt.Contains("`r`n")) { "`r`n" } else { "`n" }; $rt = $rt.Substring(0, $a) + '<!-- top20:start -->' + $nl + ($md -join $nl) + $nl + $rt.Substring($b); [IO.File]::WriteAllText($readme, $rt, (New-Object Text.UTF8Encoding $false)); 'README.md: the top 20 table rewritten' } else { 'README.md: no top20 markers, table not written' }
if ($notListed.Count) { "runs whose best kilometre is not on the list: " + ($notListed -join '; ') }
"results\ranked_sites.csv: $($rows.Count) rows, $(@($rows | Where-Object status -eq 'scored').Count) ranked; $NR runs counted; $([int]$sw.Elapsed.TotalSeconds) s"
