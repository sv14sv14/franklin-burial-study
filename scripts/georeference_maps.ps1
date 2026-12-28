# Turns pixel readings from the maps in the PDFs into positions, with an error for each map.
#   in : gis\maps_measured.csv (the maps), gis\map_points.csv (pixel readings), gis\cgndb_lookups.csv,
#        gis\coastline\region_land.geojson, data\gazetteer.csv (only for 'gz:' fixed points)
#   out: gis\map_errors.csv         one row per map: how it was fitted and how far it misses its own fixed points
#        gis\map_measurements.csv   one row per measured feature: position, expected error. All are estimates.
# Fixed points: db:<CGNDB id>, pr:<d m s>,<d m s W>, gz:<place>, or
#               ne:<lat1>,<lat2>,<lon1>,<lon2>,<bearing> = the Natural Earth shore point farthest that way in the box.
# Fit: 5 or more fixed points, affine; a map with km_per_px in maps_measured.csv, its printed scale and north and a shift only.
# Error: each fixed point is left out in turn, placed by the others, and compared with its true position.
# Where it makes that error smaller, the misses at nearby fixed points are also used to correct a position ('local').
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$inv = [Globalization.CultureInfo]::InvariantCulture
function N($s) { [double]::Parse([string]$s, $inv) }
$rad = [Math]::PI / 180; $R = 6371.0; $lat0 = 69.0; $lon0 = -97.5
# stereographic plane centred on King William Island, kilometres
function ToXY($lat, $lon) {
    $p = $lat * $rad; $l = ($lon - $lon0) * $rad; $p0 = $lat0 * $rad
    $k = 2 * $R / (1 + [Math]::Sin($p0) * [Math]::Sin($p) + [Math]::Cos($p0) * [Math]::Cos($p) * [Math]::Cos($l))
    , @(($k * [Math]::Cos($p) * [Math]::Sin($l)), ($k * ([Math]::Cos($p0) * [Math]::Sin($p) - [Math]::Sin($p0) * [Math]::Cos($p) * [Math]::Cos($l))))
}
function ToLL($x, $y) {
    $h = [Math]::Sqrt($x * $x + $y * $y); if ($h -lt 1e-9) { return , @($lat0, $lon0) }
    $c = 2 * [Math]::Atan2($h, 2 * $R); $p0 = $lat0 * $rad
    $lat = [Math]::Asin([Math]::Cos($c) * [Math]::Sin($p0) + $y * [Math]::Sin($c) * [Math]::Cos($p0) / $h) / $rad
    $lon = $lon0 + [Math]::Atan2($x * [Math]::Sin($c), $h * [Math]::Cos($p0) * [Math]::Cos($c) - $y * [Math]::Sin($p0) * [Math]::Sin($c)) / $rad
    , @($lat, $lon)
}
$db = @{}; foreach ($d in Import-Csv "$root\gis\cgndb_lookups.csv" -Encoding UTF8) { $db[$d.id] = $d }
$gz = @{}; foreach ($d in Import-Csv "$root\data\gazetteer.csv" -Encoding UTF8) { if ($d.candidate -eq '1') { $gz[$d.place_id] = $d } }
$land = [IO.File]::ReadAllText("$root\gis\coastline\region_land.geojson") | ConvertFrom-Json
function Dms($s) { $p = @($s.Trim().Split(' ')); $v = 0.0; $f = 1.0; foreach ($q in $p) { $v += (N $q) / $f; $f *= 60 }; $v }
function Resolve-Fix($f) {
    $k, $a = $f.Split([char[]]':', 2)
    switch ($k) {
        'db' { return , @((N $db[$a].lat), (N $db[$a].lon)) }
        'gz' { return , @((N $gz[$a].latitude), (N $gz[$a].longitude)) }
        'pr' { $q = $a.Split(','); return , @((Dms $q[0]), (-(Dms $q[1]))) }
        'ne' {
            $q = $a.Split(',') | ForEach-Object { N $_ }; $best = $null; $bv = -1e9; $sb = [Math]::Sin($q[4] * $rad); $cb = [Math]::Cos($q[4] * $rad)
            foreach ($ft in $land.features) { foreach ($pt in $ft.geometry.coordinates[0]) {
                    if ($pt[1] -ge $q[0] -and $pt[1] -le $q[1] -and $pt[0] -ge $q[2] -and $pt[0] -le $q[3]) { $v = ($pt[0] - $lon0) * 40 * $sb + ($pt[1] - $lat0) * 111.2 * $cb; if ($v -gt $bv) { $bv = $v; $best = @($pt[1], $pt[0]) } } } }
            if (-not $best) { throw "no shore in box $a" }; return , $best
        }
    }
    throw "unknown fix $f"
}
# least squares for y = a + b*u + c*v
function Fit3($c, $t) {
    $m = New-Object 'double[,]' 3, 4
    foreach ($q in $c) { $r = 1.0, $q.x, $q.y; for ($i = 0; $i -lt 3; $i++) { for ($j = 0; $j -lt 3; $j++) { $m[$i, $j] += $r[$i] * $r[$j] }; $m[$i, 3] += $r[$i] * $q.$t } }
    for ($i = 0; $i -lt 3; $i++) { $pv = $i; for ($k = $i + 1; $k -lt 3; $k++) { if ([Math]::Abs(($m[$k, $i])) -gt [Math]::Abs(($m[$pv, $i]))) { $pv = $k } }
        for ($j = 0; $j -lt 4; $j++) { $z = $m[$i, $j]; $m[$i, $j] = $m[$pv, $j]; $m[$pv, $j] = $z }
        for ($k = 0; $k -lt 3; $k++) { if ($k -ne $i) { $w = $m[$k, $i] / $m[$i, $i]; for ($j = $i; $j -lt 4; $j++) { $m[$k, $j] -= $w * $m[$i, $j] } } } }
    , @(($m[0, 3] / $m[0, 0]), ($m[1, 3] / $m[1, 1]), ($m[2, 3] / $m[2, 2]))
}
function Get-Model($c, $map) {
    if ($map.km_per_px) {
        $s = N $map.km_per_px; $b = (N $map.up_bearing) * $rad; $cs = [Math]::Cos($b); $sn = [Math]::Sin($b)
        $bx = @(0, ($s * $cs), (-$s * $sn)); $by = @(0, (-$s * $sn), (-$s * $cs))
        $bx[0] = ($c | ForEach-Object { $_.e - $bx[1] * $_.x - $bx[2] * $_.y } | Measure-Object -Average).Average
        $by[0] = ($c | ForEach-Object { $_.n - $by[1] * $_.x - $by[2] * $_.y } | Measure-Object -Average).Average
        return @{ e = $bx; n = $by }
    }
    @{ e = (Fit3 $c 'e'); n = (Fit3 $c 'n') }
}
function Place($m, $c, $x, $y, $local) {
    $e = $m.e[0] + $m.e[1] * $x + $m.e[2] * $y; $n = $m.n[0] + $m.n[1] * $x + $m.n[2] * $y
    if ($local) {
        $sw = 0.0; $de = 0.0; $dn = 0.0
        foreach ($q in $c) {
            $w = 1 / ([Math]::Pow($q.x - $x, 2) + [Math]::Pow($q.y - $y, 2) + 1); $sw += $w
            $de += $w * ($q.e - ($m.e[0] + $m.e[1] * $q.x + $m.e[2] * $q.y)); $dn += $w * ($q.n - ($m.n[0] + $m.n[1] * $q.x + $m.n[2] * $q.y))
        }
        $e += $de / $sw; $n += $dn / $sw
    }
    , @($e, $n)
}
$pts = Import-Csv "$root\gis\map_points.csv" -Encoding UTF8
$errs = @(); $meas = @()
foreach ($map in Import-Csv "$root\gis\maps_measured.csv" -Encoding UTF8) {
    $c = @($pts | Where-Object { $_.map -eq $map.map -and $_.type -eq 'control' } | ForEach-Object { $ll = Resolve-Fix $_.fix; $xy = ToXY $ll[0] $ll[1]; [pscustomobject]@{ name = $_.feature; x = N $_.x; y = N $_.y; e = $xy[0]; n = $xy[1]; miss = 0.0; missL = 0.0 } })
    if (-not $map.km_per_px -and $c.Count -lt 5) { throw "$($map.map): too few fixed points" }
    foreach ($q in $c) {
        $o = @($c | Where-Object { $_ -ne $q }); $m = Get-Model $o $map
        $a = Place $m $o $q.x $q.y $false; $q.miss = [Math]::Sqrt([Math]::Pow($a[0] - $q.e, 2) + [Math]::Pow($a[1] - $q.n, 2))
        $a = Place $m $o $q.x $q.y $true; $q.missL = [Math]::Sqrt([Math]::Pow($a[0] - $q.e, 2) + [Math]::Pow($a[1] - $q.n, 2))
    }
    $rms = { param($v) [Math]::Sqrt(($v | ForEach-Object { $_ * $_ } | Measure-Object -Average).Average) }
    foreach ($q in $c) { $q | Add-Member missA $q.miss }; $ra = & $rms $c.miss; $rl = & $rms $c.missL; $local = (-not $map.km_per_px) -and $rl -lt $ra
    if ($local) { foreach ($q in $c) { $q.miss = $q.missL } }
    $s = @($c | Sort-Object miss); $med = if ($s.Count % 2) { $s[($s.Count - 1) / 2].miss } else { ($s[$s.Count / 2].miss + $s[$s.Count / 2 - 1].miss) / 2 }
    $m = Get-Model $c $map
    $errs += [pscustomobject][ordered]@{
        map = $map.map; source = $map.source; page = $map.page; title = $map.title; fixed_points = $c.Count
        fit = $(if ($map.km_per_px) { 'printed scale and north' } elseif ($local) { 'affine, corrected locally' } else { 'affine' })
        rms_km = $s.Count; median_km = $med.ToString('0.0', $inv); worst_km = $s[-1].miss.ToString('0.0', $inv); worst_point = $s[-1].name
        rms_plain_affine_km = $ra.ToString('0.0', $inv); misses = (($c | ForEach-Object { "$($_.name) $($_.miss.ToString('0.0', $inv))" }) -join '; ')
    }
    $errs[-1].rms_km = (& $rms $s.miss).ToString('0.0', $inv)
    foreach ($p in $pts | Where-Object { $_.map -eq $map.map -and $_.type -eq 'measure' }) {
        $x = N $p.x; $y = N $p.y
        $near = @($c | Sort-Object { [Math]::Pow($_.x - $x, 2) + [Math]::Pow($_.y - $y, 2) } | Select-Object -First 4)
        # for each feature, use whichever version of the fit does better at the four nearest fixed points
        $ea = & $rms $near.missA; $el = & $rms $near.missL; $useL = (-not $map.km_per_px) -and $el -lt $ea; $er = if ($useL) { $el } else { $ea }
        $a = Place $m $c $x $y $useL; $ll = ToLL $a[0] $a[1]
        $meas += [pscustomobject][ordered]@{
            map = $map.map; feature = $p.feature; latitude = $ll[0].ToString('0.0000', $inv); longitude = $ll[1].ToString('0.0000', $inv)
            error_km = $er.ToString('0.0', $inv); fit = $(if ($map.km_per_px) { 'scale' } elseif ($useL) { 'local' } else { 'affine' }); nearest_fixed_points = ($near.name -join ', '); x = $p.x; y = $p.y; mark = $p.note
        }
    }
}
$errs | Export-Csv "$root\gis\map_errors.csv" -NoTypeInformation -Encoding UTF8
$meas | Export-Csv "$root\gis\map_measurements.csv" -NoTypeInformation -Encoding UTF8
$errs | Format-Table map, fixed_points, fit, rms_km, median_km, worst_km, worst_point, rms_plain_affine_km -AutoSize | Out-String -Width 170
$meas | Sort-Object feature, map | Format-Table feature, map, latitude, longitude, error_km -AutoSize | Out-String -Width 140
