# Fetches the ArcticDEM v4.1 mosaic tiles used by build_terrain.ps1 (about 1.7 GB) and the EGM96 geoid grid. Skips files already here.
# Source: Polar Geospatial Center, AWS open data (pgc-opendata-dems), found through https://stac.pgc.umn.edu/api/v1/ . Licence CC BY 4.0.
# Cite as: Porter, C., et al., ArcticDEM - Mosaics, Version 4.1, 2023, https://doi.org/10.7910/DVN/3VDC4W, Harvard Dataverse.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path); $d = "$root\gis\arcticdem"
$base = 'https://pgc-opendata-dems.s3.us-west-2.amazonaws.com/arcticdem/mosaics/v4.1'
$get = New-Object Collections.ArrayList
foreach ($t in '28_22', '27_23', '27_22') { foreach ($k in 'dem.tif', 'datamask.tif', 'count.tif', 'mad.tif', 'meta.txt') { [void]$get.Add(@("$d\tiles_10m\${t}_10m_v4.1_$k", "$base/10m/$t/${t}_10m_v4.1_$k")) } }
foreach ($t in '27_23_2_2', '27_23_2_1', '27_22_2_2', '27_22_2_1') { foreach ($k in 'dem.tif', 'datamask.tif', 'count.tif', 'meta.txt') { [void]$get.Add(@("$d\tiles_2m\${t}_2m_v4.1_$k", "$base/2m/$($t.Substring(0,5))/${t}_2m_v4.1_$k")) } }
[void]$get.Add(@("$d\geoid\us_nga_egm96_15.tif", 'https://cdn.proj.org/us_nga_egm96_15.tif'))
$a = @('-sS', '--fail', '--retry', '3', '-Z', '--parallel-max', '6'); $n = 0
foreach ($g in $get) { if (-not (Test-Path $g[0])) { $null = New-Item -ItemType Directory -Force (Split-Path $g[0]); $a += @('-o', $g[0], $g[1]); $n++ } }
if ($n) { & curl.exe @a; if ($LASTEXITCODE) { throw "curl ended with $LASTEXITCODE" } }
"$n files fetched, $($get.Count - $n) already here"
