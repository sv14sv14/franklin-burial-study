# Downloads every public source for the project into raw/<source>/.
# Re-running skips files that already exist and are non-trivial in size.
# Usage: powershell -File scripts\download_sources.ps1 [-Only text|pdf|all]
#   text = everything except the PDFs (about 150 MB with the page-level OCR files)
#   pdf  = the PDFs only (about 320 MB)
param(
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [ValidateSet('all', 'text', 'pdf')][string]$Only = 'all'
)

$raw = Join-Path $Root 'raw'
$ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) research-downloader'
$ia = 'https://archive.org/download'

# dir, file, url
$sources = New-Object System.Collections.Generic.List[object]
$sources.Add(@('mcclintock_voyage_of_the_fox_1859', 'pg37669.txt', 'https://www.gutenberg.org/ebooks/37669.txt.utf-8'))
$sources.Add(@('gilder_schwatkas_search_1881', 'pg6594.txt', 'https://www.gutenberg.org/ebooks/6594.txt.utf-8'))

# archive.org books: folder, item id, file prefix, PDF file name
$iaItems = @(
    @('nourse_hall_second_arctic_expedition_1879', 'narrativeofsecon00hall', 'narrativeofsecon00hall', 'narrativeofsecon00hall.pdf'),
    @('hall_arctic_researches_1865', 'arcticresearches00hall', 'arcticresearches00hall', 'arcticresearches00hall_bw.pdf'),
    @('rae_melancholy_fate_1854', 'melancholyfateof00raej', 'melancholyfateof00raej', 'melancholyfateof00raej_bw.pdf'),
    @('admiralty_further_papers_1855', 'furtherpapersrel00grea', 'furtherpapersrel00grea', 'furtherpapersrel00grea.pdf'),
    @('klutschak_als_eskimo_1881_german', '11630511bsb', '11630511bsb', '11630511bsb_text.pdf'),
    @('amundsen_north_west_passage_1908', 'roaldamundsensth01amun', 'roaldamundsensth01amun', 'roaldamundsensth01amun_bw.pdf'),
    @('amundsen_north_west_passage_1908', 'roaldamundsensth02amun', 'roaldamundsensth02amun', 'roaldamundsensth02amun_bw.pdf'),
    @('rasmussen_across_arctic_america_1927', 'acrossarcticamer006641mbp', 'acrossarcticamer006641mbp', 'acrossarcticamer006641mbp.pdf'),
    @('burwash_canadas_western_arctic_1931', '31761119728962', '31761119728962', '31761119728962.pdf'),
    # Copyright status unclear: held for private research only, at the user's request (2026-12-23).
    @('rasmussen_netsilik_eskimos_1931', 'netsilikeskimoss00rasm', 'netsilikeskimoss00rasm', 'netsilikeskimoss00rasm.pdf')
)
foreach ($it in $iaItems) {
    # _hocr_searchtext + _hocr_pageindex are what convert_to_text.ps1 reads.
    # _djvu.txt is the plain OCR dump; _djvu.xml is an older, independent OCR pass kept as a
    # second reading for doubtful words; _page_numbers.json is archive.org's own page guess
    # (unreliable, kept for reference); _scandata.xml describes the scan leaves.
    foreach ($suf in '_djvu.txt', '_hocr_searchtext.txt.gz', '_hocr_pageindex.json.gz', '_page_numbers.json', '_scandata.xml', '_djvu.xml') {
        $sources.Add(@($it[0], "$($it[2])$suf", "$ia/$($it[1])/$($it[2])$suf"))
    }
    $sources.Add(@($it[0], $it[3], "$ia/$($it[1])/$($it[3])"))
}
$sources.Add(@('klutschak_als_eskimo_1881_german', 'alseskimounterd00klutgoog_djvu.txt', "$ia/alseskimounterd00klutgoog/alseskimounterd00klutgoog_djvu.txt"))
foreach ($f in '196528_djvu.txt', '196528_djvu.xml', '196528_scandata.xml', '196528.pdf') {
    $sources.Add(@('schwatka_ags_chickering_hall_1880', $f, "$ia/jstor-196528/$f"))
}
# Polar Record (Taichman 2024): Cambridge Core blocks scripts, so the text comes from the
# PubMed Central author manuscript. The 2023 "pillar" paper is not in PMC: the user supplied the PDF by hand.
$sources.Add(@('polar_record_franklins_cemented_tomb_2023', 'PMC11233116_fulltext.xml', 'https://eutils.ncbi.nlm.nih.gov/entrez/eutils/efetch.fcgi?db=pmc&id=11233116&rettype=xml'))
$sources.Add(@('hobson_report_1859_stenton_2014', 'stenton_2014_arctic_67-4_hobson_report.pdf', 'https://journalhosting.ucalgary.ca/index.php/arctic/article/download/67468/51375'))
# Arctic (open access). Text is made with scripts\convert_pdf_with_word.ps1.
$sources.Add(@('learmonth_franklin_relics_1948', 'learmonth_1948_arctic_1-2.pdf', 'https://journalhosting.ucalgary.ca/index.php/arctic/article/download/67057/50970'))
$sources.Add(@('keenleyside_final_days_1997', 'keenleyside_1997_arctic_50-1.pdf', 'https://journalhosting.ucalgary.ca/index.php/arctic/article/download/64145/48080'))
$sources.Add(@('stenton_boat_place_burial_2015', 'stenton_2015_arctic_68-1.pdf', 'https://journalhosting.ucalgary.ca/index.php/arctic/article/download/67496/51403'))
$sources.Add(@('stenton_boat_places_2017', 'stenton_park_2017_arctic_70-2.pdf', 'https://journalhosting.ucalgary.ca/index.php/arctic/article/download/67687/51583'))
$sources.Add(@('thacher_salvaging_2018', 'thacher_2018_arctic_71-4.pdf', 'https://journalhosting.ucalgary.ca/index.php/arctic/article/download/67783/51679'))
$sources.Add(@('stenton_kungearkbeearu_2024', 'stenton_park_2024_arctic_76-4.pdf', 'https://journalhosting.ucalgary.ca/index.php/arctic/article/download/78992/57312'))
$sources.Add(@('stein_gibson_peglar_2024', 'stein_2024_arctic_77-1.pdf', 'https://journalhosting.ucalgary.ca/index.php/arctic/article/download/79503/57507'))
$sources.Add(@('lentz_fox_documentary_trail_2003', 'lentz_2003_arctic_56-2.pdf', 'https://journalhosting.ucalgary.ca/index.php/arctic/article/download/63672/47608'))
$sources.Add(@('hickey_route_1993', 'hickey_1993_arctic_46-1.pdf', 'https://journalhosting.ucalgary.ca/index.php/arctic/article/download/64380/48315'))
$sources.Add(@('stenton_cast_iron_site_2020', 'stenton_park_2020_arctic_73-1.pdf', 'https://journalhosting.ucalgary.ca/index.php/arctic/article/download/69830/53949'))

$sources.Add(@('dyke_savelle_kwi_sea_level_2009', 'dyke_savelle_2009_arctic_62-4.pdf', 'https://journalhosting.ucalgary.ca/index.php/arctic/article/download/63232/47170'))
# McClintock 1859: the UCLA scan lacks the folding map; the Natural History Museum copy has it (leaf 499)
$sources.Add(@('mcclintock_voyage_of_the_fox_1859_scan', 'voyageoffoxinarc00mcli_0.pdf', "$ia/voyageoffoxinarc00mcli_0/voyageoffoxinarc00mcli_0.pdf"))
$sources.Add(@('mcclintock_voyage_of_the_fox_1859_nhm_map', 'voyageoffoxinarc59mccl_leaf499.jpg', "$ia/voyageoffoxinarc59mccl/page/leaf499_s1.jpg"))
foreach ($s in $sources) {
    $isPdf = $s[1] -like '*.pdf'
    if ($Only -eq 'text' -and $isPdf) { continue }
    if ($Only -eq 'pdf' -and -not $isPdf) { continue }
    $dir = Join-Path $raw $s[0]
    New-Item -ItemType Directory -Force $dir | Out-Null
    $out = Join-Path $dir $s[1]
    if ((Test-Path $out) -and ((Get-Item $out).Length -gt 500)) { "SKIP  $($s[0])\$($s[1])"; continue }
    $code = & curl.exe -sS -L -A $ua --retry 4 --retry-all-errors --max-time 3000 -o $out -w '%{http_code}' $s[2]
    $len = if (Test-Path $out) { (Get-Item $out).Length } else { 0 }
    if ($code -ne '200') {
        "FAIL  $code  $($s[0])\$($s[1])  $($s[2])"
        if (Test-Path $out) { Remove-Item $out -Confirm:$false }
    } else {
        "OK    {0,12:N0}  {1}\{2}" -f $len, $s[0], $s[1]
    }
}
