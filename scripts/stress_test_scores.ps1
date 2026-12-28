# Stress test of the land-burial scoring (notes\stress_test.md). Reruns the scoring under changed weights and reports which zones hold.
#   in : the same inputs as scripts\build_scores.ps1
#   out: gis\scoring\stress_test\  variants.csv, variant_zones.csv, variant_areas.csv, survival.csv, factor_spread.csv
# It executes the first part of build_scores.ps1 unchanged (everything above its '# --- pictures' line), so the grid, the layers,
# Get-Score and Get-Zones are the builder's own and only the weights differ. Nothing in gis\scoring\ itself is rewritten.
param([string]$Config = '', [string]$OutDir = '', [string]$Only = '')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path); if (-not $Config) { $Config = "$root\data\scoring_weights.json" }
if (-not $OutDir) { $OutDir = "$root\gis\scoring\stress_test" }; $null = New-Item -ItemType Directory -Force $OutDir
$src = [IO.File]::ReadAllLines("$root\scripts\build_scores.ps1"); $cut = -1; for ($i = 0; $i -lt $src.Count; $i++) { if ($src[$i] -like '# --- pictures*') { $cut = $i; break } }; if ($cut -lt 0) { throw 'build_scores.ps1: the pictures marker was not found' }
$body = @(for ($i = 0; $i -lt $cut; $i++) { $l = $src[$i]; if ($l -match '^param\(' -or $l -match '^\$ErrorActionPreference' -or $l -match '^\$root = ' -or $l -match '^\$out = ') { continue }; $l }) -join "`n"
. ([scriptblock]::Create($body))

# --- the variations. set = paths into the weights file, as in its own side_runs.
$vars = New-Object Collections.ArrayList
function Add-Var($group, $id, $name, $set) { $null = $vars.Add([pscustomobject]@{ group = $group; id = $id; name = $name; set = $set }) }
$INF = 'testimony.class_weights.inference'; $factors = 'terrain', 'distance', 'testimony', 'visibility', 'searches'
# The base is the weights file as it stands: since 2026-12-23, distance 40 km, testimony floor 0.05, the Cape Felix camp not counted,
# Su-pung-er a quarter at Cape Felix and three quarters at Victory Point (run A), clear-ground searches at 0.33 (stress_test.md section 10).
# Group '4 decisions' puts each of those back, one at a time and all together.
Add-Var 'base' 'base' 'Weights as set' @{}
foreach ($f in $factors) { Add-Var '1 weights' "${f}_half" "$f weight halved (0.5)" @{ "combine.weights.$f" = 0.5 }; Add-Var '1 weights' "${f}_double" "$f weight doubled (2)" @{ "combine.weights.$f" = 2.0 } }
Add-Var '1 weights' 'inference_025' 'Inference rows at 0.25' @{ $INF = 0.25 }
foreach ($f in $factors) { Add-Var '1 weights + inference 0.25' "${f}_half+inf" "$f weight halved, inference rows at 0.25" @{ "combine.weights.$f" = 0.5; $INF = 0.25 }; Add-Var '1 weights + inference 0.25' "${f}_double+inf" "$f weight doubled, inference rows at 0.25" @{ "combine.weights.$f" = 2.0; $INF = 0.25 } }
$ND = 'combine.weights.distance'; $SUPA = 'testimony.accounts.0.places_by_run.A'; $CAMP = 'testimony.accounts.2.relevance'
$SB = @{ "$SUPA.0.share" = 0.0; "$SUPA.1.share" = 1.0 }; $SF = @{ "$SUPA.0.share" = 1.0; "$SUPA.1.share" = 0.0 }; $SH = @{ "$SUPA.0.share" = 0.5; "$SUPA.1.share" = 0.5 }
$D25 = @{ 'searches.detect.2' = 0.25; 'searches.detect.3' = 0.25 }
function Join-Set { $o = @{}; foreach ($h in $args) { foreach ($k in $h.Keys) { $o[$k] = $h[$k] } }; $o }
Add-Var '2 distance' 'no_distance' 'Distance removed' @{ $ND = 0 }
Add-Var '2 distance' 'no_distance+inf' 'Distance removed, inference rows at 0.25' @{ $ND = 0; $INF = 0.25 }
Add-Var '2 distance' 'no_distance_camp_counted' 'Distance removed, Cape Felix camp counted at 0.3' @{ $ND = 0; $CAMP = 0.3 }
Add-Var '2 distance' 'no_distance_sup_backbay' 'Distance removed, Su-pung-er wholly at Victory Point / Back Bay (run A)' (Join-Set $SB @{ $ND = 0 })
Add-Var '2 distance' 'no_distance_no_searches' 'Distance and searches removed' @{ $ND = 0; 'combine.weights.searches' = 0 }
Add-Var '2 distance' 'no_distance_no_visibility' 'Distance and visibility removed' @{ $ND = 0; 'combine.weights.visibility' = 0 }
Add-Var '2 distance' 'no_distance_floor_025' 'Distance removed, testimony floor 0.25' @{ $ND = 0; 'testimony.floor' = 0.25 }
Add-Var '2 distance' 'distance_only' 'Distance alone (all other factors off)' @{ 'combine.weights.terrain' = 0; 'combine.weights.testimony' = 0; 'combine.weights.visibility' = 0; 'combine.weights.searches' = 0 }
Add-Var '2 distance' 'distance_efold_60' 'Distance e-fold 60 km' @{ 'distance.efold_km' = 60 }
Add-Var '3 audit' 'ships_20min_east' 'Ships 20 minutes of longitude farther east' @{ 'ships.shift_east_minutes' = 20 }
Add-Var '3 audit' 'sup_backbay' 'Su-pung-er wholly at Victory Point / Back Bay (run A)' $SB
Add-Var '3 audit' 'sup_capefelix' 'Su-pung-er wholly at Cape Felix (run A)' $SF
Add-Var '3 audit' 'testimony_floor_002' 'Testimony floor 0.02 (unattested ground counts a fiftieth)' @{ 'testimony.floor' = 0.02 }
Add-Var '3 audit' 'testimony_floor_010' 'Testimony floor 0.10' @{ 'testimony.floor' = 0.10 }
Add-Var '3 audit' 'testimony_floor_050' 'Testimony floor 0.5' @{ 'testimony.floor' = 0.5 }
Add-Var '3 audit' 'searches_strong' 'Searches about twice as telling (detect 0.10 / 0.66, hidden share 0.15)' @{ 'searches.detect.1' = 0.10; 'searches.detect.2' = 0.66; 'searches.detect.3' = 0.66; 'searches.hidden_share' = 0.15 }
Add-Var '3 audit' 'no_searches' 'Searches removed' @{ 'combine.weights.searches' = 0 }
Add-Var '3 audit' 'no_visibility' 'Visibility removed' @{ 'combine.weights.visibility' = 0 }
Add-Var '3 audit' 'visibility_reversed' 'Visibility turned round (hidden ground favoured)' @{ 'combine.weights.visibility' = -1 }
Add-Var '3 audit' 'no_terrain' 'Terrain removed' @{ 'combine.weights.terrain' = 0 }
Add-Var '3 audit' 'no_testimony' 'Testimony removed' @{ 'combine.weights.testimony' = 0 }
Add-Var '3 audit' 'priors_only' 'Terrain, distance and visibility only (no testimony, no searches)' @{ 'combine.weights.testimony' = 0; 'combine.weights.searches' = 0 }
Add-Var '3 audit' 'evidence_only' 'Testimony and searches only (no terrain, distance or visibility)' @{ 'combine.weights.terrain' = 0; 'combine.weights.distance' = 0; 'combine.weights.visibility' = 0 }
Add-Var '3 audit' 'terrain_only' 'Terrain alone: where the vault ground is, with no other factor' @{ 'combine.weights.distance' = 0; 'combine.weights.testimony' = 0; 'combine.weights.visibility' = 0; 'combine.weights.searches' = 0 }
Add-Var '3 audit' 'testimony_only' 'Testimony alone' @{ 'combine.weights.terrain' = 0; 'combine.weights.distance' = 0; 'combine.weights.visibility' = 0; 'combine.weights.searches' = 0 }
Add-Var '3 audit' 'victory_point_case' 'The case for Victory Point: distance halved, Su-pung-er wholly at Victory Point / Back Bay, testimony floor 0.02' (Join-Set $SB @{ $ND = 0.5; 'testimony.floor' = 0.02 })
Add-Var '3 audit' 'victory_point_case_no_distance' 'The same with distance removed' (Join-Set $SB @{ $ND = 0; 'testimony.floor' = 0.02 })
Add-Var '3 audit' 'cape_felix_case' 'The case for Cape Felix: distance 20 km, camp counted at 0.3, Su-pung-er wholly at Cape Felix' (Join-Set $SF @{ 'distance.efold_km' = 20; $CAMP = 0.3 })
Add-Var '3 audit' 'zone_radius_2' 'Zones of 2 km radius' @{ 'zones.radius_km' = 2 }
Add-Var '3 audit' 'zone_radius_5' 'Zones of 5 km radius' @{ 'zones.radius_km' = 5 }
# each setting decided on 2026-12-23 put back to what it was, alone and all together (search row S348 stays at weight 1: it is in the review table)
Add-Var '4 decisions' 'undo_2_distance_20km' 'Call 2 undone: distance e-fold 20 km' @{ 'distance.efold_km' = 20 }
Add-Var '4 decisions' 'undo_3_camp_counted' 'Call 3 undone: Cape Felix camp counted at 0.3' @{ $CAMP = 0.3 }
Add-Var '4 decisions' 'undo_4_supunger_half' 'Call 4 undone: Su-pung-er half at Cape Felix, half at Victory Point (run A)' $SH
Add-Var '4 decisions' 'undo_5_floor_025' 'Call 5 undone: testimony floor 0.25' @{ 'testimony.floor' = 0.25 }
Add-Var '4 decisions' 'undo_6_detect_025' 'Call 6 undone: clear-ground searches find 0.25' $D25
Add-Var '4 decisions' 'undo_all' 'Calls 2 to 6 all undone (the settings before 2026-12-23, S348 apart)' (Join-Set $SH $D25 @{ 'distance.efold_km' = 20; $CAMP = 0.3; 'testimony.floor' = 0.25 })
Add-Var '4 decisions' 'undo_2_and_5' 'Calls 2 and 5 undone: distance 20 km and testimony floor 0.25' @{ 'distance.efold_km' = 20; 'testimony.floor' = 0.25 }
Add-Var '4 decisions' 'undo_all_searches_strong' 'The settings before 2026-12-23 with searches twice as telling (detect 0.10 / 0.50, hidden share 0.15): the run the first stress test meant to make' (Join-Set $SH @{ 'distance.efold_km' = 20; $CAMP = 0.3; 'testimony.floor' = 0.25; 'searches.detect.1' = 0.10; 'searches.detect.2' = 0.50; 'searches.detect.3' = 0.50; 'searches.hidden_share' = 0.15 })
if ($Only) { $keep = @('base') + $Only.Split(','); $vars = @($vars | Where-Object { $_.id -in $keep }) }

function Set-Path($c, $path, $value) { $p = $path.Split('.'); $o = $c; for ($i = 0; $i -lt $p.Count - 1; $i++) { $o = $(if ($p[$i] -match '^\d+$') { $o[[int]$p[$i]] } else { $o.($p[$i]) }); if ($null -eq $o) { throw "no such setting: $path" } }; $o.($p[-1]) = $value }
function Get-Km($a, $b) { $dx = ($a % $g.W) - ($b % $g.W); $dy = [Math]::Floor($a / $g.W) - [Math]::Floor($b / $g.W); [Math]::Sqrt($dx * $dx + $dy * $dy) * $g.Px / 1000 }
$gz03 = [Array]::IndexOf($bands, 'Z03'); $gz06 = [Array]::IndexOf($bands, 'Z06')

$rowsA = New-Object Collections.ArrayList; $rowsV = New-Object Collections.ArrayList; $rowsZ = New-Object Collections.ArrayList; $rowsS = New-Object Collections.ArrayList; $rowsF = New-Object Collections.ArrayList; $base = @{}
foreach ($run in $cfg.runs) {
    foreach ($v in $vars) {
        $c = $cfgText | ConvertFrom-Json; foreach ($k in $v.set.Keys) { Set-Path $c $k $v.set[$k] }
        $s = Get-Score $c $run.id; $sh = [ScoreGrid]::SumBy($s.p, $group, $NG); $all = @(Get-Zones $s $c 12); $top = @($all | Select-Object -First 5)
        if ($v.id -eq 'base') {
            $base[$run.id] = $top
            # how far each factor spreads the score: cells that are at least half land; all of them, and those within 60 km of the ships
            foreach ($scope in 'whole grid', 'within 60 km of the ships') {
                $idx = @(for ($k = 0; $k -lt $n; $k++) { if ($g.Land[$k] -ge 0.5 -and ($scope -eq 'whole grid' -or $s.km[$k] -le 60)) { $k } }); $m = $idx.Count
                $lp = New-Object double[] $m; for ($j = 0; $j -lt $m; $j++) { $lp[$j] = [Math]::Log([Math]::Max(1e-12, $s.p[$idx[$j]])) }; $mp = ($lp | Measure-Object -Average).Average; $vp = 0.0; foreach ($x in $lp) { $vp += ($x - $mp) * ($x - $mp) }
                foreach ($fn in 'terr', 'dist', 'test', 'vis', 'srch') {
                    $lf = New-Object double[] $m; for ($j = 0; $j -lt $m; $j++) { $lf[$j] = [Math]::Log([Math]::Max(1e-9, $s[$fn][$idx[$j]])) }; $mf = ($lf | Measure-Object -Average).Average; $cov = 0.0; $vf = 0.0; for ($j = 0; $j -lt $m; $j++) { $cov += ($lf[$j] - $mf) * ($lp[$j] - $mp); $vf += ($lf[$j] - $mf) * ($lf[$j] - $mf) }
                    $sorted = @($idx | ForEach-Object { [double]$s[$fn][$_] } | Sort-Object)
                    $null = $rowsF.Add([pscustomobject]@{ run = $run.id; scope = $scope; cells = $m; factor = $fn; lowest = F $sorted[0] '0.000'; p05 = F $sorted[[int]($m * 0.05)] '0.000'; median = F $sorted[[int]($m * 0.5)] '0.000'; p95 = F $sorted[[int]($m * 0.95)] '0.000'; highest = F $sorted[$m - 1] '0.000'; p95_over_p05 = F ($sorted[[int]($m * 0.95)] / [Math]::Max(1e-9, $sorted[[int]($m * 0.05)])) '0.0'; sd_of_log = F ([Math]::Sqrt($vf / $m)) '0.00'; share_of_log_score_variance_pct = F (100 * $cov / $vp) '0' })
                }
            }
        }
        # best zone in the Victory Point band (Z03) and in Erebus Bay (Z06), by rank among non-overlapping zones
        $td = $g.TopDiscs($s.p, [double]$c.zones.radius_km, 150); $r03 = ''; $r06 = ''; $s03 = ''; $s06 = ''
        for ($i = 0; $i -lt $td.Length; $i += 2) { $gi = $group[[int]$td[$i]]; if ($gi -eq $gz03 -and -not $r03) { $r03 = $i / 2 + 1; $s03 = F (100 * $td[$i + 1]) }; if ($gi -eq $gz06 -and -not $r06) { $r06 = $i / 2 + 1; $s06 = F (100 * $td[$i + 1]) } }
        $row = [ordered]@{ run = $run.id; group = $v.group; variant = $v.id; what = $v.name }; for ($i = 0; $i -lt $NG; $i++) { $row[$groupNames[$i].Substring(0, 3).Trim() + '_pct'] = F (100 * $sh[$i]) }
        # the report areas (weights file, report_areas): share of the score and score per km2 of land against the grid average, for each entry
        # (the northern block is one entry) and for each part of the block. Ranks are among the ranked entries only.
        $am = [ScoreGrid]::SumBy($s.p, $area, $NA)
        $er = @(for ($i = 0; $i -lt $entries.Count; $i++) { $s0 = 0.0; $ld = 0.0; foreach ($ai in $entries[$i].members) { $s0 += $am[$ai]; $ld += $landA[$ai] }; [pscustomobject]@{ id = [string]$entries[$i].id; listed = $(if ($entries[$i].ranked) { 'ranked' } else { 'apart' }); share = $s0; dens = $s0 / $ld * $landAll; grouped = ($entries[$i].members.Count -gt 1); by_share = ''; by_dens = '' } })
        $rk = 0; foreach ($e in ($er | Where-Object listed -eq 'ranked' | Sort-Object share -Descending)) { $rk++; $e.by_share = $rk }; $rk = 0; foreach ($e in ($er | Where-Object listed -eq 'ranked' | Sort-Object dens -Descending)) { $rk++; $e.by_dens = $rk }
        $pr = @(for ($ai = 0; $ai -lt $NA; $ai++) { [pscustomobject]@{ id = [string]$areas[$ai].id; listed = $(if ($areas[$ai].group) { 'part' } elseif ($areas[$ai].ranked) { 'ranked' } else { 'apart' }); share = $am[$ai]; dens = $am[$ai] / $landA[$ai] * $landAll } })
        foreach ($e in $er) { $null = $rowsA.Add([pscustomobject]@{ run = $run.id; group = $v.group; variant = $v.id; area = $e.id; listed = $e.listed; share_pct = F (100 * $e.share); times_grid_average = F $e.dens '0.00'; rank_by_share = $e.by_share; rank_by_score_per_km2 = $e.by_dens }) }
        foreach ($e in ($pr | Where-Object listed -eq 'part')) { $null = $rowsA.Add([pscustomobject]@{ run = $run.id; group = $v.group; variant = $v.id; area = $e.id; listed = 'part'; share_pct = F (100 * $e.share); times_grid_average = F $e.dens '0.00'; rank_by_share = ''; rank_by_score_per_km2 = '' }) }
        $blk = $er | Where-Object grouped | Select-Object -First 1; $core = $pr | Where-Object listed -eq 'part' | Select-Object -First 1; $oth = @($er | Where-Object { $_.listed -eq 'ranked' -and -not $_.grouped }); $nxt = $oth | Sort-Object share -Descending | Select-Object -First 1; $dn = $oth | Sort-Object dens -Descending | Select-Object -First 1
        $apart = 0.0; foreach ($e in ($er | Where-Object listed -eq 'apart')) { $apart += $e.share }; $dens1 = $pr | Sort-Object dens -Descending | Select-Object -First 1
        $row['block_pct'] = F (100 * $blk.share); $row['block_times_average'] = F $blk.dens '0.00'; $row['block_rank_by_share'] = $blk.by_share; $row['block_rank_by_score_per_km2'] = $blk.by_dens; $row['core_pct'] = F (100 * $core.share); $row['core_times_average'] = F $core.dens '0.00'
        $row['next_ranked_area'] = "$($nxt.id) $(F (100 * $nxt.share))%"; $row['densest_other_ranked_area'] = "$($dn.id) x$(F $dn.dens '0.00')"; $row['densest_single_area'] = "$($dens1.id) x$(F $dens1.dens '0.00')"; $row['listed_apart_pct'] = F (100 * $apart)
        $row['share_on_the_accounts_pct'] = (Get-TestimonyWeight $s $c).share_on_the_accounts_pct
        $t5 = 0.0; foreach ($z in $top) { $t5 += N $z.share_pct }; $row['top_five_total_pct'] = F $t5; $row['best_Z03_rank'] = $r03; $row['best_Z03_pct'] = $s03; $row['best_Z06_rank'] = $r06; $row['best_Z06_pct'] = $s06
        $row['top_five'] = ($top | ForEach-Object { "$($_.rank). $($_.name) ($($_.share_pct)%)" }) -join '; '; $null = $rowsV.Add([pscustomobject]$row)
        foreach ($z in $all) { $null = $rowsZ.Add([pscustomobject]@{ run = $run.id; variant = $v.id; rank = $z.rank; share_pct = $z.share_pct; name = $z.name; centre_lat_estimate = $z.centre_lat_estimate; centre_lon_estimate = $z.centre_lon_estimate; search_zone = $z.search_zone; km_from_ships = $z.km_from_ships; terrain = $z.terrain; distance = $z.distance; testimony = $z.testimony; visibility = $z.visibility; searches = $z.searches; km_from_shore = $z.km_from_shore; testimony_from = $z.testimony_from }) }
        # does each zone of the base run survive? A zone survives if one of the variation's five best zones is centred inside it (within 3 km).
        foreach ($b in $base[$run.id]) {
            $best5 = $null; $d5 = 1e9; foreach ($z in $top) { $d = Get-Km $b.cell $z.cell; if ($d -lt $d5) { $d5 = $d; $best5 = $z } }; $best12 = $null; $d12 = 1e9; foreach ($z in $all) { $d = Get-Km $b.cell $z.cell; if ($d -lt $d12) { $d12 = $d; $best12 = $z } }
            $fixed = 0.0; foreach ($q in $g.Disc($b.cell, 3.0)) { $fixed += $s.p[$q] }
            $state = if ($d5 -le 3.0) { 'holds' } elseif ($d12 -le 3.0) { "drops to $($best12.rank)" } elseif ($d5 -lt 6.0) { 'shifts' } else { 'out' }
            $null = $rowsS.Add([pscustomobject]@{ run = $run.id; group = $v.group; variant = $v.id; base_rank = $b.rank; base_zone = $b.name; state = $state; nearest_top5_rank = $best5.rank; nearest_top5_km = F $d5; nearest_top12_rank = $best12.rank; nearest_top12_km = F $d12; share_of_same_ground_pct = F (100 * $fixed) })
        }
    }
    "run $($run.id): $($vars.Count) variations, $([int]$sw.Elapsed.TotalSeconds) s"
}
$rowsV | Export-Csv "$OutDir\variants.csv" -NoTypeInformation -Encoding UTF8; $rowsZ | Export-Csv "$OutDir\variant_zones.csv" -NoTypeInformation -Encoding UTF8
$rowsS | Export-Csv "$OutDir\survival.csv" -NoTypeInformation -Encoding UTF8; $rowsF | Export-Csv "$OutDir\factor_spread.csv" -NoTypeInformation -Encoding UTF8
$rowsA | Export-Csv "$OutDir\variant_areas.csv" -NoTypeInformation -Encoding UTF8
"written to $OutDir, $([int]$sw.Elapsed.TotalSeconds) s"
