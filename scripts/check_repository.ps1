# Pre-push check. Lists what would be published under .gitignore and stops (exit code 1) if
# something is among it that should not be:
#   1. a file too large for GitHub,
#   2. a verbatim quotation that the public tables withhold (data\public_quote_policy.csv),
#   3. a personal detail (an e-mail address, a path into a user's folder),
#   4. a missing part of the final product, or a page in docs\ that loads something from outside,
#   5. a working note (notes\ is kept out by the owner's decision), a pointer to one in the
#      public pages, or a LICENSE that is not the licence the README names.
# It reads .gitignore itself (git is not needed) and understands the kinds of line used there:
# /folder/, /path/file, /folder/*.ext, a bare name, and * in a name.
#   powershell -ExecutionPolicy Bypass -File scripts\check_repository.ps1

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$problems = New-Object System.Collections.Generic.List[string]

# --- 0. what would be published
$rules = foreach ($line in [IO.File]::ReadAllLines((Join-Path $root '.gitignore'))) {
  $l = $line.Trim(); if (-not $l -or $l.StartsWith('#')) { continue }
  $anchored = $l.StartsWith('/'); $dir = $l.EndsWith('/'); $body = $l.Trim('/')
  $rx = [regex]::Escape($body).Replace('\*', '[^/]*')
  if ($anchored) { if ($dir) { "^$rx/" } else { "^$rx$" } } else { if ($dir) { "(^|/)$rx/" } else { "(^|/)$rx$" } }
}
$all = Get-ChildItem $root -Recurse -File -Force | Where-Object { $_.FullName -notmatch '\\\.git\\' }
$kept = New-Object System.Collections.Generic.List[object]; $ignoredBytes = 0L; $ignoredCount = 0
foreach ($f in $all) {
  $rel = $f.FullName.Substring($root.Length + 1).Replace('\', '/')
  $hit = $false; foreach ($rx in $rules) { if ($rel -match $rx) { $hit = $true; break } }
  if ($hit) { $ignoredBytes += $f.Length; $ignoredCount++ } else { $kept.Add([pscustomobject]@{ rel = $rel; file = $f }) }
}
$keptBytes = ($kept | ForEach-Object { $_.file.Length } | Measure-Object -Sum).Sum
"would be published: $($kept.Count) files, $([Math]::Round($keptBytes / 1MB, 1)) MB    kept out by .gitignore: $ignoredCount files, $([Math]::Round($ignoredBytes / 1MB)) MB"
$kept | Group-Object { ($_.rel -split '/')[0] } | Sort-Object Name | ForEach-Object { "  {0,-16} {1,4} files {2,8:N1} MB" -f $_.Name, $_.Count, (($_.Group | ForEach-Object { $_.file.Length } | Measure-Object -Sum).Sum / 1MB) }

# --- 1. size
foreach ($k in $kept) { if ($k.file.Length -gt 50MB) { $problems.Add("too large for GitHub ($([Math]::Round($k.file.Length / 1MB)) MB): $($k.rel)") } }
"largest: " + (($kept | Sort-Object { $_.file.Length } -Descending | Select-Object -First 3 | ForEach-Object { "$($_.rel) $([Math]::Round($_.file.Length / 1MB, 1)) MB" }) -join '; ')

# --- text files among them
$textExt = '.md', '.csv', '.json', '.geojson', '.html', '.txt', '.ps1', '.cs', '.gitignore', '.gitattributes'
$texts = foreach ($k in $kept) { if ($textExt -contains $k.file.Extension.ToLower() -or $k.file.Name -like '.git*' -or $k.file.Name -eq 'LICENSE') { [pscustomobject]@{ rel = $k.rel; text = [IO.File]::ReadAllText($k.file.FullName) } } }

# --- 2. withheld quotations
$evPath = Join-Path $root 'data\evidence.csv'; $saPath = Join-Path $root 'data\searched_areas.csv'
if ((Test-Path $evPath) -and (Test-Path $saPath)) {
  $status = @{}
  Import-Csv (Join-Path $root 'docs\evidence_public.csv') -Encoding UTF8 | ForEach-Object { $status[$_.id] = $_.quote_status }
  Import-Csv (Join-Path $root 'docs\searched_areas_public.csv') -Encoding UTF8 | ForEach-Object { $status[$_.id] = $_.quote_status }
  $working = @(Import-Csv $evPath -Encoding UTF8) + @(Import-Csv $saPath -Encoding UTF8)
  # Words that an open source also prints are not withheld words: a modern paper quoting Hobson's
  # report of 1859 is the usual case.
  $openText = (($working | Where-Object { $status[$_.id] -eq 'verbatim' } | ForEach-Object { $_.exact_quote }) -join "`n")
  $alsoOpen = 0
  $needles = foreach ($r in $working) {
    if (-not $status.ContainsKey($r.id)) { $problems.Add("$($r.id) is not in the public tables: run scripts\build_public_tables.ps1"); continue }
    if ($status[$r.id] -eq 'verbatim') { continue }
    $q = $r.exact_quote; if ($q.Length -lt 60) { continue }
    $needle = $q.Substring(0, [Math]::Min(80, $q.Length))
    if ($openText.Contains($needle)) { $alsoOpen++; continue }
    [pscustomobject]@{ id = $r.id; needle = $needle }
  }
  "withheld quotations that an open source also prints, not counted: $alsoOpen"
  $leaks = 0
  foreach ($t in $texts) { foreach ($n in $needles) { if ($t.text.Contains($n.needle)) { $leaks++; if ($leaks -le 15) { $problems.Add("withheld quotation of $($n.id) appears in $($t.rel)") } } } }
  "withheld quotations looked for: $(@($needles).Count) (the first 80 characters of each, in $(@($texts).Count) text files); found: $leaks"
} else { "withheld quotations: NOT CHECKED (the working tables are not on this machine)" }

# --- 2b. wording copied from anywhere in a withheld source, in anything published
# Every published text file is compared with the full texts of the withheld sources
# (scripts\Verbatim.cs). Words that an open source prints as well are let through.
# In docs\ a shared run of 60 characters is a problem; elsewhere (working notes that quote a
# sentence with its citation) the limit is 200, and shorter runs are listed for information.
$srcPath = Join-Path $root 'data\sources.csv'; $textDir = Join-Path $root 'text'
if (Test-Path $textDir) {
  Add-Type -Path (Join-Path $PSScriptRoot 'Verbatim.cs')
  $policy = @{}; Import-Csv (Join-Path $root 'data\public_quote_policy.csv') -Encoding UTF8 | ForEach-Object { $policy[$_.source] = $_.quote_public }
  $withheldFiles = @(); $openFiles = @()
  foreach ($s in (Import-Csv $srcPath -Encoding UTF8)) {
    if (-not $s.text_file) { continue }
    $file = Join-Path $textDir $s.text_file; if (-not (Test-Path $file -PathType Leaf)) { $problems.Add("text of '$($s.source)' not found: cannot check against it"); continue }
    if ($policy[$s.source] -eq 'yes') { $openFiles += $file } else { $withheldFiles += $file }
  }
  $withheldIx = [Verbatim]::BuildFromFiles([string[]]$withheldFiles, 40); $openIx = [Verbatim]::TextsFromFiles([string[]]$openFiles)
  # A citation is not an extract. Let through the wording of the list of sources, and of the
  # SOURCE line that this project puts on top of each text file.
  foreach ($s in (Import-Csv $srcPath -Encoding UTF8)) { $openIx.Texts.Add([Verbatim]::Squash($s.citation)) }
  foreach ($f in $withheldFiles) { foreach ($l in ([IO.File]::ReadAllLines($f) | Select-Object -First 3)) { if ($l -like 'SOURCE:*') { $openIx.Texts.Add([Verbatim]::Squash($l)) } } }
  "copied wording: comparing $(@($texts).Count) files with the texts of $($withheldFiles.Count) withheld sources"
  foreach ($t in $texts) {
    if ($t.text.Length -gt 3MB) { continue }
    $sq = [Verbatim]::Squash($t.text); $runs = [Verbatim]::Runs($withheldIx, $openIx, $sq, 60); if ($runs.Count -eq 0) { continue }
    $longest = $runs | Sort-Object { $_[1] } -Descending | Select-Object -First 1
    $limit = 200; if ($t.rel -like 'docs/*') { $limit = 60 }
    $over = @($runs | Where-Object { $_[1] -ge $limit }).Count
    "  $($t.rel): $($runs.Count) run(s) of 60 or more, longest $($longest[1]): '$($sq.Substring($longest[0], [Math]::Min(48, $longest[1])))...'"
    if ($over) { $problems.Add("$($t.rel): $over passage(s) of $limit characters or more copied from a withheld source") }
  }
} else { "copied wording: NOT CHECKED (the source texts are not on this machine)" }

# --- 3. personal details
$mail = [regex]'[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+'
$path = [regex]'(?i)[A-Z]:[\\/]+Users[\\/]+[^\\/\s"''<>]+'
$found = 0
foreach ($t in $texts) {
  foreach ($m in $mail.Matches($t.text)) { $found++; if ($found -le 10) { $problems.Add("e-mail address in $($t.rel): $($m.Value)") } }
  foreach ($m in $path.Matches($t.text)) { $found++; if ($found -le 10) { $problems.Add("user folder path in $($t.rel): $($m.Value)") } }
}
"personal details (e-mail addresses, user folder paths): $found"

# --- 4. the final product
foreach ($need in 'docs/index.html', 'docs/report.md', 'docs/report.pdf', 'docs/report.html', 'docs/evidence_public.csv', 'docs/searched_areas_public.csv', 'docs/sources.csv', 'docs/.nojekyll', 'README.md', 'LICENSE', 'results/ranked_sites.csv', 'results/site_ranks_by_variation.csv', 'results/top10_site_searches.csv') {
  if (-not ($kept | Where-Object { $_.rel -eq $need })) { $problems.Add("missing: $need") }
}
foreach ($t in $texts) {
  if ($t.rel -notlike 'docs/*.html') { continue }
  foreach ($m in [regex]::Matches($t.text, '(?i)<(script|img|iframe|source)[^>]+src\s*=\s*["'']?(https?:)?//[^"''\s>]+|<link[^>]+href\s*=\s*["'']?(https?:)?//[^"''\s>]+|@import\s+(url\()?["'']?(https?:)?//|url\(\s*["'']?(https?:)?//[^)]+')) {
    $problems.Add("$($t.rel) loads something from outside: $($m.Value.Substring(0, [Math]::Min(90, $m.Value.Length)))")
  }
}

# --- 5. the working notes stay out; the public pages do not point at them; the licence
$notesIn = @($kept | Where-Object { $_.rel -like 'notes/*' }).Count
if ($notesIn) { $problems.Add("$notesIn file(s) of notes/ would be published: the owner keeps the notes out (.gitignore must hold /notes/)") }
$pointers = 0
foreach ($t in $texts) {
  $rx = $null
  if ($t.rel -like 'docs/*') { $rx = '(?i)notes[/\\]|ranked_zones\.md|stress_test\.md|progress\.md|todo\.md' }
  elseif ($t.rel -eq 'README.md') { $rx = '\]\(notes/' }
  if (-not $rx) { continue }
  $m = [regex]::Matches($t.text, $rx); if ($m.Count) { $pointers += $m.Count; $problems.Add("$($t.rel) points at the unpublished notes $($m.Count) time(s), first: '$($m[0].Value)'") }
}
"working notes: $notesIn would be published; pointers to them in README.md and docs/: $pointers"
$lic = $texts | Where-Object { $_.rel -eq 'LICENSE' }; $readme = $texts | Where-Object { $_.rel -eq 'README.md' }
if ($lic -and $readme) {
  $isCcBy4 = $lic.text.StartsWith('Attribution 4.0 International') -and $lic.text.Contains('Creative Commons Attribution 4.0 International Public License') -and -not $lic.text.Contains('NonCommercial') -and -not $lic.text.Contains('ShareAlike')
  if (-not $isCcBy4) { $problems.Add('LICENSE is not the text of CC BY 4.0') }
  if ($readme.text -notmatch 'CC BY 4\.0' -or $readme.text -notmatch '\]\(LICENSE\)') { $problems.Add('README.md does not name CC BY 4.0 and link to LICENSE') }
  "licence: CC BY 4.0 text in LICENSE: $isCcBy4"
}

# --- 6. the ranked sites: the README table is the head of results\ranked_sites.csv, and every position is in it
$rs = Join-Path $root 'results\ranked_sites.csv'
if (Test-Path $rs) {
  $sites = @(Import-Csv $rs -Encoding UTF8); $ranked = @($sites | Where-Object status -eq 'scored'); $readmeText = [IO.File]::ReadAllText((Join-Path $root 'README.md'))
  $a = $readmeText.IndexOf('<!-- top20:start -->'); $b = $readmeText.IndexOf('<!-- top20:end -->')
  if ($a -lt 0 -or $b -lt $a) { $problems.Add('README.md has no top 20 table (markers missing): run scripts\build_ranked_sites.ps1') }
  else {
    $tab = @($readmeText.Substring($a, $b - $a) -split "`r?`n" | Where-Object { $_ -match '^\| \d+ \|' }); $bad = 0
    foreach ($line in $tab) { $c = @($line.Trim('|').Split('|') | ForEach-Object { $_.Trim() }); if (-not ($ranked | Where-Object { $_.rank -eq $c[0] -and $_.latitude -eq $c[2] -and $_.longitude -eq $c[3] -and $_.zone -eq $c[4] })) { $bad++ } }
    if ($tab.Count -ne 20) { $problems.Add("README.md: the top 20 table has $($tab.Count) lines") }; if ($bad) { $problems.Add("README.md: $bad line(s) of the top 20 table do not match results\ranked_sites.csv: run scripts\build_ranked_sites.ps1") }
    "ranked sites: $($sites.Count) positions, $($ranked.Count) ranked; README table: $($tab.Count) lines, $bad not matching the list"
  }
  # the two blocks about the ten best entries: one line for each entry of rank 10 or better, with its own coordinates and zone
  $ten = @($ranked | Where-Object { [int]$_.rank -le 10 })
  foreach ($blk in 'distance10', 'searches10') {
    $a = $readmeText.IndexOf("<!-- ${blk}:start -->"); $b = $readmeText.IndexOf("<!-- ${blk}:end -->")
    if ($a -lt 0 -or $b -lt $a) { $problems.Add("README.md has no $blk block (markers missing): run scripts\build_ranked_sites.ps1"); continue }
    $body = $readmeText.Substring($a, $b - $a); $first = @(); $inFirst = $false
    foreach ($line in ($body -split "`r?`n")) { if ($line -match '^\| Rank \|') { $inFirst = $true; continue }; if ($inFirst -and $line -match '^\| \d+ \|') { $first += $line } elseif ($inFirst -and $line -notmatch '^\|') { break } }
    $bad = 0; foreach ($line in $first) { $c = @($line.Trim('|').Split('|') | ForEach-Object { $_.Trim() }); if (-not ($ten | Where-Object { $_.rank -eq $c[0] -and $_.name -eq $c[1] })) { $bad++ } }
    if ($first.Count -ne $ten.Count -or $bad) { $problems.Add("README.md: the $blk block has $($first.Count) lines for $($ten.Count) entries of rank 10 or better, $bad not matching results\ranked_sites.csv: run scripts\build_ranked_sites.ps1") }
    "README block ${blk}: $($first.Count) lines for $($ten.Count) entries of rank 10 or better, $bad not matching the list"
  }
  $ts = Join-Path $root 'results\top10_site_searches.csv'
  if (Test-Path $ts) { $tsr = @(Import-Csv $ts -Encoding UTF8); $pubIds = @{}; Import-Csv (Join-Path $root 'docs\searched_areas_public.csv') -Encoding UTF8 | ForEach-Object { $pubIds[$_.id] = $_ }
    $bad = @($tsr | Where-Object { -not $pubIds.ContainsKey($_.search_row) -or $pubIds[$_.search_row].source -ne $_.source -or $pubIds[$_.search_row].page -ne $_.page -or -not $_.source -or -not $_.page }).Count
    $strange = @($tsr | Where-Object { ($ten | ForEach-Object { $_.site_id }) -notcontains $_.site_id }).Count
    if ($bad) { $problems.Add("results\top10_site_searches.csv: $bad line(s) whose record, source or page is not as in docs\searched_areas_public.csv (CLAUDE.md rule 4)") }
    if ($strange) { $problems.Add("results\top10_site_searches.csv: $strange line(s) for a site that is not of rank 10 or better: run scripts\build_ranked_sites.ps1") }
    "search record of the ten best: $($tsr.Count) lines, $bad without a matching record, source and page" }
  $noBasis = @($sites | Where-Object { -not $_.position_basis -or -not $_.latitude }).Count; if ($noBasis) { $problems.Add("results\ranked_sites.csv: $noBasis position(s) without coordinates or without the basis of the position (CLAUDE.md rule 5)") }
}

if ($problems.Count) { ''; "PROBLEMS ($($problems.Count)):"; $problems | ForEach-Object { "  $_" }; exit 1 }
''; 'All checks passed. Nothing has been pushed: this script only reads.'
