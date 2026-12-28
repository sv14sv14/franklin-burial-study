# Draws the terrain pictures and the page gis\terrain_map.html from the rasters made by build_terrain.ps1.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path); $o = "$root\gis\terrain"
$inv = [Globalization.CultureInfo]::InvariantCulture; function N($s) { [double]::Parse([string]$s, $inv) }; function F($v, $f = '0.0') { ([double]$v).ToString($f, $inv) }; function Esc($s) { ([string]$s).Replace('&', '&amp;').Replace('<', '&lt;').Replace('"', '&quot;') }
function Get-Short($t) { $t -replace ',.*| \(.*', '' }
function Get-Trust($t) { if ($t -match '\((\w+) confidence') { ' <small>[position: ' + $Matches[1] + ' confidence]</small>' } }
Add-Type -Path "$root\scripts\GeoTiff.cs", "$root\scripts\Terrain.cs", "$root\scripts\Render.cs" -ReferencedAssemblies System.Drawing
Add-Type -AssemblyName System.Drawing
$d = "$root\gis\arcticdem"
$t10 = [Tif[]]@('27_22', '27_23' | ForEach-Object { New-Object Tif "$d\tiles_10m\${_}_10m_v4.1_dem.tif" })
$t2 = [Tif[]]@('27_22_2_1', '27_22_2_2', '27_23_2_1', '27_23_2_2' | ForEach-Object { New-Object Tif "$d\tiles_2m\${_}_2m_v4.1_dem.tif" })
$cls = New-Object Tif "$o\kwi_nw_classes_10m.tif"
$pal = [Render]::Pal('505f8296 a04f9fe0 70a6d4f0 0 d0d9480f c07b2cbf 90159a8c c0c00000 90f5d565')
$views = @(
    @{ id = 'overview'; t = 'Cape Felix to Erebus Bay'; b = 69.06, 69.95, -99.75, -97.45; w = 1500; z = 10; dem = $t10; px = 10; p = 'CFELIX CML VICTORY CJF COLLIN FRANKP LEV EREBUSB LITTLE' }
    @{ id = 'cape_felix'; t = 'Cape Felix and the summer camp'; b = 69.79, 69.93, -98.30, -97.70; w = 1500; z = 8; dem = $t2; px = 2; p = 'CFELIX CFCAMP CFHILL WALLB SIDNEY' }
    @{ id = 'victory_point'; t = 'Victory Point, the 1848 landing and Cape Jane Franklin'; b = 69.555, 69.70, -98.60, -98.05; w = 1500; z = 8; dem = $t2; px = 2; p = 'VICTORY RECCAIRN CJF BACKB FRANKP' }
    @{ id = 'le_vesconte'; t = 'Franklin Point to Le Vesconte Point'; b = 69.25, 69.50, -98.95, -98.25; w = 1300; z = 8; dem = $t2; px = 2; p = 'LEV LVHILL PAYER TWOGR' }
    @{ id = 'erebus_bay'; t = 'Southern Erebus Bay'; b = 69.09, 69.22, -99.40, -98.75; w = 1500; z = 8; dem = $t2; px = 2; p = 'NGLJ2 NGLJ3 LITTLE' })
$g = @{}; foreach ($r in Import-Csv "$root\data\gazetteer.csv" -Encoding UTF8) { if ($r.candidate -eq '1' -and $r.latitude) { $g[$r.place_id] = $r } }
$jpg = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object MimeType -eq 'image/jpeg'; $ep = New-Object Drawing.Imaging.EncoderParameters 1; $ep.Param[0] = New-Object Drawing.Imaging.EncoderParameter ([Drawing.Imaging.Encoder]::Quality), 84L
$figs = foreach ($v in $views) {
    $b = $v.b; $tmp = "$o\$($v.id).png"; $sz = [Render]::Picture($tmp, $v.dem, $v.px, $cls, $pal, $b[0], $b[1], $b[2], $b[3], $v.w, $v.z)
    $im = [Drawing.Image]::FromFile($tmp); $im.Save("$o\$($v.id).jpg", $jpg, $ep); $im.Dispose(); [IO.File]::Delete($tmp)
    $w = $sz[0]; $h = $sz[1]; $km = 111.4 * [Math]::Cos(($b[0] + $b[1]) / 2 * [Math]::PI / 180) * ($b[3] - $b[2]); $bar = if ($km -gt 60) { 20 } elseif ($km -gt 22) { 5 } else { 2 }; $bw = $w * $bar / $km; $f = [int]($w / 62)
    $marks = foreach ($i in $v.p.Split(' ')) { $r = $g[$i]; if (-not $r) { continue }; $x = ((N $r.longitude) - $b[2]) / ($b[3] - $b[2]) * $w; $y = ($b[1] - (N $r.latitude)) / ($b[1] - $b[0]) * $h; if ($x -lt 0 -or $y -lt 0 -or $x -gt $w -or $y -gt $h) { continue }; $right = $x -lt $w * 0.72 -and $i -ne 'NGLJ3'; "<circle cx='$(F $x)' cy='$(F $y)' r='$($f/3)' class='m'/><text x='$(F ($x + $(if ($right) { $f * .6 } else { -$f * .6 })))' y='$(F ($y + $f * .35))' text-anchor='$(if ($right) { 'start' } else { 'end' })'>$(Esc (Get-Short $r.modern_name))</text>" }
    "<figure><figcaption>$(Esc $v.t)</figcaption><svg viewBox='0 0 $w $h' style='font-size:${f}px' role='img' aria-label='Terrain: $(Esc $v.t)'><image href='terrain/$($v.id).jpg' width='$w' height='$h'/>$($marks -join '')<path d='M$($f) $($h - $f)h$(F $bw)' class='bar'/><text x='$($f)' y='$($h - 1.6 * $f)'>$bar km</text></svg></figure>"
}
function Get-Table($file, $first) { $r = Import-Csv $file -Encoding UTF8; "<div class='tw'><table><thead><tr><th>$first</th><th>Land, km&sup2;</th><th>Vault ground, km&sup2;</th><th>Share of land</th><th>Of it within 1 km of the 1847 shore, km&sup2;</th><th>Its height above the 1847 shore, m (10% / middle / 90%)</th><th>Highest land, m</th><th>Its middle slope</th></tr></thead><tbody>" + (($r | ForEach-Object { "<tr><td>$(Esc $_.name)$(Get-Trust $_.ground)</td><td>$(F $_.land_km2)</td><td>$(F $_.vault_ground_km2)</td><td>$($_.vault_ground_share_of_land_pct)%</td><td>$(F $_.vault_ground_within_1km_of_1847_shore_km2)</td><td>$($_.vault_ground_height_p10_m) / $($_.vault_ground_height_median_m) / $($_.vault_ground_height_p90_m)</td><td>$($_.highest_land_m)</td><td>$($_.vault_ground_median_slope_deg)&deg;</td></tr>" }) -join '') + '</tbody></table></div>' }
$leg = @(@('d9480f', 'Raised-beach crest'), @('f5d565', 'Ground between beach crests'), @('159a8c', 'High ground'), @('7b2cbf', 'Other crest (includes stream banks)'), @('a6d4f0', 'Low: less than 2 m above the 1847 shore'), @('4f9fe0', 'Land today, under water in 1847'), @('9aa6ae', 'Sea today'), @('c00000', 'Steeper than 10&deg;')) | ForEach-Object { "<span><i style='background:#$($_[0])'></i>$($_[1])</span>" }
$html = @"
<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Vault ground on north-west King William Island</title><style>
body{font:16px/1.5 system-ui,Segoe UI,sans-serif;max-width:1100px;margin:0 auto;padding:24px 16px;color:#1d2327;background:#fbfaf7}h1{font-size:1.6rem;margin:0 0 .4em}h2{font-size:1.2rem;margin:2em 0 .5em}figure{margin:1.6em 0}figcaption{font-weight:600;margin-bottom:.4em}svg{width:100%;height:auto;display:block;background:#dfe5e8}
svg text{fill:#111;stroke:#fff;stroke-width:.22em;paint-order:stroke;font-weight:600}.m{fill:#fff;stroke:#111;stroke-width:3}.bar{stroke:#111;stroke-width:5}.leg{display:flex;flex-wrap:wrap;gap:6px 18px;position:sticky;top:0;background:#fbfaf7;padding:8px 0;font-size:.9rem;z-index:1}.leg i{display:inline-block;width:14px;height:14px;margin-right:6px;vertical-align:-2px}
.tw{overflow-x:auto}table{border-collapse:collapse;font-size:.88rem;font-variant-numeric:tabular-nums}th,td{border-bottom:1px solid #d5d5cf;padding:6px 10px;text-align:right;vertical-align:top}th:first-child,td:first-child{text-align:left}small{color:#5a6268}</style></head><body>
<h1>Where the ground would allow a stone vault: Cape Felix to Erebus Bay</h1>
<p>Colours mark ground by its shape, read from ArcticDEM. &ldquo;Vault ground&rdquo; is a raised beach, other crest or high ground, no steeper than 5&deg;, at least 2 m above the shore of 1847. It says where a vault <em>could</em> stand. It is not evidence that one does, and it does not rank the zones.</p>
<div><div class="leg">$($leg -join '')</div>
$($figs -join "`n")</div>
<h2>By search zone</h2>$(Get-Table "$root\gis\terrain_zones.csv" 'Zone')
<h2>Around named places, within 2 km</h2>$(Get-Table "$root\gis\terrain_places.csv" 'Place')
<h2>How far to trust it</h2><ul>
<li>The DEM shows shape, not material. A crest that follows the slope like a raised beach is very likely gravel here, but only photographs, the surficial geology map or a visit can say so. Dyke and Savelle found every beach they surveyed on the island to be gravel (2009, <em>Arctic</em> 62(4), under &ldquo;General Archaeological Site Distribution&rdquo;).</li>
<li>The 1847 shore is put 0.9 m above today's sea level, range 0.7 to 1.1 m: an estimate from the dated shorelines in Dyke and Savelle, Table 1, taking the rise as steady.</li>
<li>Sea level itself was measured in the DEM, just off the shore. Tide and ice add a few tenths of a metre. Heights are good to roughly 1 m.</li>
<li>The limits are judgements, not from a source: 2 m above the 1847 shore, 5&deg; of slope, and for high ground 2.5 m above the kilometre around it or 5 m above the 3 km around it.</li>
<li>Only a band along the coast was classed. Plain grey land in the overview, inland and to the south-east, was not looked at.</li>
<li>In Erebus Bay the shore is so flat that the edge of the blue follows the edges of the satellite strips in places (straight zigzags). The 1847 shoreline there is uncertain by hundreds of metres. Pale patches have no data, including parts of some islets.</li>
<li>Many ridges in Erebus Bay run inland from the coast, the way ground shaped by ice sheets does. Only their flanks and tips look like beaches.</li>
<li>Low crests under about 12 cm, and anything as small as a grave or cairn, cannot be seen at all.</li>
<li>Places are drawn at the first position in the gazetteer. Most are estimates, some by 2 km.</li></ul>
<p><small>DEM(s) created by the Polar Geospatial Center from Maxar imagery: ArcticDEM mosaics v4.1, CC BY 4.0. Rasters for QGIS are in gis/terrain (EPSG:3413). Vertical scale of the shading is exaggerated 8 to 10 times.</small></p></body></html>
"@
[IO.File]::WriteAllText("$root\gis\terrain_map.html", $html, (New-Object Text.UTF8Encoding $false))
Get-ChildItem $o -Filter *.jpg | ForEach-Object { "$($_.Name) $([int]($_.Length/1KB)) KB" }