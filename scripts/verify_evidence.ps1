# Checks an evidence CSV (or a fragment in data\parts) against the files in text/.
#   - every exact_quote must be a contiguous, verbatim passage of the cited text file
#     (whitespace is normalised, nothing else)
#   - the "text L<n>" in the page column must be the line where that passage starts
#   - for books with page markers, the cited page must match the marker above that line
#   - firsthand_or_secondhand must be firsthand, secondhand, unclear or inference
# Works on data\evidence.csv and data\searched_areas.csv.
# Usage: powershell -File scripts\verify_evidence.ps1 [-Csv data\evidence.csv] [-Quiet]
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [string]$Csv = '',
    [switch]$Quiet
)
if (-not $Csv) { $Csv = Join-Path $Root 'data\evidence.csv' }
$textDir = Join-Path $Root 'text'
$sources = @{}
foreach ($s in (Import-Csv (Join-Path $Root 'data\sources.csv') -Encoding UTF8)) { $sources[$s.source] = $s.text_file }

$cache = @{}
function Get-Doc([string]$file) {
    if ($cache.ContainsKey($file)) { return $cache[$file] }
    $lines = [System.IO.File]::ReadAllLines((Join-Path $textDir $file), [System.Text.Encoding]::UTF8)
    $sb = New-Object System.Text.StringBuilder
    $starts = New-Object 'int[]' $lines.Count
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $starts[$i] = $sb.Length
        $n = ($lines[$i] -replace '\s+', ' ').Trim()
        if ($n -ne '') { [void]$sb.Append($n).Append(' ') }
    }
    $doc = @{ lines = $lines; norm = $sb.ToString(); starts = $starts }
    $cache[$file] = $doc
    return $doc
}
function Get-LineAt($doc, [int]$offset) {
    $lo = 0; $hi = $doc.starts.Count - 1
    while ($lo -lt $hi) { $mid = [int][Math]::Ceiling(($lo + $hi) / 2); if ($doc.starts[$mid] -le $offset) { $lo = $mid } else { $hi = $mid - 1 } }
    return $lo + 1
}
function Get-PageMarker($doc, [int]$line) {
    for ($i = $line - 1; $i -ge 0; $i--) { if ($doc.lines[$i] -match '^\[\[p\. (.+?) \| leaf (\d+)\]\]$') { return @{ page = $Matches[1]; leaf = $Matches[2] } } }
    return $null
}

$rows = @(Import-Csv $Csv -Encoding UTF8)
$bad = 0; $n = 0
foreach ($r in $rows) {
    $n++
    $tag = if ($r.PSObject.Properties['id'] -and $r.id) { $r.id } else { "row $n" }
    $problems = @()
    if (-not $sources.ContainsKey($r.source)) { $problems += "unknown source '$($r.source)'" }
    else {
        $doc = Get-Doc $sources[$r.source]
        $q = ($r.exact_quote -replace '\s+', ' ').Trim()
        if ($q.Length -lt 15) { $problems += 'quote missing or too short' }
        else {
            $pos = $doc.norm.IndexOf($q, [System.StringComparison]::Ordinal)
            if ($pos -lt 0) { $problems += 'QUOTE NOT FOUND verbatim in text file' }
            else {
                $actual = Get-LineAt $doc $pos
                if ($r.page -match 'text L(\d+)') {
                    $claimed = [int]$Matches[1]
                    if ($claimed -ne $actual) {
                        # the same words may occur more than once: accept if they also start at the claimed line
                        $ok = $false; $p2 = $pos
                        while ($p2 -ge 0) { if ((Get-LineAt $doc $p2) -eq $claimed) { $ok = $true; break }; $p2 = $doc.norm.IndexOf($q, $p2 + 1, [System.StringComparison]::Ordinal) }
                        if (-not $ok) { $problems += "quote starts at text L$actual, row says L$claimed" } else { $actual = $claimed }
                    }
                } else { $problems += "page column has no 'text L<n>' (quote starts at text L$actual)" }
                $mk = Get-PageMarker $doc $actual
                if ($mk) {
                    if ($mk.page -eq 'unnumbered') { if ($r.page -notmatch "leaf $($mk.leaf)\b") { $problems += "page should read 'unnumbered (leaf $($mk.leaf))'" } }
                    else {
                        $num = ($mk.page -replace ' inferred', '')
                        if ($r.page -notmatch "^p\. $num\b") { $problems += "page marker above the quote is p. $($mk.page), row says '$($r.page)'" }
                        if ($mk.page -match 'inferred' -and $r.page -notmatch 'inferred') { $problems += "page number is inferred in the text file; say 'p. $num (inferred)'" }
                    }
                }
            }
        }
    }
    $cols = $r.PSObject.Properties.Name
    if ($cols -contains 'firsthand_or_secondhand' -and $r.firsthand_or_secondhand -notin @('firsthand', 'secondhand', 'unclear', 'inference')) { $problems += "firsthand_or_secondhand is '$($r.firsthand_or_secondhand)'" }
    if ($cols -contains 'year_recorded' -and $r.year_recorded -notmatch '^\d{4}(-\d{2,4})?$') { $problems += "year_recorded is '$($r.year_recorded)'" }
    if ($cols -contains 'year_searched' -and $r.year_searched -notmatch '\d{4}') { $problems += "year_searched is '$($r.year_searched)'" }
    if ($r.modern_location_estimate -match '\d{2}\s*°|\d{2}\.\d+\s*[NW]\b' -and $r.modern_location_estimate -notmatch 'estimate|source') { $problems += 'coordinates given without saying whether they are from the source or an estimate' }
    if ($problems.Count -gt 0) { $bad++; "$tag [$($r.source), $($r.page)]"; $problems | ForEach-Object { "    - $_" } }
}
"{0} rows checked, {1} with problems  ({2})" -f $rows.Count, $bad, (Split-Path $Csv -Leaf)
