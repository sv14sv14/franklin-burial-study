# Builds the terrain layer for north-west King William Island (Cape Felix to Erebus Bay) from ArcticDEM v4.1.
#   in : gis\arcticdem\tiles_10m, tiles_2m, geoid (fetched by scripts\download_arcticdem.ps1), gis\zones.csv, gis\anchor_points.csv, data\gazetteer.csv
#   out: gis\terrain\*.tif (EPSG:3413, 10 m cells), gis\terrain_zones.csv, gis\terrain_places.csv, gis\terrain\settings.txt
#        Pictures and the page: scripts\build_terrain_map.ps1
# The DEM shows shape, not material. "Beach crest" means a crest that runs along the slope the way raised beaches do.
param([double]$X0 = -1862000, [double]$Y0 = -1318000, [int]$W = 11700, [int]$H = 3200, [string]$Out = '')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path); if (-not $Out) { $Out = "$root\gis\terrain" }
$inv = [Globalization.CultureInfo]::InvariantCulture; function N($s) { [double]::Parse([string]$s, $inv) }
# --- settings
$shore = 0.9     # m: the 1847 shore above today's. Dyke 2009 (Dyke and Savelle), Table 1: relative sea level stood at least 4 m higher at 549-679 cal BP
                 # (driftwood GSC-5820) and at least 5 m at 810-1070 cal BP (bowhead 29234): 4.4 to 6.6 mm a year, taken as steady, over the 169 years 1847-2016. Range 0.7-1.1 m.
$reach = 2.0     # m above the 1847 shore that storms and pushed ice may reach. A judgement, not from a source.
$high = 2.5      # m above the mean of the land in the 1 km square round it: "high ground". A judgement for a very flat island.
$high3 = 5.0     # m above the mean of the 3 km square round it: also "high ground"; finds broad flat summits. A judgement.
$maxSlope = 5.0  # degrees: steepest ground counted as fit to build on. A judgement.
$steep = 10.0; $flight = 0.12; $rel = 0.12; $curv = 0.0012; $share = 0.4; $minCells = 8
Add-Type -Path "$root\scripts\GeoTiff.cs", "$root\scripts\Terrain.cs"
$sw = [Diagnostics.Stopwatch]::StartNew(); $d = "$root\gis\arcticdem"
$t10 = [Tif[]]@('27_22', '27_23' | ForEach-Object { New-Object Tif "$d\tiles_10m\${_}_10m_v4.1_dem.tif" })
$t2 = [Tif[]]@('27_22_2_1', '27_22_2_2', '27_23_2_1', '27_23_2_2' | ForEach-Object { New-Object Tif "$d\tiles_2m\${_}_2m_v4.1_dem.tif" })
$t = New-Object Terrain ($X0, $Y0, $W, $H, (New-Object Tif "$d\geoid\us_nga_egm96_15.tif"))
$t.Load($t10); [GC]::Collect(); $t.SeaAndSlope(0.4, 30, 30); $t.FixSeaLevel(500, 0.35); $null = $t.DropFalseIslands($shore + 0.1); [GC]::Collect(); $t.ShoreLevels; "sea level done, $([int]$sw.Elapsed.TotalSeconds) s"
$t.Ridges($t2, $rel, $curv, $share); [GC]::Collect(); $kept = $t.Clean($minCells); "crests $kept, $([int]$sw.Elapsed.TotalSeconds) s"
$t.Classify($shore, $reach, $high, $high3, $steep, $flight); $t.Suit($shore, $reach, $maxSlope)
[Tif]::Write("$Out\kwi_nw_classes_10m.tif", $null, $t.Cls, $W, $H, $X0, $Y0, 10, '0')
[Tif]::Write("$Out\kwi_nw_vault_ground_10m.tif", $null, $t.Fit, $W, $H, $X0, $Y0, 10, '0')
[Tif]::Write("$Out\kwi_nw_slope_quarter_degrees_10m.tif", $null, $t.Slope, $W, $H, $X0, $Y0, 10, '255')
[Tif]::Write("$Out\kwi_nw_crest_height_5cm_steps_10m.tif", $null, $t.Relief, $W, $H, $X0, $Y0, 10, '0')
[Tif]::Write("$Out\kwi_nw_height_above_1847_shore_10m.tif", $t.Above($shore), $null, $W, $H, $X0, $Y0, 10, 'nan')
"rasters written, $([int]$sw.Elapsed.TotalSeconds) s"
function Get-Row($name, $what, $s) {
    $r = [ordered]@{ name = $name; ground = $what }; $k = 'land_km2', 'under_water_1847_km2', 'low_km2', 'other_km2', 'beach_crest_km2', 'other_crest_km2', 'high_ground_km2', 'steep_km2', 'between_crests_km2', 'vault_ground_km2', 'vault_ground_within_1km_of_1847_shore_km2', 'vault_ground_height_p10_m', 'vault_ground_height_median_m', 'vault_ground_height_p90_m', 'highest_land_m', 'vault_ground_median_slope_deg'
    for ($i = 0; $i -lt 16; $i++) { $r[$k[$i]] = $s[$i].ToString($(if ($i -lt 11) { '0.00' } else { '0.0' }), $inv) }; $r['vault_ground_share_of_land_pct'] = (100 * $s[9] / [Math]::Max(0.0001, $s[0])).ToString('0', $inv); [pscustomobject]$r
}
$ap = @{}; foreach ($p in Import-Csv "$root\gis\anchor_points.csv" -Encoding UTF8) { $ap[$p.name] = [Tif]::ToXY((N $p.lat), (N $p.lon)) }
$zr = foreach ($z in Import-Csv "$root\gis\zones.csv" -Encoding UTF8 | Where-Object { $_.zone -in 'Z01', 'Z02', 'Z03', 'Z04', 'Z05', 'Z06' }) {
    $q = @($z.anchors.Split(';') | ForEach-Object { , $ap[$_] }); Get-Row "$($z.zone) $($z.name)" "within $($z.half_width_km) km of the zone line" $t.Stats([double[]]@($q | ForEach-Object { $_[0] }), [double[]]@($q | ForEach-Object { $_[1] }), 1000 * (N $z.half_width_km), $shore)
}
$zr | Export-Csv "$root\gis\terrain_zones.csv" -NoTypeInformation -Encoding UTF8
$g = Import-Csv "$root\data\gazetteer.csv" -Encoding UTF8 | Where-Object { $_.candidate -eq '1' -and $_.latitude }
$pr = foreach ($i in 'CFELIX', 'CFCAMP', 'CFHILL', 'WALLB', 'CML', 'VICTORY', 'RECCAIRN', 'IRVING', 'BURWC', 'CJF', 'FRANKP', 'LEV', 'LVHILL', 'NGLJ2', 'NGLJ3') { $p = $g | Where-Object place_id -eq $i; $xy = [Tif]::ToXY((N $p.latitude), (N $p.longitude)); $r = Get-Row $p.modern_name "within 2 km of the first gazetteer position ($($p.confidence) confidence)" $t.Stats([double[]]@($xy[0]), [double[]]@($xy[1]), 2000, $shore); $r | Add-Member place_id $i; $r }
$pr | Export-Csv "$root\gis\terrain_places.csv" -NoTypeInformation -Encoding UTF8
$n = New-Object long[] 9; foreach ($c in $t.Cls) { $n[$c]++ }
$lines = @("Built $(Get-Date -Format yyyy-MM-dd) by scripts\build_terrain.ps1 from ArcticDEM v4.1 (10 m and 2 m mosaics, CC BY 4.0).", "Grid: EPSG:3413, corner $X0 $Y0, $W x $H cells of 10 m.", "1847 shore: $shore m above today's sea level; storm reach $reach m; high ground $high m above its 1 km square or $high3 m above its 3 km square; steepest building ground $maxSlope degrees.", 'Sea level measured in the DEM 150-400 m off the shore:') + $t.ShoreLevels + @("Classes, km2: 1 under water in 1847 $($n[1]/1e4); 2 low $($n[2]/1e4); 3 other $($n[3]/1e4); 4 beach crest $($n[4]/1e4); 5 other crest $($n[5]/1e4); 6 high ground $($n[6]/1e4); 7 steep $($n[7]/1e4); 8 between beach crests $($n[8]/1e4)")
[IO.File]::WriteAllLines("$Out\settings.txt", $lines); $lines[-1]
"done $([int]$sw.Elapsed.TotalSeconds) s, peak MB $([int]((Get-Process -Id $PID).PeakWorkingSet64/1MB))"