param([string]$Jp2,[string]$Pdf,[int]$W,[int]$H)
# wraps one JPEG 2000 image in a one-page PDF so that the PDF engine of Windows can decode it
$j=[IO.File]::ReadAllBytes($Jp2); $enc=[Text.Encoding]::GetEncoding(28591); $ms=New-Object IO.MemoryStream; $off=@()
function Add-Text($s){ $b=$enc.GetBytes($s); $ms.Write($b,0,$b.Length) }
$pw=$W/4; $ph=$H/4; $c="q $pw 0 0 $ph 0 0 cm /I Do Q"
Add-Text "%PDF-1.5`n"
$off+=$ms.Position; Add-Text "1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj`n"
$off+=$ms.Position; Add-Text "2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj`n"
$off+=$ms.Position; Add-Text "3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 $pw $ph]/Contents 4 0 R/Resources<</XObject<</I 5 0 R>>>>>>endobj`n"
$off+=$ms.Position; Add-Text "4 0 obj<</Length $($c.Length)>>stream`n$c`nendstream endobj`n"
$off+=$ms.Position; Add-Text "5 0 obj<</Type/XObject/Subtype/Image/Width $W/Height $H/Filter/JPXDecode/Length $($j.Length)>>stream`n"
$ms.Write($j,0,$j.Length); Add-Text "`nendstream endobj`n"
$x=$ms.Position; Add-Text "xref`n0 6`n0000000000 65535 f `n"; foreach($o in $off){ Add-Text ("{0:0000000000} 00000 n `n" -f $o) }
Add-Text "trailer<</Size 6/Root 1 0 R>>`nstartxref`n$x`n%%EOF"
[IO.File]::WriteAllBytes($Pdf,$ms.ToArray())
