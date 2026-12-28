# Converts a text-layer PDF to plain UTF-8 text using Microsoft Word (PDF Reflow).
# Used only for sources that exist as PDF with no OCR/XML alternative.
# Word reflows the document, so the PDF's page breaks are mostly lost: take page numbers
# from the PDF itself, not from the output of this script.
# Usage: powershell -File scripts\convert_pdf_with_word.ps1 -Pdf <path> -Out <path> -Header "<source line>"
param(
    [Parameter(Mandatory = $true)][string]$Pdf,
    [Parameter(Mandatory = $true)][string]$Out,
    [string]$Header = ''
)

$word = New-Object -ComObject Word.Application
$word.Visible = $false
$word.DisplayAlerts = 0
try {
    # Open(FileName, ConfirmConversions, ReadOnly, AddToRecentFiles)
    $doc = $word.Documents.Open($Pdf, $false, $true, $false)
    $raw = $doc.Content.Text
    $doc.Close($false)
} finally {
    $word.Quit()
    [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($word)
}

# Word uses CR for paragraph ends, VT for line breaks, FF for page breaks, BEL for table cells.
$t = $raw -replace "`f", "`n[[page break]]`n" -replace "[`r`v]", "`n" -replace "`a", ' | '
$t = $t -replace "[\u00A0\u2002\u2003\u2009]", ' ' -replace "\u00AD", ''
$lines = foreach ($line in ($t -split "`n")) { ($line -replace '[ \t]+', ' ').Trim() }
# collapse runs of blank lines
$outLines = New-Object System.Collections.Generic.List[string]
if ($Header) { $outLines.Add($Header); $outLines.Add('') }
$blank = $false
foreach ($line in $lines) {
    if ($line -eq '') { if (-not $blank) { $outLines.Add('') }; $blank = $true }
    else { $outLines.Add($line); $blank = $false }
}
[System.IO.File]::WriteAllText($Out, (($outLines -join "`n") + "`n"), (New-Object System.Text.UTF8Encoding($false)))
"{0:N0} bytes, {1:N0} lines -> {2}" -f (Get-Item $Out).Length, $outLines.Count, $Out
