# Builds the report from Markdown: a web page, and a paged PDF made by Microsoft Word.
#
#   powershell -ExecutionPolicy Bypass -File scripts\build_report.ps1
#   powershell -ExecutionPolicy Bypass -File scripts\build_report.ps1 -Source docs\report.md -MaxPages 10 -Paper A4 -KeepDocx
#
#   -Source    the Markdown file (default docs\report.md), UTF-8. The outputs go next to it, with
#              the same name: report.html (web version, one self-contained file with the pictures
#              inside it) and report.pdf.
#   -MaxPages  page limit for the PDF (default 10).
#   -Paper     A4 or Letter (default: A4 where the Windows region is metric, otherwise Letter).
#   -KeepDocx  also save report.docx.
#   -BaseUrl   optional: web address that relative links are resolved against in the PDF.
#              Without it a relative link such as [map](index.html) is plain text in the PDF,
#              because Word would turn it into a path on this machine. The web version keeps it.
#   -Scratch   optional: folder for the working files (kept). Default: a temporary folder
#              that is removed at the end.
#   -Trace     print the time of each step in Word (to see where a slow run spends its time).
#
# It prints the page count, the page on which each # and ## heading starts, and two checks:
#   CHECK page limit        fails when the PDF has more pages than -MaxPages
#   CHECK one-page summary  fails when the text before the first <!-- pagebreak --> runs past page 1
# Exit code: 0 = built and both checks passed; 1 = built, but a check failed;
# 2 = not built properly (no source, Word failed, PDF locked by a viewer, picture missing).
#
# Markdown that is understood (nothing else is):
#   # ## ###            headings
#   text                paragraphs; consecutive lines join; <br> makes a line break
#   - item              bullet list;   1. item   numbered list; one level of nesting (indent the
#                       nested items by two or three spaces); continuation lines join the item.
#                       A paragraph that begins with a number and a full stop is read as a list
#                       item, as in all Markdown: write 1847\. to prevent it.
#   | a | b |           pipe table: header row, then a |---|---| rule, then the rows. Cells may
#                       hold inline markup. |:--|, |:-:| and |--:| align a column. \| is a bar.
#   **bold** *italic* `code` [text](url)      (_underscores_ are not markup, so file_names are safe)
#   ![alt](path)        picture, on its own line; a PNG, JPEG or GIF file, path relative to the
#                       Markdown file. A width hint may follow: ![alt](path){width=60%} (percent
#                       of the text column, in both versions). No hint: the full column, or the
#                       picture's own size if that is smaller. In the PDF a picture is never
#                       taller than the page. If the next line starts with *Figure it is the
#                       caption. Picture and caption are centred and kept on one page.
#   ---                 horizontal rule
#   > text              block quote
#   <!-- pagebreak -->  on its own line: new page in the PDF, nothing in the web version.
#   <!-- anything -->   other comment lines are left out.
#   & < >               are escaped, so HTML written in the Markdown shows as text.
#
# The PDF: page as -Paper, margins 2 cm, body Cambria 10.5 pt, headings Calibri bold, tables
# Calibri 9 pt with thin borders and a header row that repeats, "Page X of Y" in the footer,
# headings as PDF bookmarks, title from the first # heading, no author.
#
# Needs Microsoft Word (driven through COM; the script starts its own hidden Word and closes
# only that one). PowerShell 5.1. This file is ASCII only.
param(
    [string]$Source,
    [int]$MaxPages = 10,
    [ValidateSet('A4', 'Letter')][string]$Paper,
    [switch]$KeepDocx,
    [string]$BaseUrl,
    [string]$Scratch,
    [switch]$Trace
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Off

# ---------------------------------------------------------------------------------------------
# Settings for the PDF
# ---------------------------------------------------------------------------------------------
$BodyFont = 'Cambria'      # on every Windows machine since Vista
$HeadFont = 'Calibri'
$TableFont = 'Calibri'
$CodeFont = 'Consolas'
$BodyPt = 10.5
$TablePt = 9
$LinePct = 115             # line spacing of body text, percent of single
$MarginCm = 2.0
$HeadColor = '#1F2A44'
$RuleGray = 0xA6A6A6       # Word colours are BGR; a grey is the same either way
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

$script:Warnings = New-Object System.Collections.ArrayList
$script:Problems = New-Object System.Collections.ArrayList
function Add-Warning([string]$m) { [void]$script:Warnings.Add($m) }
function Add-Problem([string]$m) { [void]$script:Problems.Add($m) }
$script:T0 = Get-Date
function Write-Step([string]$m) { if ($Trace) { Write-Host ('  [{0,6:N1} s] {1}' -f ((Get-Date) - $script:T0).TotalSeconds, $m) } }

# ---------------------------------------------------------------------------------------------
# Markdown -> blocks
# ---------------------------------------------------------------------------------------------
$rxPageBreak = '^\s*<!--\s*pagebreak\s*-->\s*$'
$rxHeading = '^\s{0,3}(#{1,6})\s+(.+?)\s*#*\s*$'
$rxHr = '^\s{0,3}(?:-{3,}|\*{3,}|_{3,})\s*$'
$rxImage = '^\s*!\[([^\]]*)\]\(\s*(\S+?)(?:\s+"[^"]*")?\s*\)\s*(?:\{([^}]*)\})?\s*$'
$rxItem = '^(\s*)([-*+]|\d{1,9}[.)])\s+(\S.*)$'
$rxQuote = '^\s{0,3}>\s?(.*)$'
$rxTableRule = '^\s*\|?\s*:?-+:?\s*(?:\|\s*:?-+:?\s*)*\|?\s*$'

function Get-Indent([string]$line) {
    $n = 0
    foreach ($ch in $line.ToCharArray()) {
        if ($ch -eq ' ') { $n++ } elseif ($ch -eq "`t") { $n += 4 } else { break }
    }
    return $n
}

function Test-TableStart($lines, [int]$i) {
    if (-not $lines[$i].Contains('|')) { return $false }
    if ($i + 1 -ge $lines.Count) { return $false }
    $next = $lines[$i + 1]
    return ($next.Contains('|') -and $next -match $rxTableRule)
}

# True when line $i starts something that is not a paragraph (so a paragraph ends before it).
function Test-BlockStart($lines, [int]$i) {
    $l = $lines[$i]
    if ($l -match '^\s*<!--') { return $true }
    if ($l -match $rxHeading) { return $true }
    if ($l -match $rxHr) { return $true }
    if ($l -match $rxImage) { return $true }
    if ($l -match $rxQuote) { return $true }
    if ($l -match '^\s{0,3}[-*+]\s+\S') { return $true }
    if ($l -match '^\s{0,3}1[.)]\s+\S') { return $true }
    if (Test-TableStart $lines $i) { return $true }
    return $false
}

# Splits a table row into cells. A bar inside `code` or written \| does not split.
function Split-TableRow([string]$line) {
    $s = $line.Trim()
    $cells = New-Object System.Collections.Generic.List[string]
    $sb = New-Object System.Text.StringBuilder
    $inCode = $false
    $lastWasBar = $false
    for ($k = 0; $k -lt $s.Length; $k++) {
        $c = $s[$k]
        $lastWasBar = $false
        if ($c -eq '\' -and $k + 1 -lt $s.Length -and $s[$k + 1] -eq '|') {
            if ($inCode) { [void]$sb.Append('|') } else { [void]$sb.Append('\|') }
            $k++
            continue
        }
        if ($c -eq '`') { $inCode = -not $inCode }
        if ($c -eq '|' -and -not $inCode) {
            $cells.Add($sb.ToString().Trim())
            [void]$sb.Clear()
            $lastWasBar = $true
            continue
        }
        [void]$sb.Append($c)
    }
    if (-not $lastWasBar) { $cells.Add($sb.ToString().Trim()) }
    if ($s.StartsWith('|') -and $cells.Count -gt 0) { $cells.RemoveAt(0) }
    return , $cells.ToArray()
}

function ConvertFrom-Markdown([string]$text) {
    $text = $text -replace "`r`n", "`n" -replace "`r", "`n"
    if ($text.Length -gt 0 -and $text[0] -eq [char]0xFEFF) { $text = $text.Substring(1) }
    $lines = $text -split "`n"
    $n = $lines.Count
    $blocks = New-Object System.Collections.ArrayList
    $i = 0
    while ($i -lt $n) {
        $line = $lines[$i]
        if ($line.Trim() -eq '') { $i++; continue }

        if ($line -match $rxPageBreak) { [void]$blocks.Add(@{ T = 'pb' }); $i++; continue }

        if ($line -match '^\s*<!--') {
            # any other comment: skip to the line that closes it
            while ($i -lt $n -and $lines[$i] -notmatch '-->') { $i++ }
            $i++
            continue
        }

        if ($line -match $rxHeading) {
            $lvl = $Matches[1].Length; $txt = $Matches[2]
            if ($lvl -gt 4) { $lvl = 4 }
            [void]$blocks.Add(@{ T = 'h'; L = $lvl; Text = $txt; Line = $i + 1 })
            $i++
            continue
        }

        if ($line -match $rxHr) { [void]$blocks.Add(@{ T = 'hr' }); $i++; continue }

        if ($line -match $rxImage) {
            $alt = $Matches[1]; $path = $Matches[2]; $attr = $Matches[3]
            $pct = 0
            if ($attr) {
                if ($attr -match 'width\s*=\s*"?(\d+(?:\.\d+)?)\s*%') { $pct = [double]$Matches[1] }
                else { Add-Warning "line $($i + 1): picture hint {$attr} not understood (use {width=60%}); ignored" }
                if ($pct -gt 100) { Add-Warning "line $($i + 1): picture width $pct% is more than the text column; 100% used"; $pct = 100 }
                if ($pct -ne 0 -and $pct -lt 5) { Add-Warning "line $($i + 1): picture width $pct% is too small; 5% used"; $pct = 5 }
            }
            $imgLine = $i + 1
            $i++
            # caption: the next text (blank lines between are allowed) if it starts with *Figure
            $j = $i
            while ($j -lt $n -and $lines[$j].Trim() -eq '') { $j++ }
            $cap = $null
            if ($j -lt $n -and $lines[$j] -match '^\s*\*Figure') {
                $buf = New-Object System.Collections.Generic.List[string]
                $buf.Add($lines[$j].Trim()); $j++
                while ($j -lt $n -and $lines[$j].Trim() -ne '' -and -not (Test-BlockStart $lines $j)) { $buf.Add($lines[$j].Trim()); $j++ }
                $cap = ($buf -join ' ')
                if ($cap -match '^\*(.+)\*$' -and $Matches[1] -notmatch '^\*') { $cap = $Matches[1] }
                $i = $j
            }
            [void]$blocks.Add(@{ T = 'img'; Alt = $alt; Path = $path; Pct = $pct; Caption = $cap; Line = $imgLine })
            continue
        }

        if (Test-TableStart $lines $i) {
            $head = Split-TableRow $line
            $rule = Split-TableRow $lines[$i + 1]
            $align = New-Object System.Collections.Generic.List[string]
            foreach ($c in $rule) {
                if ($c -match '^:-+:$') { $align.Add('center') } elseif ($c -match '-:$') { $align.Add('right') } else { $align.Add('') }
            }
            while ($align.Count -lt $head.Count) { $align.Add('') }
            $rows = New-Object System.Collections.ArrayList
            $tableLine = $i + 1
            $i += 2
            while ($i -lt $n -and $lines[$i].Trim() -ne '' -and $lines[$i].Contains('|')) {
                $cells = Split-TableRow $lines[$i]
                if ($cells.Count -gt $head.Count) {
                    Add-Warning "line $($i + 1): table row has $($cells.Count) cells, the header has $($head.Count); the extra cells are dropped"
                    $cells = @($cells[0..($head.Count - 1)])
                }
                while ($cells.Count -lt $head.Count) { $cells += '' }
                [void]$rows.Add($cells)
                $i++
            }
            [void]$blocks.Add(@{ T = 'table'; Head = $head; Align = $align.ToArray(); Rows = $rows; Line = $tableLine })
            continue
        }

        if ($line -match $rxQuote) {
            $paras = New-Object System.Collections.Generic.List[string]
            $cur = ''
            while ($i -lt $n -and $lines[$i] -match $rxQuote) {
                $t = $Matches[1].Trim()
                if ($t -eq '') { if ($cur -ne '') { $paras.Add($cur); $cur = '' } }
                elseif ($cur -ne '') { $cur = $cur + ' ' + $t } else { $cur = $t }
                $i++
            }
            if ($cur -ne '') { $paras.Add($cur) }
            if ($paras.Count -gt 0) { [void]$blocks.Add(@{ T = 'bq'; Paras = $paras.ToArray() }) }
            continue
        }

        if ($line -match $rxItem) {
            $marker = $Matches[2]
            $baseIndent = Get-Indent $line
            $ordered = ($marker -match '^\d')
            $start = 1
            if ($ordered) { $start = [int]($marker -replace '\D', '') }
            $items = New-Object System.Collections.ArrayList
            $cur = $null
            $afterBlank = $false
            while ($i -lt $n) {
                $l = $lines[$i]
                if ($l.Trim() -eq '') {
                    # after a blank line the list goes on only with another item or indented text
                    $j = $i + 1
                    while ($j -lt $n -and $lines[$j].Trim() -eq '') { $j++ }
                    if ($j -ge $n) { break }
                    $nl = $lines[$j]
                    $ni = Get-Indent $nl
                    if ($nl -match $rxItem) {
                        $nOrd = ($Matches[2] -match '^\d')
                        if ($ni -ge $baseIndent + 2 -or $nOrd -eq $ordered) { $i = $j; $afterBlank = $false; continue }
                        break
                    }
                    if ($ni -ge $baseIndent + 2 -and $nl -notmatch $rxPageBreak) { $i = $j; $afterBlank = $true; continue }
                    break
                }
                if ($l -match $rxItem) {
                    $m2 = $Matches[2]; $t3 = $Matches[3]
                    $ind = Get-Indent $l
                    $isOrd = ($m2 -match '^\d')
                    if ($ind -ge $baseIndent + 2 -and $items.Count -gt 0) {
                        $parent = $items[$items.Count - 1]
                        if ($null -eq $parent.Sub) {
                            $parent.Sub = New-Object System.Collections.ArrayList
                            $parent.SubOrdered = $isOrd
                            if ($isOrd) { $parent.SubStart = [int]($m2 -replace '\D', '') }
                        }
                        $cur = @{ Text = $t3 }
                        [void]$parent.Sub.Add($cur)
                    } else {
                        if ($isOrd -ne $ordered) { break }
                        $cur = @{ Text = $t3; Sub = $null; SubOrdered = $false; SubStart = 1 }
                        [void]$items.Add($cur)
                    }
                    $afterBlank = $false
                    $i++
                    continue
                }
                # not an item: a continuation line, unless an unindented line starts another block
                if ((Get-Indent $l) -lt 2 -and (Test-BlockStart $lines $i)) { break }
                if ($afterBlank) { $cur.Text = $cur.Text + '<br>' + $l.Trim() } else { $cur.Text = $cur.Text + ' ' + $l.Trim() }
                $afterBlank = $false
                $i++
            }
            [void]$blocks.Add(@{ T = 'list'; Ordered = $ordered; Start = $start; Items = $items })
            continue
        }

        $buf = New-Object System.Collections.Generic.List[string]
        $buf.Add($line.Trim())
        $i++
        while ($i -lt $n -and $lines[$i].Trim() -ne '' -and -not (Test-BlockStart $lines $i)) { $buf.Add($lines[$i].Trim()); $i++ }
        [void]$blocks.Add(@{ T = 'p'; Text = ($buf -join ' ') })
    }

    # a page break at the very start or end, or two in a row, would only make an empty page
    $clean = New-Object System.Collections.ArrayList
    foreach ($b in $blocks) {
        if ($b.T -eq 'pb' -and ($clean.Count -eq 0 -or $clean[$clean.Count - 1].T -eq 'pb')) { continue }
        [void]$clean.Add($b)
    }
    while ($clean.Count -gt 0 -and $clean[$clean.Count - 1].T -eq 'pb') { $clean.RemoveAt($clean.Count - 1) }
    return , $clean
}

# ---------------------------------------------------------------------------------------------
# Inline markup -> HTML
# ---------------------------------------------------------------------------------------------
function ConvertTo-HtmlText([string]$s) {
    return $s.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;')
}

# $Mode is 'web' or 'word'. $CodePt is the size of `code` in the Word version (smaller in tables).
function Convert-Inline {
    param([string]$Text, [string]$Mode, [double]$CodePt = 9.5)
    $stash = New-Object System.Collections.ArrayList
    $open = [string][char]0xE000
    $close = [string][char]0xE001
    $t = $Text

    # 1. code spans: taken out first so nothing inside them is read as markup
    $t = [regex]::Replace($t, '`([^`]+)`', [System.Text.RegularExpressions.MatchEvaluator] {
            param($m)
            $inner = ConvertTo-HtmlText $m.Groups[1].Value
            if ($Mode -eq 'word') { $h = '<span style="font-family:' + $CodeFont + ';font-size:' + $CodePt + 'pt">' + $inner + '</span>' }
            else { $h = '<code>' + $inner + '</code>' }
            $k = $stash.Add($h)
            return $open + $k + $close
        })
    # 2. backslash escapes
    $t = [regex]::Replace($t, '\\([\\`*_{}\[\]()#+\-.!|<>~])', [System.Text.RegularExpressions.MatchEvaluator] {
            param($m)
            $k = $stash.Add((ConvertTo-HtmlText $m.Groups[1].Value))
            return $open + $k + $close
        })
    # 3. escape the text; <br> is the one tag that is let through
    $t = ConvertTo-HtmlText $t
    $t = [regex]::Replace($t, '&lt;br\s*/?&gt;', '<br>')
    # 4. links
    $t = [regex]::Replace($t, '(?<!!)\[([^\]]+)\]\(\s*([^)\s]+)(?:\s+"[^"]*")?\s*\)', [System.Text.RegularExpressions.MatchEvaluator] {
            param($m)
            $label = $m.Groups[1].Value
            $url = $m.Groups[2].Value.Replace('"', '&quot;')
            if ($Mode -eq 'word') {
                if ($url -notmatch '^(https?:|mailto:)') {
                    $abs = $null
                    if ($BaseUrl -and $url -notmatch '^#') {
                        try { $abs = (New-Object Uri((New-Object Uri($BaseUrl.TrimEnd('/') + '/')), $m.Groups[2].Value)).AbsoluteUri } catch { $abs = $null }
                    }
                    if ($abs) { $url = (ConvertTo-HtmlText $abs).Replace('"', '&quot;') }
                    else { $script:PlainLinks[$m.Groups[2].Value] = $true; return $label }
                }
            }
            $k = $stash.Add('<a href="' + $url + '">')
            return $open + $k + $close + $label + '</a>'
        })
    # 5. bold, then italic
    $t = [regex]::Replace($t, '\*\*(?=\S)(.+?)(?<=\S)\*\*', '<strong>$1</strong>')
    $t = [regex]::Replace($t, '(?<![\*\w])\*(?=[^\s\*])(.+?)(?<=[^\s\*])\*(?![\*\w])', '<em>$1</em>')
    # 6. put the stashed pieces back
    $t = [regex]::Replace($t, $open + '(\d+)' + $close, [System.Text.RegularExpressions.MatchEvaluator] {
            param($m)
            return [string]$stash[[int]$m.Groups[1].Value]
        })
    return $t
}

function Get-PlainText([string]$md) {
    $h = Convert-Inline -Text $md -Mode 'web'
    return [System.Net.WebUtility]::HtmlDecode(($h -replace '<[^>]+>', '')).Trim()
}

function Get-Slug([string]$plain) {
    $s = [regex]::Replace($plain.ToLowerInvariant(), '[^a-z0-9]+', '-').Trim('-')
    if ($s -eq '') { $s = 'section' }
    $base = $s; $k = 2
    while ($script:Slugs.ContainsKey($s)) { $s = "$base-$k"; $k++ }
    $script:Slugs[$s] = $true
    return $s
}

# Every character above ASCII becomes a numeric reference, so Word cannot misread the encoding.
function ConvertTo-AsciiHtml([string]$s) {
    $sb = New-Object System.Text.StringBuilder
    for ($k = 0; $k -lt $s.Length; $k++) {
        $c = $s[$k]
        if ([int]$c -lt 127) { [void]$sb.Append($c) }
        elseif ([char]::IsHighSurrogate($c) -and $k + 1 -lt $s.Length -and [char]::IsLowSurrogate($s[$k + 1])) {
            [void]$sb.Append('&#' + [char]::ConvertToUtf32($c, $s[$k + 1]) + ';'); $k++
        } else { [void]$sb.Append('&#' + [int]$c + ';') }
    }
    return $sb.ToString()
}

# ---------------------------------------------------------------------------------------------
# Pictures
# ---------------------------------------------------------------------------------------------
Add-Type -AssemblyName System.Drawing
$script:ImageCache = @{}
function Get-ImageInfo([string]$path, [int]$line) {
    if ($script:ImageCache.ContainsKey($path)) { return $script:ImageCache[$path] }
    $info = @{ Ok = $false; Abs = $null; W = 0; H = 0; Mime = $null; Name = ($path -replace '^.*[\\/]', '') }
    if ($path -match '^[a-zA-Z][a-zA-Z0-9+.-]*://' -or $path -match '^data:') {
        Add-Problem "line ${line}: picture $path is not a local file; pictures must be files next to the report (nothing is fetched from outside)"
    } else {
        $rel = [Uri]::UnescapeDataString($path).Replace('/', '\')
        $abs = [IO.Path]::GetFullPath([IO.Path]::Combine($script:SourceDir, $rel))
        if (-not (Test-Path -LiteralPath $abs -PathType Leaf)) {
            Add-Problem "line ${line}: picture not found: $path"
        } else {
            $ext = [IO.Path]::GetExtension($abs).ToLowerInvariant()
            $mime = @{ '.png' = 'image/png'; '.jpg' = 'image/jpeg'; '.jpeg' = 'image/jpeg'; '.gif' = 'image/gif'; '.bmp' = 'image/bmp'; '.tif' = 'image/tiff'; '.tiff' = 'image/tiff' }[$ext]
            if (-not $mime) {
                Add-Problem "line ${line}: picture $path is $ext; use PNG, JPEG or GIF"
            } else {
                try {
                    $fs = [IO.File]::OpenRead($abs)
                    try {
                        $im = [System.Drawing.Image]::FromStream($fs, $false, $false)
                        $info.W = $im.Width; $info.H = $im.Height
                        $im.Dispose()
                    } finally { $fs.Dispose() }
                    $info.Abs = $abs; $info.Mime = $mime; $info.Ok = $true
                    if ($ext -eq '.bmp' -or $ext -like '.tif*') { Add-Warning "line ${line}: $path is $ext, which web browsers may not show; PNG or JPEG is safer" }
                } catch { Add-Problem "line ${line}: picture $path could not be read: $($_.Exception.Message)" }
            }
        }
    }
    $script:ImageCache[$path] = $info
    return $info
}

# ---------------------------------------------------------------------------------------------
# Blocks -> HTML body. One routine for both versions; the Word version is plainer and carries
# bookmarks (<a name="bkN">) at the places the Word part of this script has to find again.
# ---------------------------------------------------------------------------------------------
function New-Anchor([hashtable]$a) {
    $script:AnchorCount++
    $a.Name = 'bk' + $script:AnchorCount
    [void]$script:Anchors.Add($a)
    return $a.Name
}

function Convert-ListHtml($block, [string]$Mode) {
    $sb = New-Object System.Text.StringBuilder
    $tag = 'ul'; if ($block.Ordered) { $tag = 'ol' }
    $attr = ''
    if ($block.Ordered -and $block.Start -ne 1) { $attr = ' start="' + $block.Start + '"' }
    [void]$sb.Append("<$tag$attr>`n")
    $count = $block.Items.Count
    for ($k = 0; $k -lt $count; $k++) {
        $it = $block.Items[$k]
        $lastTop = ($k -eq $count - 1)
        $hasSub = ($null -ne $it.Sub -and $it.Sub.Count -gt 0)
        $st = ''
        if ($Mode -eq 'word' -and $lastTop -and -not $hasSub) { $st = ' style="margin-bottom:6.0pt"' }
        [void]$sb.Append("<li$st>" + (Convert-Inline -Text $it.Text -Mode $Mode))
        if ($hasSub) {
            $stag = 'ul'; if ($it.SubOrdered) { $stag = 'ol' }
            $sattr = ''
            if ($it.SubOrdered -and $it.SubStart -ne 1) { $sattr = ' start="' + $it.SubStart + '"' }
            [void]$sb.Append("`n<$stag$sattr>`n")
            for ($q = 0; $q -lt $it.Sub.Count; $q++) {
                $sst = ''
                if ($Mode -eq 'word' -and $lastTop -and $q -eq $it.Sub.Count - 1) { $sst = ' style="margin-bottom:6.0pt"' }
                [void]$sb.Append("<li$sst>" + (Convert-Inline -Text $it.Sub[$q].Text -Mode $Mode) + "</li>`n")
            }
            [void]$sb.Append("</$stag>`n")
        }
        [void]$sb.Append("</li>`n")
    }
    [void]$sb.Append("</$tag>`n")
    return $sb.ToString()
}

function ConvertTo-Body($Blocks, [string]$Mode) {
    $sb = New-Object System.Text.StringBuilder
    $atPageTop = $true      # Word version: no space above the first block of a page
    foreach ($b in $Blocks) {
        $t = $b.T
        if ($t -eq 'h') {
            $inner = Convert-Inline -Text $b.Text -Mode $Mode
            if ($Mode -eq 'word') {
                $tag = 'h' + $b.L
                if ($b.L -ge 4) { $tag = 'h4' }
                $name = New-Anchor @{ Kind = 'h'; Level = $b.L; Plain = (Get-PlainText $b.Text) }
                $st = ''
                if ($atPageTop) { $st = ' style="margin-top:0pt"' }
                [void]$sb.Append("<$tag$st><a name=`"$name`"></a>$inner</$tag>`n")
            } else {
                $tag = 'h' + $b.L
                $slug = Get-Slug (Get-PlainText $b.Text)
                [void]$sb.Append("<$tag id=`"$slug`">$inner</$tag>`n")
            }
        }
        elseif ($t -eq 'p') {
            [void]$sb.Append('<p>' + (Convert-Inline -Text $b.Text -Mode $Mode) + "</p>`n")
        }
        elseif ($t -eq 'list') {
            [void]$sb.Append((Convert-ListHtml $b $Mode))
        }
        elseif ($t -eq 'table') {
            $cpt = $TablePt - 0.5
            if ($Mode -eq 'word') { [void]$sb.Append("<table cellspacing=`"0`" cellpadding=`"0`" width=`"100%`" style=`"border-collapse:collapse;border:none`">`n<thead><tr>") }
            else { [void]$sb.Append("<div class=`"table-wrap`"><table>`n<thead><tr>") }
            for ($c = 0; $c -lt $b.Head.Count; $c++) {
                $al = ''
                if ($b.Align[$c]) { $al = ' style="text-align:' + $b.Align[$c] + '"' }
                $cell = Convert-Inline -Text $b.Head[$c] -Mode $Mode -CodePt $cpt
                if ($cell -eq '') { $cell = '&nbsp;' }
                [void]$sb.Append("<th$al>$cell</th>")
            }
            [void]$sb.Append("</tr></thead>`n<tbody>`n")
            foreach ($row in $b.Rows) {
                [void]$sb.Append('<tr>')
                for ($c = 0; $c -lt $b.Head.Count; $c++) {
                    $al = ''
                    if ($b.Align[$c]) { $al = ' style="text-align:' + $b.Align[$c] + '"' }
                    $cell = Convert-Inline -Text $row[$c] -Mode $Mode -CodePt $cpt
                    if ($cell -eq '') { $cell = '&nbsp;' }
                    [void]$sb.Append("<td$al>$cell</td>")
                }
                [void]$sb.Append("</tr>`n")
            }
            if ($Mode -eq 'word') { [void]$sb.Append("</tbody></table>`n<p class=`"gap`">&nbsp;</p>`n") }
            else { [void]$sb.Append("</tbody></table></div>`n") }
        }
        elseif ($t -eq 'img') {
            $info = Get-ImageInfo $b.Path $b.Line
            $capHtml = $null
            if ($b.Caption) { $capHtml = Convert-Inline -Text $b.Caption -Mode $Mode }
            $altAttr = (ConvertTo-HtmlText $b.Alt).Replace('"', '&quot;')
            if ($Mode -eq 'word') {
                if ($info.Ok) {
                    $name = New-Anchor @{ Kind = 'img'; Path = $info.Abs; File = $info.Name; W = $info.W; H = $info.H; Pct = $b.Pct; Alt = $b.Alt; HasCaption = [bool]$b.Caption; Line = $b.Line }
                    [void]$sb.Append("<p class=`"fig`"><a name=`"$name`">[picture]</a></p>`n")
                } else {
                    [void]$sb.Append("<p class=`"fig`">[picture missing: " + (ConvertTo-HtmlText $info.Name) + "]</p>`n")
                }
                if ($capHtml) { [void]$sb.Append("<p class=`"cap`">$capHtml</p>`n") }
            } else {
                [void]$sb.Append('<figure>')
                if ($info.Ok) {
                    $data = 'data:' + $info.Mime + ';base64,' + [Convert]::ToBase64String([IO.File]::ReadAllBytes($info.Abs))
                    $st = ''
                    if ($b.Pct -gt 0) { $st = ' style="width:' + $b.Pct.ToString([Globalization.CultureInfo]::InvariantCulture) + '%"' }
                    [void]$sb.Append("<img src=`"$data`" alt=`"$altAttr`" width=`"$($info.W)`" height=`"$($info.H)`"$st>")
                    $script:WebImages++
                } else {
                    [void]$sb.Append('<p class="missing">[picture missing: ' + (ConvertTo-HtmlText $info.Name) + ']</p>')
                }
                if ($capHtml) { [void]$sb.Append("<figcaption>$capHtml</figcaption>") }
                [void]$sb.Append("</figure>`n")
            }
        }
        elseif ($t -eq 'hr') {
            if ($Mode -eq 'word') {
                $name = New-Anchor @{ Kind = 'hr' }
                [void]$sb.Append("<p class=`"gap`"><a name=`"$name`"></a>&nbsp;</p>`n")
            } else { [void]$sb.Append("<hr>`n") }
        }
        elseif ($t -eq 'bq') {
            if ($Mode -eq 'word') {
                foreach ($q in $b.Paras) {
                    $name = New-Anchor @{ Kind = 'bq' }
                    [void]$sb.Append("<p class=`"bq`"><a name=`"$name`"></a>" + (Convert-Inline -Text $q -Mode $Mode) + "</p>`n")
                }
            } else {
                [void]$sb.Append("<blockquote>`n")
                foreach ($q in $b.Paras) { [void]$sb.Append('<p>' + (Convert-Inline -Text $q -Mode $Mode) + "</p>`n") }
                [void]$sb.Append("</blockquote>`n")
            }
        }
        elseif ($t -eq 'pb') {
            if ($Mode -eq 'word') {
                $name = New-Anchor @{ Kind = 'pb' }
                [void]$sb.Append("<p class=`"gap`"><a name=`"$name`"></a>&nbsp;</p>`n")
            }
        }
        $atPageTop = ($t -eq 'pb')
    }
    return $sb.ToString()
}

# ---------------------------------------------------------------------------------------------
# Page templates
# ---------------------------------------------------------------------------------------------
$WebCss = @'
:root { --text:#1f2328; --muted:#57606a; --rule:#d0d7de; --bg:#ffffff; --tint:#f6f8fa; --link:#0a58a8; }
@media (prefers-color-scheme: dark) {
  :root { --text:#e6e8eb; --muted:#9aa4af; --rule:#3b424b; --bg:#14171a; --tint:#1f242a; --link:#79b8ff; }
}
* { box-sizing: border-box; }
html { -webkit-text-size-adjust: 100%; text-size-adjust: 100%; }
body { margin: 0; background: var(--bg); color: var(--text);
  font: 17px/1.6 system-ui, -apple-system, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif; }
main { max-width: 44rem; margin: 0 auto; padding: 2.5rem 1.25rem 4rem; overflow-wrap: break-word; }
h1, h2, h3, h4 { line-height: 1.25; }
h1 { font-size: 2rem; margin: 0 0 1.2rem; }
h2 { font-size: 1.4rem; margin: 2.4rem 0 .7rem; padding-bottom: .3rem; border-bottom: 1px solid var(--rule); }
h3 { font-size: 1.12rem; margin: 1.7rem 0 .5rem; }
h4 { font-size: 1rem; margin: 1.4rem 0 .4rem; }
p { margin: 0 0 1rem; }
ul, ol { margin: 0 0 1rem; padding-left: 1.6rem; }
li { margin: .25rem 0; }
li > ul, li > ol { margin: .25rem 0; }
a { color: var(--link); text-underline-offset: .15em; }
code { font-family: ui-monospace, "Cascadia Mono", Consolas, "Liberation Mono", monospace; font-size: .88em;
  background: var(--tint); padding: .1em .3em; border-radius: 3px; }
.table-wrap { overflow-x: auto; margin: 0 0 1.25rem; }
table { border-collapse: collapse; width: 100%; font-size: .9rem; line-height: 1.45; }
th, td { text-align: left; vertical-align: top; padding: .45rem .6rem; border-bottom: 1px solid var(--rule); }
thead th { border-bottom: 2px solid var(--rule); font-weight: 600; }
figure { margin: 1.6rem 0; text-align: center; }
figure img { max-width: 100%; height: auto; background: #fff; }
figcaption { margin-top: .5rem; font-size: .9rem; font-style: italic; color: var(--muted); }
figure .missing { color: var(--muted); }
blockquote { margin: 0 0 1rem; padding: .1rem 0 .1rem 1rem; border-left: 3px solid var(--rule); color: var(--muted); }
blockquote p:last-child { margin-bottom: 0; }
hr { border: 0; border-top: 1px solid var(--rule); margin: 2rem 0; }
@media (max-width: 40rem) {
  body { font-size: 16px; }
  figure img { width: 100% !important; }
}
@media print {
  body { font-size: 11pt; background: #fff; color: #000; }
  main { max-width: none; padding: 0; }
  h2, h3, h4 { break-after: avoid; }
  tr, figure { break-inside: avoid; }
}
'@

function Get-WebPage([string]$title, [string]$body) {
    $t = ConvertTo-HtmlText $title
    return "<!DOCTYPE html>`n<html lang=`"en`">`n<head>`n<meta charset=`"utf-8`">`n<meta name=`"viewport`" content=`"width=device-width, initial-scale=1`">`n<title>$t</title>`n<style>`n$WebCss`n</style>`n</head>`n<body>`n<main>`n$body</main>`n</body>`n</html>`n"
}

function Get-WordPage([string]$title, [string]$body) {
    $t = ConvertTo-HtmlText $title
    $codePt = $BodyPt - 1
    $css = @"
p, li { font-family: $BodyFont; font-size: ${BodyPt}pt; }
p { margin: 0pt 0pt 6.0pt 0pt; line-height: ${LinePct}%; }
li { margin: 0pt 0pt 2.0pt 0pt; line-height: ${LinePct}%; }
ul, ol { margin-top: 0pt; margin-bottom: 0pt; }
h1 { font-family: $HeadFont; font-size: 20.0pt; font-weight: bold; color: $HeadColor; margin: 0pt 0pt 9.0pt 0pt; page-break-after: avoid; }
h2 { font-family: $HeadFont; font-size: 14.0pt; font-weight: bold; color: $HeadColor; margin: 14.0pt 0pt 5.0pt 0pt; page-break-after: avoid; }
h3 { font-family: $HeadFont; font-size: 11.5pt; font-weight: bold; color: $HeadColor; margin: 10.0pt 0pt 3.0pt 0pt; page-break-after: avoid; }
h4 { font-family: $HeadFont; font-size: 10.5pt; font-weight: bold; color: $HeadColor; margin: 8.0pt 0pt 2.0pt 0pt; page-break-after: avoid; }
td, th { font-family: $TableFont; font-size: ${TablePt}pt; vertical-align: top; border: solid #A6A6A6 1.0pt; padding: 2.0pt 4.0pt 2.0pt 4.0pt; }
th { font-weight: bold; text-align: left; }
p.gap { font-size: 1.0pt; line-height: 6.0pt; margin: 0pt; }
p.fig { text-align: center; margin: 8.0pt 0pt 10.0pt 0pt; line-height: 100%; }
p.cap { text-align: center; font-size: 9.0pt; font-style: italic; margin: 0pt 0pt 10.0pt 0pt; }
p.bq { margin: 0pt 0pt 6.0pt 14.0pt; color: #404040; }
"@
    $html = "<html xmlns:o=`"urn:schemas-microsoft-com:office:office`" xmlns:w=`"urn:schemas-microsoft-com:office:word`" xmlns=`"http://www.w3.org/TR/REC-html40`">`n<head>`n<meta http-equiv=`"Content-Type`" content=`"text/html; charset=utf-8`">`n<title>$t</title>`n<style>`n$css`n</style>`n</head>`n<body>`n$body</body>`n</html>`n"
    return (ConvertTo-AsciiHtml $html)
}

# ---------------------------------------------------------------------------------------------
# Word helpers
# ---------------------------------------------------------------------------------------------
function Set-DocProperty($doc, [string]$name, $value) {
    # the property collection is late-bound, so it is reached through IDispatch by hand
    $flags = [System.Reflection.BindingFlags]
    $com = [System.__ComObject]
    $props = $com.InvokeMember('BuiltInDocumentProperties', $flags::GetProperty, $null, $doc, $null)
    $p = $com.InvokeMember('Item', $flags::GetProperty, $null, $props, @($name))
    [void]$com.InvokeMember('Value', $flags::SetProperty, $null, $p, @($value))
    [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($p)
    [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($props)
}

function Get-PageOf($doc, [int]$pos) {
    $r = $doc.Range($pos, $pos)
    return [int]$r.Information(3)          # wdActiveEndPageNumber
}
function Get-TopOf($doc, [int]$pos) {
    $r = $doc.Range($pos, $pos)
    return [double]$r.Information(6)       # wdVerticalPositionRelativeToPage, points
}

# Pages in a PDF, counted from its page objects. 0 = could not tell (pages packed in object streams).
function Get-PdfPageCount([string]$path) {
    try {
        $s = [Text.Encoding]::GetEncoding(28591).GetString([IO.File]::ReadAllBytes($path))
        return ([regex]::Matches($s, '/Type\s*/Page(?![A-Za-z])')).Count
    } catch { return 0 }
}

function Copy-Output([string]$from, [string]$to, [string]$what) {
    try {
        [IO.File]::Copy($from, $to, $true)
        return $true
    } catch {
        Add-Problem "$what was NOT written: $to is open in another program (a PDF viewer or Word?) and cannot be overwritten. Close it there and run again."
        return $false
    }
}

function Test-Locked([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $false }
    try {
        $fs = [IO.File]::Open($path, 'Open', 'ReadWrite', 'None')
        $fs.Dispose()
        return $false
    } catch { return $true }
}

# ---------------------------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------------------------
$exitCode = 0
$projectRoot = Split-Path -Parent $PSScriptRoot
if (-not $Source) { $Source = Join-Path $projectRoot 'docs\report.md' }
if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) {
    "build_report: source not found: $Source"
    exit 2
}
if ($MaxPages -lt 1) { "build_report: -MaxPages must be 1 or more"; exit 2 }
if (-not $Paper) {
    if ([System.Globalization.RegionInfo]::CurrentRegion.IsMetric) { $Paper = 'A4' } else { $Paper = 'Letter' }
}
$Source = (Resolve-Path -LiteralPath $Source).Path
$script:SourceDir = Split-Path -Parent $Source
$baseName = [IO.Path]::GetFileNameWithoutExtension($Source)
$htmlOut = Join-Path $script:SourceDir ($baseName + '.html')
$pdfOut = Join-Path $script:SourceDir ($baseName + '.pdf')
$docxOut = Join-Path $script:SourceDir ($baseName + '.docx')

$md = [IO.File]::ReadAllText($Source, [Text.Encoding]::UTF8)
$blocks = ConvertFrom-Markdown $md
$sourceWords = ([regex]::Matches(($md -replace '<!--.*?-->', ''), '[\p{L}\p{N}][\p{L}\p{N}''\-]*')).Count

$title = $baseName
foreach ($b in $blocks) { if ($b.T -eq 'h' -and $b.L -eq 1) { $title = Get-PlainText $b.Text; break } }
$breakCount = @($blocks | Where-Object { $_.T -eq 'pb' }).Count

"build_report: $Source"
"  title: $title"
"  $sourceWords words, $($blocks.Count) blocks, $breakCount page break(s)"

# ---- web version -----------------------------------------------------------------------------
$script:Slugs = @{}
$script:WebImages = 0
$script:PlainLinks = @{}
$script:Anchors = New-Object System.Collections.ArrayList
$script:AnchorCount = 0
$webBody = ConvertTo-Body $blocks 'web'
[IO.File]::WriteAllText($htmlOut, (Get-WebPage $title $webBody), $Utf8NoBom)
"web:  wrote $htmlOut (" + ('{0:N0} KB, {1} picture(s) embedded)' -f ((Get-Item -LiteralPath $htmlOut).Length / 1KB), $script:WebImages)

# ---- Word version ----------------------------------------------------------------------------
$keepScratch = [bool]$Scratch
if (-not $Scratch) { $Scratch = Join-Path ([IO.Path]::GetTempPath()) ('build_report_' + [guid]::NewGuid().ToString('N').Substring(0, 8)) }
if (-not (Test-Path -LiteralPath $Scratch)) { $null = New-Item -ItemType Directory -Path $Scratch -Force }
$Scratch = (Resolve-Path -LiteralPath $Scratch).Path
$wordHtml = Join-Path $Scratch ($baseName + '_word.html')
$pdfTmp = Join-Path $Scratch ($baseName + '_word.pdf')
$docxTmp = Join-Path $Scratch ($baseName + '_word.docx')
foreach ($f in $pdfTmp, $docxTmp) { if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force } }

$wordBody = ConvertTo-Body $blocks 'word'
[IO.File]::WriteAllText($wordHtml, (Get-WordPage $title $wordBody), $Utf8NoBom)

if (Test-Locked $pdfOut) { "pdf:  NOTE $pdfOut is open in another program and cannot be overwritten; the checks still run" }

if ($Paper -eq 'A4') { $pageW = 595.3; $pageH = 841.9 } else { $pageW = 612.0; $pageH = 792.0 }
$margin = [Math]::Round($MarginCm * 72 / 2.54, 2)
$colW = $pageW - 2 * $margin
$textH = $pageH - 2 * $margin
$linePitch = $BodyPt * 1.172 * $LinePct / 100     # height of one line of body text, points

$pages = 0; $wordCount = 0; $headingRows = @(); $summaryPage = 0; $summaryTop = -1; $lastTop = -1
$pdfWritten = $false; $docxWritten = $false; $wordOk = $false
$word = $null; $doc = $null; $minePids = @()
try {
    $before = @(Get-Process WINWORD -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
    # Word sometimes fails to start when another instance has only just closed (80080005), so try three times
    $startError = ''
    for ($attempt = 1; $attempt -le 3 -and $null -eq $word; $attempt++) {
        try { $word = New-Object -ComObject Word.Application }
        catch { $startError = $_.Exception.Message; Start-Sleep -Seconds 4 }
    }
    if ($null -eq $word) { throw "Microsoft Word could not be started through COM: $startError" }
    $minePids = @(Get-Process WINWORD -ErrorAction SilentlyContinue | Where-Object { $before -notcontains $_.Id } | ForEach-Object { $_.Id })
    if ($minePids.Count -eq 0) {
        # no new process: COM handed over a Word that was already running. It is not ours to use or to close.
        try { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($word) } catch { }
        $word = $null
        throw 'COM returned a Word that was already running instead of starting a new one. Close Word and run again.'
    }
    $word.Visible = $false
    $word.DisplayAlerts = 0
    try { $word.AutomationSecurity = 3 } catch { }

    Write-Step 'Word started'
    # Open(FileName, ConfirmConversions, ReadOnly, AddToRecentFiles)
    $plainPath = "$wordHtml"
    $doc = $word.Documents.Open($plainPath, $false, $false, $false)
    try { $doc.ActiveWindow.View.Type = 3 } catch { }                   # print layout, so pages exist

    Write-Step 'document open'
    # page size and margins
    foreach ($sec in $doc.Sections) {
        $ps = $sec.PageSetup
        $ps.Orientation = 0
        $ps.PageWidth = $pageW; $ps.PageHeight = $pageH
        $ps.TopMargin = $margin; $ps.BottomMargin = $margin; $ps.LeftMargin = $margin; $ps.RightMargin = $margin
        $ps.Gutter = 0
        $ps.HeaderDistance = 28.35; $ps.FooterDistance = 28.35
    }

    Write-Step 'page setup done'
    # the places marked with bookmarks
    $firstBreak = $null
    foreach ($a in $script:Anchors) {
        if (-not $doc.Bookmarks.Exists($a.Name)) { Add-Warning "Word lost the marker for a $($a.Kind) block ($($a.Name)); that block keeps Word's default look"; continue }
        $para = $doc.Bookmarks.Item($a.Name).Range.Paragraphs.Item(1)
        if ($a.Kind -eq 'h') {
            $para.KeepWithNext = -1
            $a.Range = $para.Range
        }
        elseif ($a.Kind -eq 'img') {
            $r = $para.Range
            [void]$r.MoveEnd(1, -1)
            $r.Text = ''
            $para.LineSpacingRule = 0
            # natural size at 96 pixels to the inch; never wider than the text column
            if ($a.Pct -gt 0) { $w = $colW * $a.Pct / 100 } else { $w = [Math]::Min($a.W * 0.75, $colW) }
            $h = $w * $a.H / $a.W
            $room = $textH - 16
            if ($a.HasCaption) { $room = $textH - 48 }
            if ($h -gt $room) {
                $h = $room; $w = $h * $a.W / $a.H
                Add-Warning ("line {0}: picture {1} is too tall for the page at that width; made {2:N0}% of the text column so it fits" -f $a.Line, $a.File, (100 * $w / $colW))
            }
            try {
                $shape = $doc.InlineShapes.AddPicture($a.Path, $false, $true, $r)      # not linked, saved in the document
                $shape.LockAspectRatio = 0
                $shape.Width = [single]$w; $shape.Height = [single]$h
                if ($a.Alt) { $shape.AlternativeText = $a.Alt }
                $a.PlacedW = $w; $a.PlacedH = $h
            } catch {
                Add-Problem "line $($a.Line): Word could not insert picture $($a.File): $($_.Exception.Message)"
                $r.Text = "[picture missing: $($a.File)]"
            }
            if ($a.HasCaption) { $para.KeepWithNext = -1; $para.SpaceAfter = 4 }
        }
        elseif ($a.Kind -eq 'pb') {
            # the marker paragraph becomes an empty 1-point paragraph that starts a new page
            $r = $para.Range
            [void]$r.MoveEnd(1, -1)
            if ($r.End -gt $r.Start) { $r.Text = '' }
            $para.Range.Font.Size = 1
            $para.SpaceBefore = 0; $para.SpaceAfter = 0
            $para.LineSpacingRule = 4; $para.LineSpacing = 1
            $para.PageBreakBefore = -1
            $a.Range = $para.Range
            if ($null -eq $firstBreak) { $firstBreak = $a }
        }
        elseif ($a.Kind -eq 'hr') {
            $para.SpaceBefore = 4; $para.SpaceAfter = 10
            $para.LineSpacingRule = 4; $para.LineSpacing = 3
            $para.LeftIndent = 2; $para.RightIndent = 2      # the border overhangs the paragraph by about that much
            $bd = $para.Borders.Item(-3)
            $bd.LineStyle = 1; $bd.LineWidth = 4; $bd.Color = $RuleGray
        }
        elseif ($a.Kind -eq 'bq') {
            $para.LeftIndent = 16
            $bd = $para.Borders.Item(-2)
            $bd.LineStyle = 1; $bd.LineWidth = 18; $bd.Color = $RuleGray
            $para.Borders.DistanceFromLeft = 8
        }
    }

    Write-Step 'bookmarked places done'
    # any picture Word still holds as a link is stored in the document, and none is wider than the column
    foreach ($s in $doc.InlineShapes) {
        if ($null -ne $s.LinkFormat) {
            try { $s.LinkFormat.SavePictureWithDocument = $true; $s.LinkFormat.BreakLink() } catch { }
        }
        if ($s.Width -gt $colW + 0.5) { $ratio = $s.Height / $s.Width; $s.LockAspectRatio = 0; $s.Width = [single]$colW; $s.Height = [single]($colW * $ratio) }
    }

    Write-Step 'pictures checked'
    # lists: a smaller indent than Word's default
    foreach ($lp in $doc.ListParagraphs) {
        $lvl = 1
        try { $lvl = $lp.Range.ListFormat.ListLevelNumber } catch { }
        if ($lvl -le 1) { $lp.LeftIndent = 24 } else { $lp.LeftIndent = 44 }
        $lp.FirstLineIndent = -16
    }

    Write-Step 'lists done'
    # tables
    $tn = 0
    foreach ($tb in $doc.Tables) {
        $tn++
        $tb.AllowAutoFit = $true
        $tb.PreferredWidthType = 2; $tb.PreferredWidth = 100
        $tb.Rows.LeftIndent = 0
        try { $tb.Spacing = 0 } catch { }                    # no gap between cells, so the borders are single
        $tb.TopPadding = 2; $tb.BottomPadding = 2; $tb.LeftPadding = 4; $tb.RightPadding = 4
        # (font and size of the cells come from the style sheet; setting them here would also
        # flatten the `code` font inside a cell)
        $pf = $tb.Range.ParagraphFormat
        $pf.SpaceBefore = 0; $pf.SpaceAfter = 0; $pf.LineSpacingRule = 0
        foreach ($side in -1, -2, -3, -4, -5, -6) {
            try { $bd = $tb.Borders.Item($side); $bd.LineStyle = 1; $bd.LineWidth = 4; $bd.Color = $RuleGray } catch { }
        }
        $row1 = $tb.Rows.Item(1)
        $row1.HeadingFormat = -1
        $row1.Range.Font.Bold = 1
        $row1.Range.ParagraphFormat.KeepWithNext = -1        # the header row is never left alone at the foot of a page
        $row1.Shading.BackgroundPatternColor = 0xF2F2F2
        $tb.Rows.AllowBreakAcrossPages = 0
        try { $tb.Range.Cells.VerticalAlignment = 0 } catch { }
        $tb.AutoFitBehavior(2)                               # fit to the text column of the new page size
    }

    # A table that holds a word too long to wrap comes out wider than the text column and
    # would run off the page. Such a table is given fixed column widths that add up to the
    # column: narrow columns keep their width, the widest are cut down, and Word then breaks
    # the long word across lines.
    $doc.Repaginate()
    $tn = 0
    foreach ($tb in $doc.Tables) {
        $tn++
        $widths = @()
        try { foreach ($col in $tb.Columns) { $widths += [double]$col.Width } } catch { $widths = @() }
        $tw = 0
        foreach ($x in $widths) { $tw += $x }
        if ($widths.Count -gt 0 -and $tw -gt $colW + 2) {
            $sorted = @($widths | Sort-Object)
            $left = $colW; $cap = 0
            for ($k = 0; $k -lt $sorted.Count; $k++) {
                $share = $left / ($sorted.Count - $k)
                if ($sorted[$k] -le $share) { $left -= $sorted[$k] } else { $cap = $share; break }
            }
            try {
                $tb.AllowAutoFit = $false
                $k = 0
                foreach ($col in $tb.Columns) {
                    if ($cap -gt 0 -and $widths[$k] -gt $cap) { $col.Width = [single]$cap }
                    $k++
                }
                Add-Warning ("table {0} holds a word too long to wrap (the table came out {1:N0} pt wide, the text column is {2:N0} pt). Its widest columns were narrowed to fit and the word is broken across lines; shorten it or put a space in it" -f $tn, $tw, $colW)
            } catch {
                Add-Warning ("table {0} is {1:N0} pt wide, {2:N0} pt more than the text column, and could not be narrowed: shorten the longest word in it" -f $tn, $tw, ($tw - $colW))
            }
        }
    }

    Write-Step 'tables done'
    # footer: Page X of Y
    foreach ($sec in $doc.Sections) {
        $ft = $sec.Footers.Item(1)
        $r = $ft.Range
        $r.Text = 'Page '
        $r.Collapse(0)
        [void]$doc.Fields.Add($r, 33)            # PAGE
        $r = $ft.Range
        $r.InsertAfter(' of ')
        $r = $ft.Range
        $r.Collapse(0)
        [void]$doc.Fields.Add($r, 26)            # NUMPAGES
        $r = $ft.Range
        $r.ParagraphFormat.Alignment = 1
        $r.ParagraphFormat.SpaceBefore = 0; $r.ParagraphFormat.SpaceAfter = 0
        $r.Font.Name = $HeadFont; $r.Font.Size = 8; $r.Font.Bold = 0; $r.Font.Italic = 0
        $r.Font.Color = 0x595959
    }

    Write-Step 'footer done'
    # properties: the title, and nothing that names a person or a machine
    Set-DocProperty $doc 'Title' $title
    foreach ($pn in 'Author', 'Last Author', 'Manager', 'Company', 'Subject', 'Keywords', 'Comments') {
        try { Set-DocProperty $doc $pn '' } catch { }
    }
    # (RemovePersonalInformation is not switched on yet: with it Word leaves the title out of the PDF too)

    Write-Step 'properties done'
    # page count and where things fall
    $doc.Repaginate()
    # The page count is the page of the last character: asking for it makes Word lay out the
    # whole document. (ComputeStatistics(2) has been seen to answer 3 for a 7-page document,
    # before the layout was complete.) It is checked against the PDF itself further down.
    $endPos = $doc.Content.End - 1
    $pages = Get-PageOf $doc $endPos
    $statPages = [int]$doc.ComputeStatistics(2)
    $wordCount = [int]$doc.ComputeStatistics(0)
    foreach ($a in $script:Anchors) {
        if ($a.Kind -eq 'h' -and $a.Level -le 2 -and $null -ne $a.Range) {
            $headingRows += [pscustomobject]@{ Page = (Get-PageOf $doc $a.Range.Start); Level = $a.Level; Text = $a.Plain }
        }
    }
    if ($null -ne $firstBreak) { $sumPos = $firstBreak.Range.Start - 1 } else { $sumPos = $endPos - 1 }
    if ($sumPos -lt 0) { $sumPos = 0 }
    $summaryPage = Get-PageOf $doc $sumPos
    try { $summaryTop = Get-TopOf $doc $sumPos } catch { $summaryTop = -1 }
    try { $lastTop = Get-TopOf $doc ($endPos - 1) } catch { $lastTop = -1 }

    Write-Step 'pages counted'

    foreach ($a in $script:Anchors) {
        if ($doc.Bookmarks.Exists($a.Name)) { $doc.Bookmarks.Item($a.Name).Delete() }
    }
    foreach ($sec in $doc.Sections) { [void]$sec.Footers.Item(1).Range.Fields.Update() }

    Write-Step 'ready to export'
    # PDF: print quality, with the headings as PDF bookmarks. SaveAs2 is the fallback.
    # (The path must be a plain .NET string: handed a string that PowerShell has wrapped, as
    # Join-Path returns it, these two methods never come back. Hence "$pdfTmp".)
    # ExportAsFixedFormat(file, PDF, open after, optimise for print, whole document, from, to,
    #   content, document properties, keep IRM, heading bookmarks, structure tags, bitmap missing fonts, PDF/A)
    $plainPath = "$pdfTmp"
    try {
        $doc.ExportAsFixedFormat($plainPath, 17, $false, 0, 0, 1, 1, 0, $true, $true, 1, $true, $true, $false)
    } catch {
        $doc.SaveAs2([ref]$plainPath, [ref]17)
    }
    Write-Step "PDF exported (Word: last character on page $pages, ComputeStatistics $statPages)"
    $pdfPages = Get-PdfPageCount $pdfTmp
    if ($pdfPages -gt 0 -and $pdfPages -ne $pages) {
        Add-Warning "Word placed the last character on page $pages but the PDF has $pdfPages page(s); the PDF is what counts, and the heading pages above may be off"
        $pages = $pdfPages
    }
    $wordOk = $true
    $pdfWritten = Copy-Output $pdfTmp $pdfOut 'The PDF'
    if ($KeepDocx) {
        # for the .docx Word would write the name of this machine's Word user as "last saved by"; this stops it
        try { $doc.RemovePersonalInformation = $true } catch { }
        $plainPath = "$docxTmp"
        $doc.SaveAs2([ref]$plainPath, [ref]16)
        $docxWritten = Copy-Output $docxTmp $docxOut 'The .docx'
    }
} catch {
    Add-Problem "Word step failed: $($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))"
} finally {
    # close only what this script opened
    if ($null -ne $doc) {
        try { $doc.Close(0) } catch { }
        try { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($doc) } catch { }
    }
    if ($null -ne $word) {
        try { $word.Quit([ref]0) } catch { try { $word.Quit() } catch { } }
        try { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($word) } catch { }
    }
    $doc = $null; $word = $null
    [GC]::Collect(); [GC]::WaitForPendingFinalizers(); [GC]::Collect()
    # If a Word process that appeared when this script started Word is still there after a
    # while, end it - but only if it has no window, as a Word that a person opened has one.
    foreach ($id in $minePids) {
        $gone = $false
        for ($k = 0; $k -lt 20; $k++) {
            if (-not (Get-Process -Id $id -ErrorAction SilentlyContinue)) { $gone = $true; break }
            Start-Sleep -Milliseconds 250
        }
        if (-not $gone) {
            $pr = Get-Process -Id $id -ErrorAction SilentlyContinue
            if ($pr -and $pr.MainWindowHandle -eq [IntPtr]::Zero) { try { Stop-Process -Id $id -Force -ErrorAction Stop } catch { } }
        }
    }
    if (-not $keepScratch) { try { Remove-Item -LiteralPath $Scratch -Recurse -Force -ErrorAction Stop } catch { } }
}

# ---- report ----------------------------------------------------------------------------------
if ($wordOk) {
    if ($pdfWritten) { "pdf:  wrote $pdfOut (" + ('{0:N0} KB)' -f ((Get-Item -LiteralPath $pdfOut).Length / 1KB)) }
    if ($docxWritten) { "docx: wrote $docxOut (" + ('{0:N0} KB)' -f ((Get-Item -LiteralPath $docxOut).Length / 1KB)) }
    $perPage = 0
    if ($pages -gt 0) { $perPage = [int]($wordCount / $pages) }
    "  paper $Paper, margins $MarginCm cm, text column " + ('{0:N1}' -f ($colW * 2.54 / 72)) + " cm wide; $pages page(s), $wordCount words, about $perPage words a page"
    foreach ($a in $script:Anchors) {
        if ($a.Kind -eq 'img' -and $a.PlacedW) { "  picture {0}: {1:N1} x {2:N1} cm ({3:N0}% of the text column)" -f $a.File, ($a.PlacedW * 2.54 / 72), ($a.PlacedH * 2.54 / 72), (100 * $a.PlacedW / $colW) }
    }
    if ($script:PlainLinks.Count -gt 0) { "  relative links left as plain text in the PDF: " + (($script:PlainLinks.Keys | Sort-Object) -join ', ') }
    'headings (page each starts on):'
    foreach ($h in $headingRows) { "  page {0,2}  {1} {2}" -f $h.Page, ('#' * $h.Level), $h.Text }
}
foreach ($w in $script:Warnings) { "WARNING: $w" }
foreach ($p in $script:Problems) { "PROBLEM: $p" }

if ($wordOk) {
    # check 1: page limit
    $fill = ''
    if ($lastTop -ge 0) { $fill = '; the last page is {0:N0}% full' -f ([Math]::Min(100, 100 * ($lastTop + $linePitch - $margin) / $textH)) }
    if ($pages -le $MaxPages) {
        "CHECK page limit: PASS - $pages page(s), limit $MaxPages ($($MaxPages - $pages) to spare$fill)"
    } else {
        "CHECK page limit: FAIL - $pages pages, limit $MaxPages ($($pages - $MaxPages) over$fill)"
        $exitCode = 1
    }
    # check 2: the summary fits on page 1
    if ($breakCount -gt 0) { $what = 'the text before the first page break' } else { $what = 'the report has no <!-- pagebreak --> marker, so all of it counts as the summary; it' }
    $used = -1
    if ($summaryTop -ge 0) { $used = $summaryTop + $linePitch - $margin }
    if ($summaryPage -le 1) {
        $room = ''
        if ($used -ge 0) { $room = ', {0:N0}% of the way down (room for about {1:N0} more lines)' -f ([Math]::Min(100, 100 * $used / $textH)), [Math]::Max(0, [Math]::Floor(($textH - $used) / $linePitch)) }
        "CHECK one-page summary: PASS - $what ends on page 1$room"
    } else {
        $over = ''
        if ($used -ge 0) { $over = ': about {0:N0} lines too long' -f [Math]::Ceiling((($summaryPage - 2) * $textH + $used) / $linePitch) }
        "CHECK one-page summary: FAIL - $what runs on to page $summaryPage$over"
        $exitCode = 1
    }
}
if ($script:Problems.Count -gt 0) { $exitCode = 2 }
if ($exitCode -eq 0) { 'build_report: OK' } elseif ($exitCode -eq 1) { 'build_report: built, but a check FAILED' } else { 'build_report: NOT built properly, see PROBLEM lines' }
exit $exitCode
