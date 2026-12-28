# Converts everything in raw/ to clean UTF-8 text in text/.
# Usage: powershell -File scripts\convert_to_text.ps1 [-Only <part of an archive.org book's folder name>]
#
# Converters:
#   Convert-Gutenberg  - strips the Project Gutenberg licence header/footer. Line breaks kept.
#   Convert-IaHocr     - archive.org hOCR search text split into scan leaves.
#   Convert-DjvuXml    - same, for items that only have the older _djvu.xml OCR.
#   Convert-Jats       - PubMed Central JATS XML to plain text.
# PDF-only sources (Hobson report) are converted separately by convert_pdf_with_word.ps1.
# Re-running this script rewrites text/ but keeps every line number, so the "text L<n>"
# anchors in data/evidence.csv stay valid.
#
# Page markers in OCR'd books. Each scan leaf starts with one of:
#   [[p. 253 | leaf 18]]            printed number read from this page's own running head/foot
#   [[p. 253 inferred | leaf 18]]   number not legible here; the numbered pages on both sides
#                                   agree on the leaf-to-page offset, so it follows from them
#   [[p. unnumbered | leaf 18]]     front matter, plate, blank, or cannot be determined
# archive.org's own page_numbers.json was tested and rejected: it is wrong for several of
# these volumes (e.g. it calls printed p. 147 of the 1855 Admiralty papers "2").
param([string]$Root = (Split-Path -Parent $PSScriptRoot), [string]$OutDir = '', [string]$Only = '')

$raw = Join-Path $Root 'raw'
$text = if ($OutDir) { $OutDir } else { Join-Path $Root 'text' }
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Write-Lines([string]$path, $lines, [string]$extra = '') {
    [System.IO.File]::WriteAllText($path, (($lines -join "`n") + "`n"), $utf8)
    "{0,10:N0} bytes {1,7:N0} lines  {2}  {3}" -f (Get-Item $path).Length, @($lines).Count, (Split-Path $path -Leaf), $extra
}

function Expand-Gz([string]$path) {
    $in = [System.IO.File]::OpenRead($path)
    $gz = New-Object System.IO.Compression.GZipStream($in, [System.IO.Compression.CompressionMode]::Decompress)
    $ms = New-Object System.IO.MemoryStream
    $gz.CopyTo($ms); $gz.Close(); $in.Close()
    return [System.Text.Encoding]::UTF8.GetString($ms.ToArray())
}

function Convert-Gutenberg([string]$src, [string]$dst, [string]$headerNote) {
    $l = [System.IO.File]::ReadAllLines($src, [System.Text.Encoding]::UTF8)
    $start = -1; $end = $l.Count
    for ($i = 0; $i -lt $l.Count; $i++) {
        if ($start -lt 0 -and $l[$i] -match '^\*\*\* ?START OF') { $start = $i }
        if ($l[$i] -match '^\*\*\* ?END OF') { $end = $i; break }
    }
    $body = $l[($start + 1)..($end - 1)] | ForEach-Object { $_.TrimEnd() }
    $first = 0; while ($first -lt $body.Count -and $body[$first] -eq '') { $first++ }
    $out = @($headerNote, '') + $body[$first..($body.Count - 1)]
    Write-Lines $dst $out
}

# Rejoins words the printer hyphenated across a line break ("Com- missioners" -> "Commissioners").
# If either half already contains a hyphen it is a hyphenated name or compound, so the hyphen
# is kept and only the space goes ("In-nook- poo-zhe-jook" -> "In-nook-poo-zhe-jook").
# Known cost: a true compound split at a line end ("snow- house") becomes "snowhouse".
$script:hyRe = New-Object System.Text.RegularExpressions.Regex('(\S*\p{Ll})- (\p{Ll}\S*)')
function Join-Hyphens([string]$t) {
    return $script:hyRe.Replace($t, [System.Text.RegularExpressions.MatchEvaluator] {
            param($m)
            $a = $m.Groups[1].Value; $b = $m.Groups[2].Value
            if ($a.Contains('-') -or $b.Contains('-')) { return "$a-$b" }
            if ($b -match '^(and|or|und|oder)\b') { return $m.Value }
            return "$a$b"
        })
}

# Candidate printed page numbers for one leaf: standalone numbers at either end of the
# first two lines (running head) or in a short last line (number at the foot).
function Get-PageCandidates($paras) {
    $c = New-Object System.Collections.Generic.HashSet[int]
    if ($paras.Count -eq 0) { return , $c }
    $probe = New-Object System.Collections.Generic.List[string]
    for ($k = 0; $k -lt [Math]::Min(2, $paras.Count); $k++) {
        $s = $paras[$k]
        $probe.Add($s.Substring(0, [Math]::Min(14, $s.Length)))
        if ($s.Length -le 110) { $probe.Add($s.Substring([Math]::Max(0, $s.Length - 14))) }
    }
    $last = $paras[$paras.Count - 1]
    if ($last.Length -le 14) { $probe.Add($last) }
    foreach ($s in $probe) {
        foreach ($m in [regex]::Matches($s, '(?<![\d.,:/-])(\d{1,4})(?![\d,:/-])')) {
            $v = [int]$m.Groups[1].Value
            if ($v -ge 1 -and $v -le 1500) { [void]$c.Add($v) }
        }
    }
    return , $c
}

# $pages: list of paragraph lists, index = leaf number. Returns one marker string per leaf.
# Every (leaf, candidate number) pair is a node. The printed pagination is the longest chain
# of nodes in which the page number rises with the leaf and never rises faster than the leaf
# count (plates and blanks make it rise slower). Misreads such as "35" for "135" cannot join
# that chain, so they are dropped and the page is then inferred from its neighbours.
function Get-PageLabels($pages) {
    $n = $pages.Count
    $nl = New-Object System.Collections.Generic.List[int]
    $nc = New-Object System.Collections.Generic.List[int]
    for ($i = 0; $i -lt $n; $i++) { foreach ($c in (Get-PageCandidates $pages[$i])) { $nl.Add($i); $nc.Add($c) } }
    $leafA = $nl.ToArray(); $candA = $nc.ToArray(); $m = $leafA.Length
    $best = New-Object 'int[]' $m; $prev = New-Object 'int[]' $m
    $slack = 2      # tolerates a leaf or two missing from the scan
    $top = -1; $topLen = 0
    for ($k = 0; $k -lt $m; $k++) {
        $bk = 1; $pk = -1; $lk = $leafA[$k]; $ck = $candA[$k]
        for ($j = $k - 1; $j -ge 0; $j--) {
            if ($best[$j] -lt $bk) { continue }
            $dl = $lk - $leafA[$j]; if ($dl -le 0) { continue }
            $dp = $ck - $candA[$j]
            if ($dp -gt 0 -and $dp -le $dl + $slack) { $bk = $best[$j] + 1; $pk = $j }
        }
        $best[$k] = $bk; $prev[$k] = $pk
        if ($bk -gt $topLen) { $topLen = $bk; $top = $k }
    }
    $page = New-Object 'int[]' $n      # 0 = not read
    $k = $top
    while ($k -ge 0) { $page[$leafA[$k]] = $candA[$k]; $k = $prev[$k] }
    $labels = New-Object 'string[]' $n
    $stats = @{ confirmed = 0; inferred = 0; unnumbered = 0 }
    for ($i = 0; $i -lt $n; $i++) {
        if ($page[$i] -gt 0) { $labels[$i] = "[[p. $($page[$i]) | leaf $i]]"; $stats.confirmed++; continue }
        $pj = -1; $qj = -1
        for ($j = $i - 1; $j -ge 0; $j--) { if ($page[$j] -gt 0) { $pj = $j; break } }
        for ($j = $i + 1; $j -lt $n; $j++) { if ($page[$j] -gt 0) { $qj = $j; break } }
        if ($pj -ge 0 -and $qj -ge 0 -and ($page[$pj] - $pj) -eq ($page[$qj] - $qj)) {
            $labels[$i] = "[[p. $($i + $page[$pj] - $pj) inferred | leaf $i]]"; $stats.inferred++
        } else { $labels[$i] = "[[p. unnumbered | leaf $i]]"; $stats.unnumbered++ }
    }
    $script:lastStats = "pages: $($stats.confirmed) read, $($stats.inferred) inferred, $($stats.unnumbered) unnumbered"
    return $labels
}

function Write-Pages([string]$dst, [string]$headerNote, $pages) {
    $labels = Get-PageLabels $pages
    $out = New-Object System.Collections.Generic.List[string]
    $out.Add($headerNote); $out.Add('')
    for ($i = 0; $i -lt $pages.Count; $i++) {
        $out.Add($labels[$i])
        if ($pages[$i].Count -gt 0) { $out.AddRange([string[]]$pages[$i]) }
        $out.Add('')
    }
    Write-Lines $dst $out $script:lastStats
}

function Convert-IaHocr([string]$dir, [string]$id, [string]$dst, [string]$headerNote) {
    $st = Expand-Gz (Join-Path $dir "${id}_hocr_searchtext.txt.gz")
    $idx = (Expand-Gz (Join-Path $dir "${id}_hocr_pageindex.json.gz")) | ConvertFrom-Json
    $pages = New-Object System.Collections.Generic.List[object]
    for ($i = 0; $i -lt $idx.Count; $i++) {
        $a = [int]$idx[$i][0]; $b = [int]$idx[$i][1]
        $paras = New-Object System.Collections.Generic.List[string]
        if ($b -gt $a) {
            foreach ($para in ($st.Substring($a, $b - $a) -split "`r?`n")) {
                $p = Join-Hyphens (($para -replace '\s+', ' ').Trim())
                if ($p -eq '') { continue }
                # a paragraph the OCR cut at a hyphenated line end: glue it to the next one
                if ($paras.Count -gt 0 -and $paras[$paras.Count - 1] -cmatch '[a-z]-$' -and $p -cmatch '^[a-z]') {
                    $paras[$paras.Count - 1] = Join-Hyphens ($paras[$paras.Count - 1] + ' ' + $p)
                } else { $paras.Add($p) }
            }
        }
        $pages.Add($paras)
    }
    Write-Pages $dst $headerNote $pages
}

# $leafBase: number of the first leaf in the file (djvu.xml has no leaf 0 when it was dropped)
function Convert-DjvuXml([string]$src, [string]$dst, [string]$headerNote, [int]$leafBase = 1) {
    $settings = New-Object System.Xml.XmlReaderSettings
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Ignore
    $settings.XmlResolver = $null
    $r = [System.Xml.XmlReader]::Create($src, $settings)
    $pages = New-Object System.Collections.Generic.List[object]
    for ($k = 0; $k -lt $leafBase; $k++) { $pages.Add((New-Object System.Collections.Generic.List[string])) }
    $cur = $null; $line = New-Object System.Text.StringBuilder; $para = New-Object System.Text.StringBuilder
    while ($r.Read()) {
        if ($r.NodeType -eq [System.Xml.XmlNodeType]::Element) {
            if ($r.Name -eq 'OBJECT') { $cur = New-Object System.Collections.Generic.List[string]; $pages.Add($cur) }
            elseif ($r.Name -eq 'WORD') { $w = $r.ReadElementContentAsString().Trim(); if ($w -ne '') { [void]$line.Append($w).Append(' ') } }
        } elseif ($r.NodeType -eq [System.Xml.XmlNodeType]::EndElement) {
            if ($r.Name -eq 'LINE') { [void]$para.Append($line.ToString()); [void]$line.Clear() }
            elseif ($r.Name -eq 'PARAGRAPH') {
                $p = Join-Hyphens (($para.ToString() -replace '\s+', ' ').Trim())
                if ($p -ne '') { $cur.Add($p) }
                [void]$para.Clear()
            }
        }
    }
    $r.Close()
    Write-Pages $dst $headerNote $pages
}

function Convert-Jats([string]$src, [string]$dst, [string]$headerNote) {
    $settings = New-Object System.Xml.XmlReaderSettings
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Ignore
    $settings.XmlResolver = $null
    $doc = New-Object System.Xml.XmlDocument
    $doc.PreserveWhitespace = $true
    $rd = [System.Xml.XmlReader]::Create($src, $settings)
    $doc.Load($rd); $rd.Close()
    $out = New-Object System.Collections.Generic.List[string]
    $out.Add($headerNote); $out.Add('')
    function Flat($node) { if ($null -eq $node) { return '' }; return (($node.InnerText -replace '\s+', ' ').Trim()) }
    $art = $doc.SelectSingleNode('//article')
    $out.Add('TITLE: ' + (Flat $art.SelectSingleNode('front//article-title')))
    $auth = @($art.SelectNodes('front//contrib[@contrib-type="author"]') | ForEach-Object { (Flat $_.SelectSingleNode('.//given-names')) + ' ' + (Flat $_.SelectSingleNode('.//surname')) })
    $out.Add('AUTHORS: ' + ($auth -join '; '))
    $out.Add('JOURNAL: ' + (Flat $art.SelectSingleNode('front//journal-title')))
    foreach ($id in $art.SelectNodes('front/article-meta/article-id')) { $out.Add(('ID {0}: {1}' -f $id.GetAttribute('pub-id-type'), (Flat $id))) }
    $out.Add('')
    function Render($node, [int]$depth) {
        foreach ($c in $node.ChildNodes) {
            if ($c.NodeType -ne [System.Xml.XmlNodeType]::Element) { continue }
            switch ($c.Name) {
                'title' { $t = Flat $c; if ($t) { $out.Add(''); $out.Add(('#' * [Math]::Max(1, $depth)) + ' ' + $t); $out.Add('') } }
                'label' { }
                'p' { $t = Flat $c; if ($t) { $out.Add($t); $out.Add('') } }
                'disp-quote' { foreach ($q in $c.SelectNodes('.//p')) { $t = Flat $q; if ($t) { $out.Add('    > ' + $t); $out.Add('') } } }
                'fig' { $out.Add('[FIGURE ' + (Flat $c.SelectSingleNode('label')) + '] ' + (Flat $c.SelectSingleNode('caption'))); $out.Add('') }
                'table-wrap' {
                    $out.Add('[TABLE ' + (Flat $c.SelectSingleNode('label')) + '] ' + (Flat $c.SelectSingleNode('caption')))
                    foreach ($tr in $c.SelectNodes('.//tr')) { $cells = @($tr.SelectNodes('th|td') | ForEach-Object { Flat $_ }); $out.Add('  | ' + ($cells -join ' | ')) }
                    $out.Add('')
                }
                'list' { foreach ($li in $c.SelectNodes('list-item')) { $out.Add('  - ' + (Flat $li)) }; $out.Add('') }
                'ref-list' {
                    $out.Add(''); $out.Add('# References'); $out.Add('')
                    foreach ($ref in $c.SelectNodes('.//ref')) { $out.Add('  - ' + (Flat $ref)) }
                }
                'fn-group' { foreach ($fn in $c.SelectNodes('.//fn')) { $out.Add('  [note] ' + (Flat $fn)) }; $out.Add('') }
                default { Render $c ($depth + 1) }
            }
        }
    }
    $abs = $art.SelectSingleNode('front//abstract')
    if ($abs) { $out.Add('# Abstract'); $out.Add(''); Render $abs 1 }
    $body = $art.SelectSingleNode('body'); if ($body) { Render $body 0 }
    $back = $art.SelectSingleNode('back'); if ($back) { Render $back 0 }
    Write-Lines $dst $out
}

# ---------------------------------------------------------------------------------------

if (-not $Only) {
$gNote = 'SOURCE: {0}. Project Gutenberg ebook #{1}, licence header and footer removed. No printed page numbers survive in this edition; cite by chapter and line number of this file.'
Convert-Gutenberg (Join-Path $raw 'mcclintock_voyage_of_the_fox_1859\pg37669.txt') (Join-Path $text 'mcclintock_voyage_of_the_fox_1859.txt') ($gNote -f "M'Clintock, The Voyage of the 'Fox' in the Arctic Seas (1859; Gutenberg title 'In the Arctic Seas')", 37669)
Convert-Gutenberg (Join-Path $raw 'gilder_schwatkas_search_1881\pg6594.txt') (Join-Path $text 'gilder_schwatkas_search_1881.txt') ($gNote -f "Gilder, Schwatka's Search: Sledging in the Arctic in Quest of the Franklin Records (1881)", 6594)

}

$iNote = 'SOURCE: {0}. archive.org item {1}, machine OCR (uncorrected). A marker precedes each scan leaf: [[p. N | leaf M]] = printed page number read from the running head; "inferred" = taken from the numbered pages on both sides; "unnumbered" = front matter, plate or blank. One paragraph per line; words hyphenated across line ends are rejoined.'
$ia = @(
    @('nourse_hall_second_arctic_expedition_1879', 'narrativeofsecon00hall', 'nourse_hall_second_arctic_expedition_1879.txt', 'Nourse (ed.), Narrative of the Second Arctic Expedition made by Charles F. Hall (1879)'),
    @('hall_arctic_researches_1865', 'arcticresearches00hall', 'hall_arctic_researches_1865.txt', 'Hall, Arctic Researches and Life Among the Esquimaux (1865)'),
    @('rae_melancholy_fate_1854', 'melancholyfateof00raej', 'rae_melancholy_fate_1854.txt', "The Melancholy Fate of Sir John Franklin and his Party, as disclosed in Dr. Rae's Report (1854)"),
    @('admiralty_further_papers_1855', 'furtherpapersrel00grea', 'admiralty_further_papers_1855.txt', 'Great Britain, Admiralty, Further Papers relative to the Recent Arctic Expeditions in search of Sir John Franklin (1855)'),
    @('klutschak_als_eskimo_1881_german', '11630511bsb', 'klutschak_als_eskimo_1881_german.txt', 'Klutschak, Als Eskimo unter den Eskimos (1881), German original'),
    @('amundsen_north_west_passage_1908', 'roaldamundsensth01amun', 'amundsen_north_west_passage_1908_vol1.txt', 'Amundsen, The North West Passage, vol. 1 (1908)'),
    @('amundsen_north_west_passage_1908', 'roaldamundsensth02amun', 'amundsen_north_west_passage_1908_vol2.txt', 'Amundsen, The North West Passage, vol. 2 (1908)'),
    @('rasmussen_across_arctic_america_1927', 'acrossarcticamer006641mbp', 'rasmussen_across_arctic_america_1927.txt', 'Rasmussen, Across Arctic America (1927)'),
    @('burwash_canadas_western_arctic_1931', '31761119728962', 'burwash_canadas_western_arctic_1931.txt', "Burwash, Canada's Western Arctic: Report on Investigations in 1925-26, 1928-29, and 1930 (1931)"),
    @('rasmussen_netsilik_eskimos_1931', 'netsilikeskimoss00rasm', 'rasmussen_netsilik_eskimos_1931.txt', 'Rasmussen, The Netsilik Eskimos: Social Life and Spiritual Culture, Report of the Fifth Thule Expedition vol. VIII, nos. 1-2 (1931)')
)
foreach ($s in $ia) { if ($Only -and $s[0] -notlike "*$Only*") { continue }; Convert-IaHocr (Join-Path $raw $s[0]) $s[1] (Join-Path $text $s[2]) ($iNote -f $s[3], $s[1]) }

if ($Only) { return }

$jx = Join-Path $raw 'schwatka_ags_chickering_hall_1880\196528_djvu.xml'
if (Test-Path $jx) {
    Convert-DjvuXml $jx (Join-Path $text 'schwatka_ags_chickering_hall_1880.txt') ($iNote -f 'Arctic Meeting at Chickering Hall, October 28th, 1880 (reception of Lieut. Schwatka and his associates), Journal of the American Geographical Society of New York vol. 12 (1880) pp. 237-296', 'jstor-196528') 1
}

$px = Join-Path $raw 'polar_record_franklins_cemented_tomb_2023\PMC11233116_fulltext.xml'
if (Test-Path $px) {
    Convert-Jats $px (Join-Path $text 'taichman_franklins_cemented_tomb_2024.txt') "SOURCE: Taichman, Franklin's 'Cemented Tomb': The Jamme Report of 1928 Revisited, Polar Record 60 (2024) e6, doi:10.1017/S0032247423000347. Text from the PubMed Central author manuscript (PMC11233116), CC BY 4.0. This is the accepted manuscript: it has no journal page numbers, so cite by section heading and line number of this file."
}
