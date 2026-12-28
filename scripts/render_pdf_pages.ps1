# Renders pages of a PDF to PNG with the PDF engine built into Windows 10/11 (no Python or pdftoppm needed).
#   -Pages 12,13      1-based PDF page numbers (not printed page numbers). Leave out with -List.
#   -Width 2000       width of the image in pixels
#   -Crop x,y,w,h     optional: only this part of the page, as fractions 0-1 of its width and height
#   -List             print page sizes only (folding maps stand out by their size)
#   -Sheet            put small pictures of the pages on contact sheets, 40 to a sheet, to find maps by eye
param([Parameter(Mandatory)][string]$Pdf, [int[]]$Pages, [int]$Width = 2000, [double[]]$Crop, [string]$OutDir, [string]$Prefix, [switch]$List, [switch]$Sheet)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Runtime.WindowsRuntime, System.Drawing
$null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Data.Pdf.PdfDocument, Windows.Data.Pdf, ContentType = WindowsRuntime]
$null = [Windows.Storage.Streams.InMemoryRandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
$ext = [System.WindowsRuntimeSystemExtensions].GetMethods()
$opT = ($ext | Where-Object { $_.Name -eq 'AsTask' -and $_.IsGenericMethod -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
$acT = ($ext | Where-Object { $_.Name -eq 'AsTask' -and -not $_.IsGenericMethod -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction' })[0]
function Wait-Op($op, $type) { $t = $opT.MakeGenericMethod($type).Invoke($null, @($op)); $t.Wait(); $t.Result }
function Wait-Act($a) { $acT.Invoke($null, @($a)).Wait() }
$Pdf = (Resolve-Path $Pdf).Path
$file = Wait-Op ([Windows.Storage.StorageFile]::GetFileFromPathAsync($Pdf)) ([Windows.Storage.StorageFile])
$doc = Wait-Op ([Windows.Data.Pdf.PdfDocument]::LoadFromFileAsync($file)) ([Windows.Data.Pdf.PdfDocument])
if ($List) {
    $sizes = for ($i = 0; $i -lt $doc.PageCount; $i++) { $p = $doc.GetPage($i); [pscustomobject]@{ page = $i + 1; w = [int]$p.Size.Width; h = [int]$p.Size.Height }; $p.Dispose() }
    $mw = ($sizes.w | Sort-Object)[[int]($sizes.Count / 2)]; $mh = ($sizes.h | Sort-Object)[[int]($sizes.Count / 2)]
    "pages $($doc.PageCount), usual size $mw x $mh"
    $sizes | Where-Object { $_.w -gt 1.15 * $mw -or $_.h -gt 1.15 * $mh -or $_.w -lt .8 * $mw } | ForEach-Object { "page $($_.page): $($_.w) x $($_.h)" }
    return
}
if (-not $OutDir) { throw 'give -OutDir' }
if (-not (Test-Path $OutDir)) { $null = New-Item -ItemType Directory $OutDir }
if (-not $Prefix) { $Prefix = [IO.Path]::GetFileNameWithoutExtension($Pdf) }
function Get-PageImage($n, $w, $crop) {
    $p = $doc.GetPage($n - 1); $o = New-Object Windows.Data.Pdf.PdfPageRenderOptions
    $sw = $p.Size.Width; $sh = $p.Size.Height
    if ($crop) {
        $o.SourceRect = New-Object Windows.Foundation.Rect ($crop[0] * $sw), ($crop[1] * $sh), ($crop[2] * $sw), ($crop[3] * $sh)
        $o.DestinationWidth = $w; $o.DestinationHeight = [int]($w * $crop[3] * $sh / ($crop[2] * $sw))
    } else { $o.DestinationWidth = $w; $o.DestinationHeight = [int]($w * $sh / $sw) }
    $s = New-Object Windows.Storage.Streams.InMemoryRandomAccessStream
    Wait-Act ($p.RenderToStreamAsync($s, $o)); $p.Dispose()
    New-Object Drawing.Bitmap ([System.IO.WindowsRuntimeStreamExtensions]::AsStreamForRead($s))
}
if ($Sheet) {
    if (-not $Pages) { $Pages = 1..$doc.PageCount }
    $cols = 10; $rows = 4; $cw = 190; $ch = 290
    for ($k = 0; $k -lt $Pages.Count; $k += $cols * $rows) {
        $bmp = New-Object Drawing.Bitmap ($cols * $cw), ($rows * $ch); $g = [Drawing.Graphics]::FromImage($bmp); $g.Clear([Drawing.Color]::White)
        $f = New-Object Drawing.Font 'Arial', 11
        for ($j = 0; $j -lt $cols * $rows -and $k + $j -lt $Pages.Count; $j++) {
            $n = $Pages[$k + $j]; $im = Get-PageImage $n 180 $null
            $x = ($j % $cols) * $cw; $y = [Math]::Floor($j / $cols) * $ch
            $hh = [Math]::Min(270, $im.Height); $ww = [int]($im.Width * $hh / $im.Height)
            $g.DrawImage($im, [int]$x, [int]($y + 16), $ww, $hh); $g.DrawString("$n", $f, [Drawing.Brushes]::Red, [single]$x, [single]$y); $im.Dispose()
        }
        $out = Join-Path $OutDir ("{0}_sheet{1:000}.png" -f $Prefix, $Pages[$k]); $bmp.Save($out, [Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose(); $out
    }
    return
}
foreach ($n in $Pages) {
    $im = Get-PageImage $n $Width $Crop
    $tag = if ($Crop) { '_c' + (($Crop | ForEach-Object { [int]($_ * 1000) }) -join '-') } else { '' }
    $out = Join-Path $OutDir "$Prefix`_p$n$tag.png"; $im.Save($out, [Drawing.Imaging.ImageFormat]::Png); "$out $($im.Width)x$($im.Height)"; $im.Dispose()
}
