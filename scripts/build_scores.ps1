# Scores north-west King William Island, cell by cell, for a LAND burial of Sir John Franklin, and ranks zones.
#   in : data\scoring_weights.json (every weight, with its basis), gis\terrain\*.tif (build_terrain.ps1), gis\zones.csv, gis\anchor_points.csv,
#        data\gazetteer.csv, data\searched_areas_review.csv, gis\coastline\region_land.geojson
#   out: gis\scoring\ (cells, zones, side runs, rasters, pictures) and gis\burial_scores_map.html
# The result is a relative score under the stated weights. It is not a probability, and it is zones, never one pin.
param([string]$Config = '')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path); if (-not $Config) { $Config = "$root\data\scoring_weights.json" }
$out = "$root\gis\scoring"; $null = New-Item -ItemType Directory -Force $out
$inv = [Globalization.CultureInfo]::InvariantCulture; function N($s) { [double]::Parse([string]$s, $inv) }; function F($v, $f = '0.0') { ([double]$v).ToString($f, $inv) }; function Esc($s) { ([string]$s).Replace('&', '&amp;').Replace('<', '&lt;').Replace('"', '&quot;') }
Add-Type -Path "$root\scripts\GeoTiff.cs", "$root\scripts\Score.cs" -ReferencedAssemblies System.Drawing; Add-Type -AssemblyName System.Drawing
$sw = [Diagnostics.Stopwatch]::StartNew(); $cfgText = [IO.File]::ReadAllText($Config); $cfg = $cfgText | ConvertFrom-Json

# --- places: a gazetteer id (first candidate) or a name in anchor_points.csv. No coordinates are typed in here.
$gaz = @{}; foreach ($r in Import-Csv "$root\data\gazetteer.csv" -Encoding UTF8) { if ($r.candidate -eq '1' -and $r.latitude) { $gaz[$r.place_id] = $r } }
$anc = @{}; foreach ($r in Import-Csv "$root\gis\anchor_points.csv" -Encoding UTF8) { $anc[$r.name] = $r }
function Get-LL($nm) { if ($gaz.ContainsKey($nm)) { return @((N $gaz[$nm].latitude), (N $gaz[$nm].longitude)) }; if ($anc.ContainsKey($nm)) { return @((N $anc[$nm].lat), (N $anc[$nm].lon)) }; throw "place not found: $nm" }
function Get-Line($names) { $c = @($names).Count; $xs = New-Object double[] $c; $ys = New-Object double[] $c; $i = 0; foreach ($nm in @($names)) { $ll = Get-LL $nm; $q = [Tif]::ToXY($ll[0], $ll[1]); $xs[$i] = $q[0]; $ys[$i] = $q[1]; $i++ }; @{ x = $xs; y = $ys } }

# --- the grid and the layers that do not change between runs
$t = "$root\gis\terrain"
$g = New-Object ScoreGrid -ArgumentList (New-Object Tif "$t\kwi_nw_classes_10m.tif"), (New-Object Tif "$t\kwi_nw_vault_ground_10m.tif"), (New-Object Tif "$t\kwi_nw_height_above_1847_shore_10m.tif"), ([int]($cfg.grid.cell_m / 10))
$n = $g.W * $g.H; $cellKm2 = [Math]::Pow($g.Px / 1000, 2); [GC]::Collect(); "grid $($g.W) x $($g.H) cells of $($g.Px) m, $([int]$sw.Elapsed.TotalSeconds) s"
$vis = $g.Visibility([double]$cfg.visibility.eye_height_m, [double]$cfg.visibility.target_height_m, [double]$cfg.visibility.range_km, [double]$cfg.visibility.refraction); "lines of sight done, $([int]$sw.Elapsed.TotalSeconds) s"

# search footprints: the zone bands of gis\zones.csv, the interior polygon, and the narrower limits set in the config
$zn = @(Import-Csv "$root\gis\zones.csv" -Encoding UTF8 | Where-Object { $_.zone -in 'Z01', 'Z02', 'Z03', 'Z04', 'Z05', 'Z06', 'Z13', 'Z14' })
$fp = New-Object Collections.ArrayList
foreach ($z in $zn) {
    $l = Get-Line $z.anchors.Split(';')
    if ($z.shape -eq 'polygon') { $in = $g.Inside($l.x, $l.y); $km = New-Object float[] $n; for ($k = 0; $k -lt $n; $k++) { if (-not $in[$k]) { $km[$k] = 1e9 } }; $null = $fp.Add(@{ key = $z.zone; km = $km; half = 1.0; whole = $true }) }
    else { $null = $fp.Add(@{ key = $z.zone; km = $g.LineKm($l.x, $l.y); half = (N $z.half_width_km); whole = $false }) }
}
foreach ($lim in $cfg.searches.limits) { $l = Get-Line $lim.anchors; $zz = $zn | Where-Object zone -eq $lim.zone; $null = $fp.Add(@{ key = "$($lim.expedition)|$($lim.zone)"; km = $g.LineKm($l.x, $l.y); half = (N $zz.half_width_km); whole = $false }) }
$fpIndex = @{}; for ($i = 0; $i -lt $fp.Count; $i++) { $fpIndex[$fp[$i].key] = $i }
$rev = Import-Csv "$root\data\searched_areas_review.csv" -Encoding UTF8 | Where-Object { [int]$_.weight_against_grave -ge 1 }
$exped = @(foreach ($grp in ($rev | Group-Object expedition)) {
        $bz = @{}; foreach ($r in $grp.Group) { $wgt = [int]$r.weight_against_grave; foreach ($z in ($r.zones -split '[;, ]+')) { if (-not $fpIndex.ContainsKey($z)) { continue }; if (-not $bz.ContainsKey($z) -or $bz[$z].w -lt $wgt) { $bz[$z] = @{ w = $wgt; ids = @() } }; if ($bz[$z].w -eq $wgt) { $bz[$z].ids += $r.id } } }
        if ($bz.Count) { [pscustomobject]@{ name = $grp.Name; zones = $bz } } })
$eFp = New-Object 'int[][]' $exped.Count; $eCls = New-Object 'string[][]' $exped.Count   # the class of each search; its detection chance is read from the weights in Get-Score, so that a side run can change it
for ($e = 0; $e -lt $exped.Count; $e++) { $fi = @(); $pp = @(); foreach ($z in $exped[$e].zones.Keys) { $key = "$($exped[$e].name)|$z"; $fi += $(if ($fpIndex.ContainsKey($key)) { $fpIndex[$key] } else { $fpIndex[$z] }); $pp += [string]$exped[$e].zones[$z].w }; $eFp[$e] = [int[]]$fi; $eCls[$e] = [string[]]$pp }
$fpKm = New-Object 'float[][]' $fp.Count; $fpHalf = New-Object double[] $fp.Count; $fpWhole = New-Object bool[] $fp.Count; for ($i = 0; $i -lt $fp.Count; $i++) { $fpKm[$i] = $fp[$i].km; $fpHalf[$i] = $fp[$i].half; $fpWhole[$i] = $fp[$i].whole }
# (the searches factor itself is worked out in Get-Score, so that a side run can change its settings)
# which search zone each cell belongs to, for the shares by zone
$bands = 'Z01', 'Z02', 'Z03', 'Z04', 'Z05', 'Z06', 'Z13'; $NG = $bands.Count + 2; $bKm = New-Object 'float[][]' $bands.Count; $bHalf = New-Object double[] $bands.Count; for ($i = 0; $i -lt $bands.Count; $i++) { $bKm[$i] = $fp[$fpIndex[$bands[$i]]].km; $bHalf[$i] = $fp[$fpIndex[$bands[$i]]].half }
$group = [ScoreGrid]::Nearest($bKm, $bHalf); $km14 = $fp[$fpIndex['Z14']].km; for ($k = 0; $k -lt $n; $k++) { if ($bKm[0][$k] -le $bHalf[0]) { $group[$k] = 0 } elseif ($group[$k] -lt 0) { $group[$k] = $(if ($km14[$k] -eq 0) { $NG - 2 } else { $NG - 1 }) } }   # Z01 is a circle round Cape Felix and comes first
$groupNames = @($bands | ForEach-Object { $zid = $_; "$zid " + ($zn | Where-Object zone -eq $zid).name }) + 'Z14 Northern interior (the part inside the grid)', 'Inland, in no search zone'
# report areas: the ground the write-up ranks (weights file, report_areas). Each is a search zone, or the part of one nearest a stretch of its coast.
# An entry is what gets one line in the ranking: a group of areas added together (the northern block), or one area.
$areas = @($cfg.report_areas.areas); $NA = $areas.Count; $area = New-Object int[] $n; $codeOf = @{}; for ($i = 0; $i -lt $NG; $i++) { $codeOf[$groupNames[$i].Substring(0, 3)] = $i }
$byGroup = @{}; $areaKm = @{}; for ($ai = 0; $ai -lt $NA; $ai++) { foreach ($zc in ([string]$areas[$ai].zone).Split(';')) { if (-not $codeOf.ContainsKey($zc)) { throw "report_areas: no such zone $zc" }; $gi = $codeOf[$zc]; if (-not $byGroup.ContainsKey($gi)) { $byGroup[$gi] = @() }; $byGroup[$gi] += $ai }; if ($areas[$ai].anchors) { $l = Get-Line $areas[$ai].anchors; $areaKm[$ai] = $g.LineKm($l.x, $l.y) } }
for ($k = 0; $k -lt $n; $k++) { $cand = $byGroup[$group[$k]]; if ($null -eq $cand) { $area[$k] = -1; continue }; if ($cand.Count -eq 1) { $area[$k] = $cand[0]; continue }; $bestA = -1; $bestD = 1e9; foreach ($ai in $cand) { if (-not $areaKm.ContainsKey($ai)) { throw "report_areas: $($areas[$ai].id) shares a zone and needs anchors" }; $dd = $areaKm[$ai][$k]; if ($dd -lt $bestD) { $bestD = $dd; $bestA = $ai } }; $area[$k] = $bestA }
$entries = New-Object Collections.ArrayList; $entryOf = New-Object int[] $NA; $seenGroup = @{}
for ($ai = 0; $ai -lt $NA; $ai++) { $gid = [string]$areas[$ai].group; if ($gid -and $seenGroup.ContainsKey($gid)) { $entries[$seenGroup[$gid]].members += $ai; $entryOf[$ai] = $seenGroup[$gid]; continue }; if ($gid) { $seenGroup[$gid] = $entries.Count }; $entryOf[$ai] = $entries.Count; $null = $entries.Add(@{ id = $(if ($gid) { $gid } else { [string]$areas[$ai].id }); name = $(if ($gid) { [string]$cfg.report_areas.groups.$gid } else { [string]$areas[$ai].name }); ranked = [bool]$areas[$ai].ranked; members = @($ai) }) }
function Get-EntryShares($p) { $ash = [ScoreGrid]::SumBy($p, $area, $NA); foreach ($en in $entries) { $t = 0.0; foreach ($ai in $en.members) { $t += $ash[$ai] }; $t } }
"searches: $($exped.Count) expeditions; report areas: $NA in $($entries.Count) entries, $([int]$sw.Elapsed.TotalSeconds) s"

# --- one run
function Get-Score($c, $runId) {
    $lon = [double]$c.ships.lon + [double]$c.ships.shift_east_minutes / 60.0; $km = $g.KmFrom([double]$c.ships.lat, $lon); $near = $g.MinOnLand($km)
    $dist = [ScoreGrid]::Falloff($km, $near, [double]$c.distance.efold_km, [double]$c.distance.floor)
    $terr = $g.Terrain([double]$c.terrain.vault_ground, [double]$c.terrain.other_land, [double]$c.terrain.low_land, [double]$c.terrain.steep_land)
    $eP = New-Object 'double[][]' $exped.Count; for ($e = 0; $e -lt $exped.Count; $e++) { $eP[$e] = [double[]]@($eCls[$e] | ForEach-Object { [double]$c.searches.detect.$_ }) }
    $unfound = $g.Unfound($fpKm, $fpHalf, $fpWhole, $eFp, $eP, [double]$c.searches.inland_efold_km, [double]$c.searches.hidden_share); $fit = New-Object float[] $n; $parts = @{}; $wts = @{}
    foreach ($a in $c.testimony.accounts) {
        if ($a.outside_grid) { continue }   # on record in the weights file, but its ground is not in this grid
        $places = if ($a.places_by_run) { $a.places_by_run.$runId } else { $a.places }; $acc = New-Object float[] $n
        foreach ($p in $places) { $l = Get-Line $p.anchors; [ScoreGrid]::Add($acc, $g.PlaceKernel($g.LineKm($l.x, $l.y), [double]$p.sigma_km, [double]$p.shore_km), [double]$p.share) }
        $wt = [double]$c.testimony.class_weights.($a.class) * [double]$a.relevance; $parts[$a.id] = $acc; $wts[$a.id] = $wt; if ($wt -gt 0) { [ScoreGrid]::Add($fit, $acc, $wt) }
    }
    $test = [ScoreGrid]::Lift($fit, [double]$c.testimony.floor, $g.MaxOnLand($fit)); $visf = [ScoreGrid]::Lift($vis, [double]$c.visibility.floor, 1.0)
    $ff = New-Object 'float[][]' 5; $ff[0] = $terr; $ff[1] = $dist; $ff[2] = $test; $ff[3] = $visf; $ff[4] = $unfound; $w = $c.combine.weights
    $p = $g.Combine($ff, [double[]]@([double]$w.terrain, [double]$w.distance, [double]$w.testimony, [double]$w.visibility, [double]$w.searches))
    @{ p = $p; terr = $terr; dist = $dist; test = $test; vis = $visf; srch = $unfound; km = $km; near = $near; fit = $fit; parts = $parts; wts = $wts; shipLon = $lon }
}
$named = @($gaz.Values | Where-Object { $_.confidence -in 'high', 'medium' -and (N $_.latitude) -gt 69.0 -and (N $_.latitude) -lt 70.0 -and (N $_.longitude) -lt -97.4 -and (N $_.longitude) -gt -99.8 -and $_.place_id -notin 'KWI', 'VSTRAIT', 'EREBUSB', 'BESET' })
function Get-Name($lat, $lon) {
    $best = $null; $bd = 1e9; foreach ($r in $named) { $dn = ($lat - (N $r.latitude)) * 111.2; $de = ($lon - (N $r.longitude)) * 111.2 * [Math]::Cos($lat * [Math]::PI / 180); $d = [Math]::Sqrt($dn * $dn + $de * $de); if ($d -lt $bd) { $bd = $d; $best = $r; $bn = $dn; $be = $de } }
    $nm = $best.modern_name -replace ',.*| \(.*', ''; if ($bd -lt 1.0) { return "at $nm" }
    $dir = 'north', 'north-east', 'east', 'south-east', 'south', 'south-west', 'west', 'north-west'; $b = ([Math]::Atan2($be, $bn) * 180 / [Math]::PI + 360) % 360
    "$(F $bd '0') km $($dir[[int][Math]::Floor((($b + 22.5) % 360) / 45)]) of $nm"
}
function Get-Zones($s, $c, $count) {
    $r = [double]$c.zones.radius_km; $td = $g.TopDiscs($s.p, $r, $count); $rank = 0
    for ($i = 0; $i -lt $td.Length; $i += 2) {
        $k = [int]$td[$i]; $cells = $g.Disc($k, $r); $rank++; $land = 0.0; $vault = 0.0; $m = 0.0; $acc = @{ terr = 0.0; dist = 0.0; test = 0.0; vis = 0.0; srch = 0.0; shore = 0.0; fit = 0.0 }; $pa = @{}
        foreach ($q in $cells) { $pp = $s.p[$q]; $land += $g.Land[$q] * $cellKm2; $vault += $g.Vault[$q] * $cellKm2; if ($pp -le 0) { continue }; $m += $pp; foreach ($f in 'terr', 'dist', 'test', 'vis', 'srch') { $acc[$f] += $pp * $s[$f][$q] }; $acc.shore += $pp * $g.ShoreKm[$q]; $acc.fit += $s.fit[$q]; foreach ($a in $s.parts.Keys) { $pa[$a] = [double]$pa[$a] + $s.wts[$a] * $s.parts[$a][$q] } }
        $tell = @($pa.Keys | Where-Object { $acc.fit -gt 0 -and $pa[$_] / $acc.fit -ge 0.05 } | Sort-Object { -$pa[$_] } | ForEach-Object { "$_ $(F (100 * $pa[$_] / $acc.fit) '0')%" }) -join ', '; if ($acc.fit * $cellKm2 -lt 0.02) { $tell = 'none reaches it (floor only)' }
        $srch = @(for ($e = 0; $e -lt $exped.Count; $e++) { $bw = 0; foreach ($z in $exped[$e].zones.Keys) { $key = "$($exped[$e].name)|$z"; $f = $(if ($fpIndex.ContainsKey($key)) { $fpIndex[$key] } else { $fpIndex[$z] }); if ($fpKm[$f][$k] -le $fpHalf[$f] -and $exped[$e].zones[$z].w -gt $bw) { $bw = $exped[$e].zones[$z].w } }; if ($bw) { "$($exped[$e].name) (class $bw)" } }) -join '; '
        [pscustomobject]@{ rank = $rank; share_pct = F (100 * $m) '0.0'; name = Get-Name $g.Lat[$k] $g.Lon[$k]; centre_lat_estimate = F $g.Lat[$k] '0.000'; centre_lon_estimate = F $g.Lon[$k] '0.000'; radius_km = $r; search_zone = $groupNames[$group[$k]].Substring(0, 3); km_from_ships = F $s.km[$k] '0'
            land_km2 = F $land; vault_ground_km2 = F $vault; terrain = F ($acc.terr / $m) '0.00'; distance = F ($acc.dist / $m) '0.00'; testimony = F ($acc.test / $m) '0.00'; visibility = F ($acc.vis / $m) '0.00'; searches = F ($acc.srch / $m) '0.00'; km_from_shore = F ($acc.shore / $m)
            testimony_from = $tell; testimony_fit_raw = F ($acc.fit * $cellKm2) '0.000'; searched_by = $srch; cell = $k }
    }
}
# What each report area holds. One row per entry (a group of areas is added up), then one row for each part of a group.
# Ranked entries are numbered by share of the score; the parts of a group and the areas listed apart are not numbered.
$landA = [ScoreGrid]::SumBy($g.Land, $area, $NA); $vaultA = [ScoreGrid]::SumBy($g.Vault, $area, $NA); $landAll = 0.0; for ($ai = 0; $ai -lt $NA; $ai++) { $landA[$ai] *= $cellKm2; $vaultA[$ai] *= $cellKm2; $landAll += $landA[$ai] }
$coverA = @(for ($e = 0; $e -lt $exped.Count; $e++) { $per = New-Object Collections.ArrayList; $zi = 0; foreach ($z in $exped[$e].zones.Keys) { $null = $per.Add(@{ w = [int]$exped[$e].zones[$z].w; km2 = $g.LandInside($fpKm, $fpHalf, [int[]]@($eFp[$e][$zi]), $area, $NA) }); $zi++ }; @{ any = $g.LandInside($fpKm, $fpHalf, $eFp[$e], $area, $NA); per = $per } })
function Get-Areas($s) {
    $m = [ScoreGrid]::SumBy($s.p, $area, $NA); $sums = @{}; foreach ($f in 'terr', 'dist', 'test', 'vis', 'srch', 'km') { $sums[$f] = [ScoreGrid]::SumProd($s.p, $s[$f], $area, $NA) }; $sums.shore = [ScoreGrid]::SumProd($s.p, $g.ShoreKm, $area, $NA)
    $fitA = [ScoreGrid]::SumProd($s.fit, $g.Land, $area, $NA); $fitAll = 0.0; foreach ($x in $fitA) { $fitAll += $x }; $pa = @{}; foreach ($a in $s.parts.Keys) { if ($s.wts[$a] -gt 0) { $pa[$a] = [ScoreGrid]::SumProd($s.parts[$a], $g.Land, $area, $NA) } }
    $make = {
        param($id, $name, $partOf, $listed, [int[]]$mem)
        $mm = 0.0; $land = 0.0; $vault = 0.0; $fit = 0.0; $t = @{ terr = 0.0; dist = 0.0; test = 0.0; vis = 0.0; srch = 0.0; km = 0.0; shore = 0.0 }; $by = @{}
        foreach ($ai in $mem) { $mm += $m[$ai]; $land += $landA[$ai]; $vault += $vaultA[$ai]; $fit += $fitA[$ai]; foreach ($f in @($t.Keys)) { $t[$f] += $sums[$f][$ai] }; foreach ($a in $pa.Keys) { $by[$a] = [double]$by[$a] + $s.wts[$a] * $pa[$a][$ai] } }
        $tell = @($by.Keys | Where-Object { $fit -gt 0 -and $by[$_] / $fit -ge 0.05 } | Sort-Object { -$by[$_] } | ForEach-Object { "$_ $(F (100 * $by[$_] / $fit) '0')%" }) -join ', '; if ($fitAll -le 0 -or $fit / $fitAll -lt 0.005) { $tell = 'none reaches it (floor only)' }
        $srch = @(for ($e = 0; $e -lt $exped.Count; $e++) { $any = 0.0; foreach ($ai in $mem) { $any += $coverA[$e].any[$ai] }; if ($land -le 0 -or $any / $land -lt 0.05) { continue }; $bw = 0; foreach ($pz in $coverA[$e].per) { $in = 0.0; foreach ($ai in $mem) { $in += $pz.km2[$ai] }; if ($in / $land -ge 0.05 -and $pz.w -gt $bw) { $bw = $pz.w } }; [pscustomobject]@{ w = $bw; t = "$($exped[$e].name) (class $bw, $(F (100 * $any / $land) '0')% of the land)" } }) | Sort-Object @{ e = 'w'; Descending = $true }, t | ForEach-Object { $_.t }
        [pscustomobject]@{ rank = ''; id = $id; name = $name; part_of = $partOf; listed = $listed; share_pct = F (100 * $mm) '0.0'; land_km2 = F $land '0'; vault_ground_km2 = F $vault '0'; times_grid_average = F ($mm / $land * $landAll) '0.00'; share_of_testimony_pct = $(if ($fitAll -gt 0) { F (100 * $fit / $fitAll) '0' } else { '' })
            km_from_ships = F ($t.km / $mm) '0'; terrain = F ($t.terr / $mm) '0.00'; distance = F ($t.dist / $mm) '0.00'; testimony = F ($t.test / $mm) '0.00'; visibility = F ($t.vis / $mm) '0.00'; searches = F ($t.srch / $mm) '0.00'; km_from_shore = F ($t.shore / $mm); testimony_from = $tell; searched_by = ($srch -join '; '); share = $mm }
    }
    $top = @(foreach ($en in $entries) { & $make $en.id $en.name '' $(if ($en.ranked) { 'ranked' } else { 'apart' }) ([int[]]$en.members) }); $rk = 0
    foreach ($r in ($top | Where-Object listed -eq 'ranked' | Sort-Object share -Descending)) { $rk++; $r.rank = $rk; $r; $en = $entries | Where-Object { $_.id -eq $r.id }; if ($en.members.Count -gt 1) { foreach ($ai in $en.members) { & $make ([string]$areas[$ai].id) ([string]$areas[$ai].name) $en.id 'part' ([int[]]@($ai)) } } }
    $top | Where-Object listed -eq 'apart' | Sort-Object share -Descending
}
# How much the testimony floor lets the accounts count. The factor floor + (1 - floor) * fit / best fit is the same thing as a mixture
# of two cases: 'the accounts point at the right ground' (the fit) and 'they tell nothing' (any land as likely as any other).
# odds for the first case = (1 - floor) / floor * (mean fit over the land / best fit).
function Get-TestimonyWeight($s, $c) {
    $m = 0.0; foreach ($x in ([ScoreGrid]::SumProd($s.fit, $g.Land, $area, $NA))) { $m += $x }; $m *= $cellKm2; $fmax = [double]$g.MaxOnLand($s.fit); $fl = [double]$c.testimony.floor
    if ($fmax -le 0 -or $fl -le 0) { return [pscustomobject]@{ floor = $fl; weight_of_accounts_in_grid = F $m '0.00'; mean_fit_over_best_fit = ''; share_on_the_accounts_pct = '' } }
    $r = (1 - $fl) / $fl * ($m / $landAll) / $fmax
    [pscustomobject]@{ floor = $fl; weight_of_accounts_in_grid = F $m '0.00'; mean_fit_over_best_fit = F (($m / $landAll) / $fmax) '0.0000'; share_on_the_accounts_pct = F (100 * $r / (1 + $r)) }
}

# --- pictures
function Get-Pal($stops) { $o = New-Object uint32[] 256; for ($i = 0; $i -lt 256; $i++) { $v = $i / 255.0; for ($j = 0; $j -lt $stops.Count - 2; $j++) { if ($v -le $stops[$j + 1][0]) { break } }; $a = $stops[$j]; $b = $stops[$j + 1]; $u = ($v - $a[0]) / ($b[0] - $a[0]); $c = 0; foreach ($sh in 16, 8, 0) { $c = $c -bor ([uint32][Math]::Round((($a[1] -shr $sh) -band 255) * (1 - $u) + (($b[1] -shr $sh) -band 255) * $u) -shl $sh) }; $o[$i] = $c }; , $o }
$pal = Get-Pal @(@(0.0, 0xF8EDE0), @(0.35, 0xF0B37E), @(0.68, 0xD9621E), @(1.0, 0x5E1803))
$B = 69.05, 70.13, -99.75, -97.45; $PW = 1300
function PX($lon) { ($lon - $B[2]) / ($B[3] - $B[2]) * $script:pw0 }; function PY($lat) { ($B[1] - $lat) / ($B[1] - $B[0]) * $script:ph0 }
function Add-Text($gr, $txt, $x, $y, $size, $anchor = 'start', $bold = $true) {
    $font = New-Object Drawing.Font 'Segoe UI', $size, $(if ($bold) { [Drawing.FontStyle]::Bold } else { [Drawing.FontStyle]::Regular }), ([Drawing.GraphicsUnit]::Pixel); $sz = $gr.MeasureString($txt, $font); if ($anchor -eq 'end') { $x -= $sz.Width } elseif ($anchor -eq 'middle') { $x -= $sz.Width / 2 }
    $path = New-Object Drawing.Drawing2D.GraphicsPath; $path.AddString($txt, $font.FontFamily, [int]$font.Style, $size, (New-Object Drawing.PointF $x, $y), [Drawing.StringFormat]::GenericDefault)
    $pen = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(235, 255, 255, 255)), ($size / 4.0); $pen.LineJoin = 'Round'; $gr.DrawPath($pen, $path); $gr.FillPath([Drawing.Brushes]::Black, $path); $pen.Dispose(); $path.Dispose(); $font.Dispose()
}
$coast = (Get-Content "$root\gis\coastline\region_land.geojson" -Raw -Encoding UTF8 | ConvertFrom-Json).features
# Outlines of the report areas: the edges of the 500 m cells where land of one area meets land of another (the shore closes the rest).
# kind 0 = the edge of a group (the northern block), 1 = between two parts of a group, 2 = between two other areas
$landC = $g.Land; $latC = $g.Lat; $lonC = $g.Lon; $gw = $g.W; $gh = $g.H; $edges = New-Object Collections.ArrayList
function Get-EdgeKind($a0, $a1) { $e0 = $entryOf[$a0]; $e1 = $entryOf[$a1]; if ($e0 -eq $e1) { return 1 }; if ($entries[$e0].members.Count -gt 1 -or $entries[$e1].members.Count -gt 1) { return 0 }; 2 }
for ($j = 0; $j -lt $gh; $j++) {
    for ($i = 0; $i -lt $gw; $i++) {
        $k = $j * $gw + $i; if ($landC[$k] -le 0) { continue }; $a0 = $area[$k]
        if ($i + 1 -lt $gw -and $landC[$k + 1] -gt 0 -and $area[$k + 1] -ne $a0) { $null = $edges.Add([int[]]@(($i + 1), $j, ($i + 1), ($j + 1), (Get-EdgeKind $a0 $area[$k + 1]))) }
        if ($j + 1 -lt $gh -and $landC[$k + $gw] -gt 0 -and $area[$k + $gw] -ne $a0) { $null = $edges.Add([int[]]@($i, ($j + 1), ($i + 1), ($j + 1), (Get-EdgeKind $a0 $area[$k + $gw]))) }
    }
}
# the northernmost land of each group, for the group's label (the label of an area goes at the middle of its score, worked out for each run)
$latF = [float[]]$latC; $lonF = [float[]]$lonC; $topLat = @{}; $topLon = @{}
for ($k = 0; $k -lt $n; $k++) { $ai = $area[$k]; if ($ai -lt 0 -or $landC[$k] -le 0) { continue }; $ei = $entryOf[$ai]; if ($entries[$ei].members.Count -gt 1 -and (-not $topLat.ContainsKey($ei) -or $latC[$k] -gt $topLat[$ei])) { $topLat[$ei] = $latC[$k]; $topLon[$ei] = $lonC[$k] } }
function Save-Map($file, $values, $title, $zones, $shipLon, $legend, $width = $PW) {
    # $zones: the rows of Get-Areas for this run (outlines, labels, places and scale are drawn), or nothing for a plain factor map
    $sz = $g.Paint($file, $values, $pal, $B[0], $B[1], $B[2], $B[3], $width, 0.88); $script:pw0 = $sz[0]; $script:ph0 = $sz[1]; $u = $width / 1300.0
    $im = [Drawing.Image]::FromFile($file); $bm = New-Object Drawing.Bitmap $im; $im.Dispose(); $gr = [Drawing.Graphics]::FromImage($bm); $gr.SmoothingMode = 'AntiAlias'
    $cp = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(150, 70, 80, 90)), (1.2 * $u)
    foreach ($ft in $coast) { $rings = New-Object Collections.ArrayList; if ($ft.geometry.type -eq 'Polygon') { foreach ($ring in $ft.geometry.coordinates) { $null = $rings.Add($ring) } } else { foreach ($poly in $ft.geometry.coordinates) { foreach ($ring in $poly) { $null = $rings.Add($ring) } } }; foreach ($ring in $rings) { foreach ($once in 1) { $pts = @(foreach ($pt in $ring) { New-Object Drawing.PointF (PX ([double]$pt[0])), (PY ([double]$pt[1])) }); if ($pts.Count -gt 2) { $gr.DrawLines($cp, [Drawing.PointF[]]$pts) } } } }
    if ($zones) {
        $cpx = @{}; $gw1 = $gw + 1; $corner = { param($ci, $cj) $key = $cj * $gw1 + $ci; if (-not $cpx.ContainsKey($key)) { $ll = [Tif]::ToLL($g.X0 + $ci * $g.Px, $g.Y0 - $cj * $g.Px); $cpx[$key] = New-Object Drawing.PointF ([single](PX $ll[1])), ([single](PY $ll[0])) }; $cpx[$key] }
        $thin = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(210, 45, 45, 45)), (1.3 * $u); $inner = New-Object Drawing.Pen ([Drawing.Color]::Black), (1.5 * $u); $inner.DashStyle = 'Dash'
        $halo = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(235, 255, 255, 255)), (6.5 * $u); $bold = New-Object Drawing.Pen ([Drawing.Color]::Black), (3.0 * $u); foreach ($pn in $halo, $bold) { $pn.StartCap = 'Round'; $pn.EndCap = 'Round' }
        foreach ($pass in @(2, $thin), @(0, $halo), @(0, $bold), @(1, $inner)) { foreach ($ed in $edges) { if ($ed[4] -ne $pass[0]) { continue }; $gr.DrawLine($pass[1], (& $corner $ed[0] $ed[1]), (& $corner $ed[2] $ed[3])) } }
        foreach ($pn in $thin, $inner, $halo, $bold) { $pn.Dispose() }
        foreach ($id in 'CFELIX', 'SIDNEY', 'WALLB', 'CML', 'VICTORY', 'CJF', 'COLLIN', 'FRANKP', 'LEV', 'NGLJ2', 'LITTLE') { $r = $gaz[$id]; $x = PX (N $r.longitude); $y = PY (N $r.latitude); $gr.FillEllipse([Drawing.Brushes]::White, $x - 4 * $u, $y - 4 * $u, 8 * $u, 8 * $u); $gr.DrawEllipse((New-Object Drawing.Pen ([Drawing.Color]::Black), (1.6 * $u)), $x - 4 * $u, $y - 4 * $u, 8 * $u, 8 * $u); $nm = ($r.modern_name -replace ',.*| \(.*', ''); if ($id -eq 'NGLJ2') { $nm = 'Boat places (NgLj-2, NgLj-3)' }; if ($id -eq 'SIDNEY') { Add-Text $gr $nm ($x + 9 * $u) ($y - 24 * $u) (15 * $u) 'start' $false } else { Add-Text $gr $nm ($x - 9 * $u) ($y - 10 * $u) (15 * $u) 'end' $false } }
        $sx = PX $shipLon; $sy = PY ([double]$cfg.ships.lat); $kp = New-Object Drawing.Pen ([Drawing.Color]::Black), (3 * $u); $gr.DrawLine($kp, $sx - 9 * $u, $sy, $sx + 9 * $u, $sy); $gr.DrawLine($kp, $sx, $sy - 9 * $u, $sx, $sy + 9 * $u); Add-Text $gr 'Ships, 28 May 1847' ($sx - 14 * $u) ($sy - 12 * $u) (15 * $u) 'end'; Add-Text $gr '(position as printed in the Note)' ($sx - 14 * $u) ($sy + 8 * $u) (13 * $u) 'end' $false
        # labels: each area in the middle of its land (a part of the block by its short name, the others by id), the block above its northernmost land
        foreach ($z in $zones) {
            $ei = -1; for ($q = 0; $q -lt $entries.Count; $q++) { if ($entries[$q].id -eq $z.id) { $ei = $q } }
            if ($ei -ge 0 -and $entries[$ei].members.Count -gt 1) { $x = PX $topLon[$ei]; $y = PY $topLat[$ei]; Add-Text $gr (($z.name -split ':')[0]) ($x + 22 * $u) ($y - 62 * $u) (22 * $u); Add-Text $gr "$($z.share_pct)% of the score" ($x + 22 * $u) ($y - 36 * $u) (15 * $u) 'start' $false; continue }
            $ai = -1; for ($q = 0; $q -lt $NA; $q++) { if ([string]$areas[$q].id -eq $z.id) { $ai = $q } }; if ($ai -lt 0 -or $script:cM[$ai] -le 0) { continue }
            $lab = $(if ($z.listed -eq 'part') { ($z.name -split ':')[0] } else { $z.id }) + " $(F (N $z.share_pct) $(if ((N $z.share_pct) -ge 10) { '0' } else { '0.0' }))%"
            Add-Text $gr $lab (PX ($script:cLon[$ai] / $script:cM[$ai])) ((PY ($script:cLat[$ai] / $script:cM[$ai])) - 9 * $u) (14 * $u) 'middle'
        }
        $km = 111.2 * [Math]::Cos(($B[0] + $B[1]) / 2 * [Math]::PI / 180) * ($B[3] - $B[2]); $bw = $script:pw0 * 20 / $km; $by = $script:ph0 - 30 * $u; $gr.DrawLine((New-Object Drawing.Pen ([Drawing.Color]::Black), (4 * $u)), 30 * $u, $by, 30 * $u + $bw, $by); Add-Text $gr '20 km' (30 * $u) ($by - 26 * $u) (15 * $u)
    }
    Add-Text $gr $title (24 * $u) (18 * $u) $(if ($zones) { 24 * $u } else { 30 * $u })
    if ($legend) {
        $lx = 26 * $u; $ly = $(if ($zones) { 64 } else { 74 }) * $u; $lw = 300 * $u; $lh = 16 * $u; for ($i = 0; $i -lt $lw; $i++) { $c = $pal[[int](255 * $i / $lw)]; $br = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(255, ($c -shr 16) -band 255, ($c -shr 8) -band 255, $c -band 255)); $gr.FillRectangle($br, $lx + $i, $ly, 1.5, $lh); $br.Dispose() }
        $gr.DrawRectangle((New-Object Drawing.Pen ([Drawing.Color]::FromArgb(255, 60, 60, 60)), 1), $lx, $ly, $lw, $lh)
        foreach ($tk in $legend.ticks) { $tx = $lx + $lw * $tk[0]; $gr.DrawLine([Drawing.Pens]::Black, $tx, $ly + $lh, $tx, $ly + $lh + 5 * $u); Add-Text $gr $tk[1] $tx ($ly + $lh + 5 * $u) (13 * $u) 'middle' $false }
        Add-Text $gr $legend.label $lx ($ly + $lh + 24 * $u) (13 * $u) 'start' $false
    }
    $gr.Dispose(); $bm.Save($file, [Drawing.Imaging.ImageFormat]::Png); $bm.Dispose()
}

# --- the runs: each main run, then each side run of it
$variants = @([pscustomobject]@{ id = 'main'; name = 'Weights as set'; set = $null }) + @($cfg.side_runs); $side = New-Object Collections.ArrayList; $main = @{}; $twRows = New-Object Collections.ArrayList
$scoreLegend = @{ label = 'Score of the cell, as a share of the best cell (square-root scale)'; ticks = @(@(0.0, '0'), @(0.316, '0.1'), @(0.5, '0.25'), @(0.707, '0.5'), @(1.0, '1')) }
foreach ($run in $cfg.runs) {
    foreach ($v in $variants) {
        $c = $cfgText | ConvertFrom-Json
        if ($v.set) { foreach ($pr in $v.set.PSObject.Properties) { $path = $pr.Name.Split('.'); $o = $c; for ($i = 0; $i -lt $path.Count - 1; $i++) { $o = $(if ($path[$i] -match '^\d+$') { $o[[int]$path[$i]] } else { $o.($path[$i]) }) }; $o.($path[-1]) = $pr.Value } }
        $s = Get-Score $c $run.id; $sh = [ScoreGrid]::SumBy($s.p, $group, $NG); $all = @(Get-Zones $s $c ([int]$c.zones.also_list)); $zs = @($all | Select-Object -First ([int]$c.zones.count))
        $es = @(Get-EntryShares $s.p)
        $row = [ordered]@{ run = $run.id; variant = $v.id; what = $v.name }; for ($i = 0; $i -lt $NG; $i++) { $row[$groupNames[$i].Substring(0, 3).Trim() + '_pct'] = F (100 * $sh[$i]) }; for ($i = 0; $i -lt $entries.Count; $i++) { $row["area_$($entries[$i].id)_pct"] = F (100 * $es[$i]) }
        $row['highest_discs'] = ($zs | ForEach-Object { "$($_.name) ($($_.share_pct)%)" }) -join '; '; $null = $side.Add([pscustomobject]$row)
        $tw = Get-TestimonyWeight $s $c; $null = $twRows.Add([pscustomobject]@{ run = $run.id; variant = $v.id; floor = $tw.floor; weight_of_accounts_in_grid = $tw.weight_of_accounts_in_grid; mean_fit_over_best_fit = $tw.mean_fit_over_best_fit; share_on_the_accounts_pct = $tw.share_on_the_accounts_pct })
        if ($v.id -ne 'main') { continue }
        $ar = @(Get-Areas $s); $main[$run.id] = @{ s = $s; zones = $zs; shares = $sh; all = $all; areas = $ar }
        $ar | Select-Object * -ExcludeProperty share | Export-Csv "$out\$($run.file)_areas.csv" -NoTypeInformation -Encoding UTF8
        $all | Select-Object * -ExcludeProperty cell | Export-Csv "$out\$($run.file)_zones.csv" -NoTypeInformation -Encoding UTF8
        $sb = New-Object Text.StringBuilder; $null = $sb.AppendLine('row,col,lat_estimate,lon_estimate,land_share,vault_ground_share,km_from_shore,km_from_ships,ice_cells_in_range,terrain,distance,testimony,visibility,searches,score,search_zone,report_area')
        for ($k = 0; $k -lt $n; $k++) { if ($g.Land[$k] -le 0) { continue }; $null = $sb.AppendLine(([string]::Join(',', @([int][Math]::Floor($k / $g.W), ($k % $g.W), (F $g.Lat[$k] '0.0000'), (F $g.Lon[$k] '0.0000'), (F $g.Land[$k] '0.000'), (F $g.Vault[$k] '0.000'), (F $g.ShoreKm[$k] '0.00'), (F $s.km[$k] '0.0'), $g.NObs[$k], (F $s.terr[$k] '0.000'), (F $s.dist[$k] '0.000'), (F $s.test[$k] '0.000'), (F $s.vis[$k] '0.000'), (F $s.srch[$k] '0.000'), ([double]$s.p[$k]).ToString('0.000000E0', $inv), $groupNames[$group[$k]].Substring(0, 3), [string]$areas[$area[$k]].id)))) }
        [IO.File]::WriteAllText("$out\$($run.file)_cells.csv", $sb.ToString(), (New-Object Text.UTF8Encoding $true))
        [Tif]::Write("$out\$($run.file)_score_500m.tif", $s.p, $null, $g.W, $g.H, $g.X0, $g.Y0, $g.Px, '0')
        $mx = $g.MaxOnLand($s.p); $val = New-Object float[] $n; for ($k = 0; $k -lt $n; $k++) { $val[$k] = [Math]::Sqrt($s.p[$k] / $mx) }
        $script:cM = [ScoreGrid]::SumBy($s.p, $area, $NA); $script:cLat = [ScoreGrid]::SumProd($s.p, $latF, $area, $NA); $script:cLon = [ScoreGrid]::SumProd($s.p, $lonF, $area, $NA)
        Save-Map "$out\$($run.file).png" $val "Run $($run.id): $($run.name)" $ar $s.shipLon $scoreLegend
        "run $($run.id) done, $([int]$sw.Elapsed.TotalSeconds) s"
    }
}
$side | Export-Csv "$out\side_runs.csv" -NoTypeInformation -Encoding UTF8; $twRows | Export-Csv "$out\testimony_weight.csv" -NoTypeInformation -Encoding UTF8
# the five factors, as small pictures
$fl = @{ label = 'Factor, 0 to 1'; ticks = @(@(0.0, '0'), @(0.5, '0.5'), @(1.0, '1')) }
$facts = @(@('factor_terrain', 'Terrain: share of vault ground', $main.A.s.terr), @('factor_distance', 'Distance from the ships', $main.A.s.dist), @('factor_visibility', 'Seen from the ice', $main.A.s.vis), @('factor_searches', 'Chance still unfound after the searches', $main.A.s.srch), @('factor_testimony_A', 'Testimony, run A', $main.A.s.test), @('factor_testimony_B', 'Testimony, run B', $main.B.s.test))
foreach ($f in $facts) { Save-Map "$out\$($f[0]).png" $f[2] $f[1] $null 0 $fl 650 }
"pictures done, $([int]$sw.Elapsed.TotalSeconds) s"

# --- the page
function Get-AreaTable($ar) {
    $apart = $false; $rows = foreach ($r in $ar) {
        if ($r.listed -eq 'apart' -and -not $apart) { $apart = $true; "<tr class='div'><td colspan='14'><strong>Listed apart, not ranked.</strong> No account names this ground and the search record for it is a few passing visits. It scores on terrain, nearness to the ships and the absence of evidence, so its share measures how much such ground there is, not how likely it is.</td></tr>" }
        $nm = $(if ($r.listed -eq 'part') { "<span class='part'>of which <strong>$(Esc $r.id)</strong> $(Esc $r.name)</span>" } else { "<strong>$(Esc $r.id)</strong> $(Esc $r.name)" })
        "<tr class='$($r.listed)'><td>$($r.rank)</td><td>$nm</td><td>$($r.share_pct)%</td><td>$($r.land_km2) / $($r.vault_ground_km2)</td><td>$($r.times_grid_average)</td><td>$($r.km_from_ships)</td><td>$($r.terrain)</td><td>$($r.distance)</td><td>$($r.testimony)</td><td>$($r.visibility)</td><td>$($r.searches)</td><td>$($r.share_of_testimony_pct)%</td><td>$(Esc $r.testimony_from)</td><td>$(Esc $r.searched_by)</td></tr>"
    }
    "<div class='tw'><table><thead><tr><th>#</th><th>Area</th><th>Share of score</th><th>Land / vault ground, km&sup2;</th><th>Score per km&sup2;, grid average = 1</th><th>From ships, km</th><th>Terrain</th><th>Distance</th><th>Testimony</th><th>Seen</th><th>Unfound</th><th>Share of all testimony weight in the grid</th><th>Which accounts (share of the area's testimony)</th><th>Searched by (class; share of the area's land inside the search's footprint)</th></tr></thead><tbody>$($rows -join '')</tbody></table></div>"
}
function Get-ZoneTable($zs) { "<div class='tw'><table><thead><tr><th>#</th><th>Zone (3 km round a point; position is an estimate)</th><th>Share of score</th><th>Land / vault ground, km&sup2;</th><th>From ships, km</th><th>Terrain</th><th>Distance</th><th>Testimony</th><th>Seen</th><th>Unfound</th><th>Testimony that reaches it</th><th>Searched by</th></tr></thead><tbody>" + (($zs | ForEach-Object { "<tr><td>$($_.rank)</td><td>$(Esc $_.name)<br><small>$($_.centre_lat_estimate) N, $([Math]::Abs((N $_.centre_lon_estimate))) W; $($_.search_zone)</small></td><td>$($_.share_pct)%</td><td>$($_.land_km2) / $($_.vault_ground_km2)</td><td>$($_.km_from_ships)</td><td>$($_.terrain)</td><td>$($_.distance)</td><td>$($_.testimony)</td><td>$($_.visibility)</td><td>$($_.searches)</td><td>$(Esc $_.testimony_from)</td><td>$(Esc $_.searched_by)</td></tr>" }) -join '') + '</tbody></table></div>' }
$shareRows = for ($i = 0; $i -lt $NG; $i++) { "<tr><td>$(Esc $groupNames[$i])</td><td>$(F (100 * $main.A.shares[$i]))%</td><td>$(F (100 * $main.B.shares[$i]))%</td></tr>" }
$sideHead = ($entries | ForEach-Object { "<th>$(Esc $_.id) %</th>" }) -join ''
$sideRows = foreach ($r in $side) { "<tr><td>$($r.run)</td><td>$(Esc $r.what)</td>" + (($entries | ForEach-Object { "<td>$($r."area_$($_.id)_pct")</td>" }) -join '') + "<td>$(Esc $r.highest_discs)</td></tr>" }
$areaKey = ($areas | ForEach-Object { "<tr><td>$(Esc $_.id)</td><td>$(Esc $_.name)</td><td>$(if ($_.group) { 'part of ' + (Esc (($cfg.report_areas.groups.($_.group) -split ':')[0])) } elseif ($_.ranked) { 'ranked' } else { 'listed apart' })</td><td>$(Esc $_.basis)</td></tr>" }) -join ''
$decRows = ($cfg.decisions.list | ForEach-Object { "<tr><td>$(Esc $_.call)</td><td>$(Esc $_.question)</td><td>$(Esc $_.was)</td><td><strong>$(Esc $_.now)</strong></td><td>$(Esc $_.why)</td><td>$(Esc $_.decided_by)</td><td>$(Esc $_.undo)</td></tr>" }) -join ''
$denseText = foreach ($rid in $cfg.runs.id) { $ar = $main.$rid.areas; $blk = $ar | Where-Object { $_.part_of -eq '' -and @($ar | Where-Object part_of -eq $_.id).Count -gt 0 } | Select-Object -First 1; $core = $ar | Where-Object listed -eq 'part' | Sort-Object { N $_.times_grid_average } -Descending | Select-Object -First 1; $more = @($ar | Where-Object { $_.listed -eq 'ranked' -and $_.id -ne $blk.id -and (N $_.times_grid_average) -gt (N $blk.times_grid_average) }); "Run ${rid}: per km&sup2; the block as a whole scores $($blk.times_grid_average) times the grid average and its densest part ($($core.id)) $($core.times_grid_average) times; " + $(if ($more.Count) { 'denser than the block as a whole: ' + (($more | ForEach-Object { "$($_.id) ($($_.times_grid_average))" }) -join ', ') + '.' } else { 'no other ranked area is denser than the block as a whole.' }) }
$twA = $twRows | Where-Object { $_.run -eq 'A' -and $_.variant -eq 'main' }; $twB = $twRows | Where-Object { $_.run -eq 'B' -and $_.variant -eq 'main' }
$acct = $cfg.testimony.accounts | ForEach-Object { "<tr><td>$($_.id)</td><td>$(Esc $_.name)</td><td>$($_.class)</td><td>$($cfg.testimony.class_weights.($_.class))</td><td>$($_.relevance)</td><td>$(Esc $_.evidence)</td></tr>" }
$w = $cfg.combine.weights
$html = @"
<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Land burial: scored zones on north-west King William Island</title><style>
body{font:16px/1.5 system-ui,Segoe UI,sans-serif;max-width:1500px;margin:0 auto;padding:24px 16px;color:#1d2327;background:#fbfaf7}h1{font-size:1.6rem;margin:0 0 .4em}h2{font-size:1.2rem;margin:2em 0 .5em}p,li{max-width:75ch}
.two{display:grid;grid-template-columns:repeat(auto-fit,minmax(420px,1fr));gap:16px}.six{display:grid;grid-template-columns:repeat(auto-fit,minmax(230px,1fr));gap:12px}img{width:100%;height:auto;display:block;border:1px solid #d5d5cf}
.tw{overflow-x:auto}table{border-collapse:collapse;font-size:.86rem;font-variant-numeric:tabular-nums}th,td{border-bottom:1px solid #d5d5cf;padding:6px 9px;text-align:left;vertical-align:top}small{color:#5a6268}.warn{background:#fff4d6;border-left:4px solid #b7791f;padding:10px 14px;max-width:75ch}
tr.part td{color:#444b50;font-size:.82rem}tr.part td:nth-child(2){padding-left:26px}tr.div td{background:#f0eee8;white-space:normal}tr.apart td{color:#444b50}</style></head><body>
<h1>Where a land burial of Franklin is most likely to be found: scored zones</h1>
<p class="warn">This is a relative score under stated weights, not a probability. It covers a <strong>land</strong> burial only, and only the coast from Cape Felix to Erebus Bay. Sea burial and the body kept aboard are set aside, not disproved: see notes/ranked_zones.md. Zones, never one pin.</p>
<p>Each 500 m cell is scored as terrain &times; distance &times; testimony &times; visibility &times; searches (weights $($w.terrain), $($w.distance), $($w.testimony), $($w.visibility), $($w.searches)). Every number behind this is in data/scoring_weights.json. The ships are placed where the Victory Point Note puts them on 28 May 1847. The two runs differ in one thing: where Su-pung-er's stone-covered place is taken to be. Run B has no source behind it; it is a what-if.</p>
<p>The settings are those decided on 2026-12-23 (table below). Ground that no account points to counts a twentieth as much, area for area, as the best-attested ground; read as a mixture, that puts about $($twA.share_on_the_accounts_pct)% of the testimony factor on the accounts in run A and $($twB.share_on_the_accounts_pct)% in run B, and the rest on "they tell nothing".</p>
<p>The result is reported by area, not by point. The heavy line is the <strong>northern block</strong>: the coast from Cape Maria Louisa round Cape Felix to Cape Sidney, with the ground within 5 km of Cape Felix as its core. The thin lines divide the rest of the coast into five stretches. Two areas are listed apart, because nothing but the absence of evidence speaks for them. The limits are named headlands, so they are estimates good to about 2 km. A larger area holds more score only by being larger: read the share together with the score per km&sup2;. $($denseText -join ' ') See notes/stress_test.md for why the earlier list of five 3 km discs was given up.</p>
<div class="two"><img src="scoring/$($cfg.runs[0].file).png" alt="Heatmap, run A, with the northern block and the other areas outlined"><img src="scoring/$($cfg.runs[1].file).png" alt="Heatmap, run B, with the northern block and the other areas outlined"></div>
<h2>Run A: $(Esc $cfg.runs[0].name)</h2>$(Get-AreaTable $main.A.areas)
<h2>Run B: $(Esc $cfg.runs[1].name)</h2>$(Get-AreaTable $main.B.areas)
<p><small>Factor columns are averages over the area, weighted by score. Testimony ids are those in the weights file. A search class of 1 is weak (snow, in passing), 2 moderate (on foot on clear ground, or a modern survey), 3 a dug site. A search is credited to the whole of its footprint, though most parties kept near the shore.</small></p>
<h2>The areas</h2><div class="tw"><table><thead><tr><th>Id</th><th>Area</th><th>How it is listed</th><th>How it is drawn, and why</th></tr></thead><tbody>$areaKey</tbody></table></div>
<h2>Where the score peaks inside the areas</h2><p>These are the 3 km discs with the most score, none overlapping. <strong>They are not a ranking.</strong> They rearrange when the size of the disc or a single weight is changed. They show where inside an area the score is highest. Positions are estimates from a 500 m grid.</p>
<h3>Run A</h3>$(Get-ZoneTable $main.A.all)
<h3>Run B</h3>$(Get-ZoneTable $main.B.all)
<h2>Share of the score by search zone</h2><div class="tw"><table><thead><tr><th>Zone</th><th>Run A</th><th>Run B</th></tr></thead><tbody>$($shareRows -join '')</tbody></table></div>
<h2>The five factors</h2><div class="six">$(($facts | ForEach-Object { "<img src='scoring/$($_[0]).png' alt='$(Esc $_[1])'>" }) -join '')</div>
<h2>The settings decided on 2026-12-23</h2><p>$(Esc $cfg.decisions.basis)</p><div class="tw"><table><thead><tr><th>Call</th><th>Question</th><th>Was</th><th>Now</th><th>Why</th><th>Decided by</th><th>Side run that undoes it</th></tr></thead><tbody>$decRows</tbody></table></div>
<h2>What changes if a weight is challenged</h2><p>Share of the score in each area, and the discs with the most score, highest first.</p><div class="tw"><table><thead><tr><th>Run</th><th>Change</th>$sideHead<th>Highest discs</th></tr></thead><tbody>$($sideRows -join '')</tbody></table></div>
<h2>The accounts used</h2><div class="tw"><table><thead><tr><th>Id</th><th>Account</th><th>Class</th><th>Class weight</th><th>Relevance</th><th>Rows</th></tr></thead><tbody>$($acct -join '')</tbody></table></div>
<p><small>Built $(Get-Date -Format yyyy-MM-dd) by scripts/build_scores.ps1. Terrain from ArcticDEM v4.1 mosaics (Polar Geospatial Center, CC BY 4.0). Coastline outside the terrain band: Natural Earth 1:10m (generalised).</small></p></body></html>
"@
[IO.File]::WriteAllText("$root\gis\burial_scores_map.html", $html, (New-Object Text.UTF8Encoding $false))
"done $([int]$sw.Elapsed.TotalSeconds) s, peak MB $([int]((Get-Process -Id $PID).PeakWorkingSet64/1MB))"
