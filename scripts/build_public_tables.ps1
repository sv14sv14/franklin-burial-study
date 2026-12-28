# Makes the public copies of the two tables in docs\.
#
#   docs\evidence_public.csv         from data\evidence.csv and data\evidence_review.csv
#   docs\searched_areas_public.csv   from data\searched_areas.csv and data\searched_areas_review.csv
#   docs\sources.csv                 from data\sources.csv
#
# What "public" changes:
#   - A verbatim quote is kept only where data\public_quote_policy.csv says quote_public = yes for the
#     source (sources printed in 1930 or earlier). Otherwise exact_quote is left empty and quote_status
#     says why. Nothing else in the row is changed: the citation, the class, the place and
#     features_described (the project's own words) stay.
#   - The review columns are joined on, so one file tells the whole story of a row.
#   - The columns that only point into folders not published (text file, raw folder) are dropped
#     from the list of sources.
#
# The working tables are never edited by this script. Run it again after any edit of them.
#   powershell -ExecutionPolicy Bypass -File scripts\build_public_tables.ps1

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$docs = Join-Path $root 'docs'
if (-not (Test-Path $docs)) { $null = New-Item -ItemType Directory $docs }

$policy = @{}
Import-Csv (Join-Path $root 'data\public_quote_policy.csv') -Encoding UTF8 | ForEach-Object { $policy[$_.source] = $_ }
$sources = Import-Csv (Join-Path $root 'data\sources.csv') -Encoding UTF8
foreach ($s in $sources) { if (-not $policy.ContainsKey($s.source)) { throw "No line for '$($s.source)' in data\public_quote_policy.csv" } }

# Hobson 1859 is open because the words are Hobson's, of 1859. The same paper also holds its editor's
# words of 2014. A row under that key whose words are the editor's is withheld.
$editorial = 'withheld: Editorial text of 2014 (Stenton, Arctic 67(4)), in copyright.'
function Get-QuoteStatus($source, $whose) {
  $p = $policy[$source]; if (-not $p) { throw "Source '$source' is not in data\public_quote_policy.csv" }
  if ($source -eq 'Hobson 1859' -and $whose -match '(?i)Stenton|editorial') { return $editorial }
  if ($p.quote_public -eq 'yes') { return 'verbatim' }
  return "withheld: $($p.reason)"
}

# A withheld quotation must not come back in through another column (a place phrase copied from
# it, a remark that repeats it). Any run of 60 characters or more that a column shares with the
# withheld quotation is cut to its first 40 characters and marked.
function Hide-Verbatim([string]$text, [string]$quote) {
  if (-not $text -or $quote.Length -lt 60) { return $text }
  for ($guard = 0; $guard -lt 20; $guard++) {
    $hit = $false
    for ($i = 0; $i + 40 -le $quote.Length; $i += 10) {
      $at = $text.IndexOf($quote.Substring($i, 40)); if ($at -lt 0) { continue }
      $qs = $i; $ts = $at
      while ($qs -gt 0 -and $ts -gt 0 -and $quote[$qs - 1] -ceq $text[$ts - 1]) { $qs--; $ts-- }
      $qe = $i + 40; $te = $at + 40
      while ($qe -lt $quote.Length -and $te -lt $text.Length -and $quote[$qe] -ceq $text[$te]) { $qe++; $te++ }
      if ($te - $ts -ge 60) { $text = $text.Substring(0, $ts + 40) + ' [...]' + $text.Substring($te); $hit = $true; break }
    }
    if (-not $hit) { break }
  }
  return $text
}
# The same for wording copied from anywhere else in a withheld source (a remark that quotes the
# next sentence, a place phrase): each column of a withheld row is compared with the whole text of
# its source (scripts\Verbatim.cs) and any shared run of 60 characters or more is cut.
Add-Type -Path (Join-Path $PSScriptRoot 'Verbatim.cs')
# A remark on any row may quote a withheld source (a row from an old book that cites a modern
# paper), so every row is compared with the texts of all withheld sources together. Words that an
# open source prints as well are let through: a modern paper quoting Hobson's report of 1859.
$withheldFiles = @(); $openFiles = @()
foreach ($s in $sources) {
  if (-not $s.text_file) { continue }
  $file = Join-Path $root (Join-Path 'text' $s.text_file)
  if (-not (Test-Path $file -PathType Leaf)) { throw "The text of '$($s.source)' was not found at ${file}: the public tables cannot be checked against it" }
  if ($policy[$s.source].quote_public -eq 'yes') { $openFiles += $file } else { $withheldFiles += $file }
}
$withheldIx = [Verbatim]::BuildFromFiles([string[]]$withheldFiles, 40)
$openIx = [Verbatim]::TextsFromFiles([string[]]$openFiles)
$script:cuts = 0
function Protect-Row($row, [string]$quote, [string]$status) {
  foreach ($prop in @($row.PSObject.Properties)) {
    if ($prop.Name -eq 'exact_quote' -or -not ($prop.Value -is [string]) -or -not $prop.Value) { continue }
    $v = $prop.Value
    if ($status -ne 'verbatim') { $v = Hide-Verbatim $v $quote }
    $v = [Verbatim]::Cut($withheldIx, $openIx, $v, 60, 40)
    if ($v -ne $prop.Value) { $script:cuts++; $prop.Value = $v }
  }
  return $row
}

# --- evidence
$review = @{}; Import-Csv (Join-Path $root 'data\evidence_review.csv') -Encoding UTF8 | ForEach-Object { $review[$_.id] = $_ }
$ev = Import-Csv (Join-Path $root 'data\evidence.csv') -Encoding UTF8
$outEv = foreach ($r in $ev) {
  $st = Get-QuoteStatus $r.source $r.informant
  $rv = $review[$r.id]; if (-not $rv) { throw "$($r.id) is not in data\evidence_review.csv" }
  Protect-Row ([pscustomobject][ordered]@{
    id = $r.id; source = $r.source; page = $r.page; year_recorded = $r.year_recorded; informant = $r.informant
    firsthand_or_secondhand = $r.firsthand_or_secondhand; relevance = $rv.relevance
    place_name_as_written = $r.place_name_as_written; modern_location_estimate = $r.modern_location_estimate
    features_described = $r.features_described
    exact_quote = $(if ($st -eq 'verbatim') { $r.exact_quote } else { '' }); quote_status = $st
    notes = $r.notes
  }) $r.exact_quote $st
}
$outEv | Export-Csv (Join-Path $docs 'evidence_public.csv') -NoTypeInformation -Encoding UTF8

# --- searched areas
$sreview = @{}; Import-Csv (Join-Path $root 'data\searched_areas_review.csv') -Encoding UTF8 | ForEach-Object { $sreview[$_.id] = $_ }
$sa = Import-Csv (Join-Path $root 'data\searched_areas.csv') -Encoding UTF8
$outSa = foreach ($r in $sa) {
  $st = Get-QuoteStatus $r.source "$($r.searcher) $($r.notes)"
  $rv = $sreview[$r.id]; if (-not $rv) { throw "$($r.id) is not in data\searched_areas_review.csv" }
  Protect-Row ([pscustomobject][ordered]@{
    id = $r.id; source = $r.source; page = $r.page; year_searched = $r.year_searched; searcher = $r.searcher
    area_as_written = $r.area_as_written; modern_location_estimate = $r.modern_location_estimate
    season_and_conditions = $r.season_and_conditions; method = $r.method; what_was_found = $r.what_was_found
    zones = $rv.zones; kind = $rv.kind; ground_state = $rv.ground_state; weight_against_grave = $rv.weight_against_grave
    weight_reason = $rv.comment
    exact_quote = $(if ($st -eq 'verbatim') { $r.exact_quote } else { '' }); quote_status = $st
    notes = $r.notes
  }) $r.exact_quote $st
}
$outSa | Export-Csv (Join-Path $docs 'searched_areas_public.csv') -NoTypeInformation -Encoding UTF8

# --- sources
$outSrc = foreach ($s in $sources) {
  [pscustomobject][ordered]@{ source = $s.source; citation = $s.citation; url = $s.url; page_citation_form = $s.page_citation_form
    quotes_reproduced = $policy[$s.source].quote_public; quote_policy_reason = $policy[$s.source].reason }
}
$outSrc | Export-Csv (Join-Path $docs 'sources.csv') -NoTypeInformation -Encoding UTF8

# --- checks: read the files back and test what must hold
$chkEv = Import-Csv (Join-Path $docs 'evidence_public.csv') -Encoding UTF8
$chkSa = Import-Csv (Join-Path $docs 'searched_areas_public.csv') -Encoding UTF8
$problems = @()
if ($chkEv.Count -ne $ev.Count) { $problems += "evidence: $($chkEv.Count) rows written, $($ev.Count) expected" }
if ($chkSa.Count -ne $sa.Count) { $problems += "searched areas: $($chkSa.Count) rows written, $($sa.Count) expected" }
foreach ($r in @($chkEv) + @($chkSa)) {
  $open = $policy[$r.source].quote_public -eq 'yes'
  if (-not $open -and $r.exact_quote) { $problems += "$($r.id): a quote from a withheld source got through" }
  if ($open -and -not $r.exact_quote -and $r.quote_status -ne $editorial) { $problems += "$($r.id): quote missing though the source is open" }
  if ([bool]$r.exact_quote -ne ($r.quote_status -eq 'verbatim')) { $problems += "$($r.id): quote and quote_status disagree" }
}
# no withheld quotation may survive in any other column: test every 60-character window of it
$quoteOf = @{}; foreach ($r in @($ev) + @($sa)) { $quoteOf[$r.id] = $r.exact_quote }
foreach ($r in @($chkEv) + @($chkSa)) {
  if ($r.quote_status -eq 'verbatim') { continue }
  $q = $quoteOf[$r.id]; if ($q.Length -lt 60) { continue }
  $rowText = ($r.PSObject.Properties | ForEach-Object { "$($_.Value)" }) -join "`n"
  for ($i = 0; $i + 60 -le $q.Length; $i += 5) { if ($rowText.Contains($q.Substring($i, 60))) { $problems += "$($r.id): 60 characters of its withheld quotation are still in the row"; break } }
}
# nor any run of 60 characters from anywhere in any withheld source, in any row
# (exact_quote of an open row is that row's own source and is not tested)
foreach ($r in @($chkEv) + @($chkSa)) {
  foreach ($prop in $r.PSObject.Properties) { if ($prop.Name -eq 'exact_quote') { continue }; $len = [Verbatim]::Longest($withheldIx, $openIx, "$($prop.Value)", 60); if ($len -ge 60) { $problems += "$($r.id): column $($prop.Name) still holds $len characters copied from a withheld source" } }
}
"columns that had wording copied from a withheld source cut out: $script:cuts"
foreach ($r in $chkEv) { if (-not $r.features_described) { $problems += "$($r.id): no features_described" } }
# Hobson 1859 is open on the ground that the words are Hobson's: stop if a row under that key is someone else's.
foreach ($r in $chkEv) { if ($r.source -eq 'Hobson 1859' -and $r.exact_quote -and $r.informant -notmatch '^Hobson') { $problems += "$($r.id): Hobson 1859 quote kept though the informant is '$($r.informant)'" } }

$evOpen = @($chkEv | Where-Object { $_.quote_status -eq 'verbatim' }).Count
$saOpen = @($chkSa | Where-Object { $_.quote_status -eq 'verbatim' }).Count
"evidence_public.csv:        $($chkEv.Count) rows; quote kept in $evOpen, withheld in $($chkEv.Count - $evOpen)"
"searched_areas_public.csv:  $($chkSa.Count) rows; quote kept in $saOpen, withheld in $($chkSa.Count - $saOpen)"
"sources.csv:                $($outSrc.Count) sources; quotes reproduced for $(@($outSrc | Where-Object { $_.quotes_reproduced -eq 'yes' }).Count)"
if ($problems.Count) { $problems | Select-Object -First 20; throw "$($problems.Count) problem(s): the public tables are not fit to publish" }
'checks passed: row counts match, no withheld quote got through, every row has features_described'
