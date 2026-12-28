# Where is Sir John Franklin buried?

A research project that ranks the ground on north-west King William Island by how likely it is
to hold the grave of Sir John Franklin, who died on 11 June 1847 while HMS *Erebus* and HMS
*Terror* were held in the ice of Victoria Strait.

The answer is a **ranked list of zones**, each with its evidence and its doubts. It is never a
single spot, and the scores are relative, not probabilities.

**Author:** Scott Vaughan

**Interactive map:** <https://sv14sv14.github.io/franklin-burial-study/>

## The findings in brief

- **Three possibilities remain open:** a grave on land, a burial through the ice, or the body
  kept aboard *Erebus*. Nothing in the sources removes any of them. Only the first can be
  ranked on a map; the other two are set aside, not ruled out.
- **First lead: the northern block,** the coast from Cape Maria Louisa round Cape Felix to Cape
  Sidney. It holds 38% of the score on 9% of the land scored, and its core at Cape Felix is the
  highest-scoring ground.
- **Second lead: the coast from Cape Maria Louisa to Crozier's Landing,** by Victory Point. It
  holds 20% of the score and scores as much per square kilometre as the block.
- **The block leads on geography more than on testimony.** It is the nearest land to the ships,
  has the most suitable ground and can be seen from the sea ice. No account of a burial names
  Cape Felix, and the one close search made for this grave there, in 1879, found nothing.
- Nothing here has been checked on the ground.

## The top 20 individual sites

The ranking above is by zone, and the zones are what holds up. This table is a second view of
the same scores, asked for by the author: the single positions that score best. The full list,
with coordinates, searches and the evidence behind each position, is
[`results/ranked_sites.csv`](results/ranked_sites.csv). The same sites are the numbered pins
of the interactive map.

**Read it with these in mind.**

- **A site is the ground within 1 km of a position,** about 3 square kilometres. Its score is
  the share of the whole score that lies on that ground. It is a relative score, not a
  probability.
- **No single site is offered as the grave.** Each holds a few per cent of the score at most.
- **The rank of a single site moves much more than the rank of a zone.** The last column says
  how far across the runs of the stress test, and the paragraph under the table gives the
  counts.
- **Two kinds of position are ranked together:** every position in the project's gazetteer of
  places that falls on scored ground, and the best-scoring ground of the northern block and of
  the east coast area (the 25 and the 10 best discs of 1 km radius, none overlapping). The 10
  best discs of the rest of the grid were added, because without them the list left out ground
  on the coast north of Victory Point that outscores most of it.
- **The coordinates are of two kinds.** A named place has the position its source or the
  Canadian Geographical Names Database gives, or an estimate worked out from a source; the
  column `position_basis` of the full list says which, with source and page. "Ground ..." is
  the centre of a 500 m square of the scoring grid: an estimate that says where the model's
  score is highest, not a place anyone reported.
- The score uses the ships' position of 28 May 1847 as the Victory Point Note prints it. The
  same entry of the Note wrongly puts the winter of 1846-47 at Beechey Island; that winter was
  1845-46.
- Nothing here has been checked on the ground. Treat every position as protected ground: do
  not dig or collect, and find out what permits and community agreements apply before going.

<!-- top20:start -->
| Rank | Site | Lat | Long | Zone | Share of score | Lifted by | Searched | Rank across the stress test |
|---|---|---|---|---|---|---|---|---|
| 1 | Ground 1 km north-east of Cape Felix camp | 69.8886 | -97.9986 | N1 | 3.4% | testimony, distance, terrain | yes, clear ground | rank varies 1 to 29 (middle run 1); top 20 in 115 of 116 runs |
| 2 | Ground 2 km south-east of Cape Felix | 69.8921 | -97.9257 | N1 | 3.0% | testimony, distance, terrain | yes, clear ground | rank varies 2 to 41 (middle run 5); top 20 in 111 of 116 runs |
| 3 | Cape Felix camp, NlLf-7 (position 4 of 4) * | 69.8874 | -97.9870 | N1 | 3.0% | testimony, terrain, distance | yes, clear ground | rank varies 1 to 43 (middle run 3); top 20 in 110 of 116 runs |
| 4 | Ground 3 km north of cairn near Victory Point | 69.7023 | -98.2733 | S1 | 2.7% | testimony, terrain, visibility | yes, clear ground | rank varies 1 to 40 (middle run 5); top 20 in 102 of 116 runs |
| 5 | Ground 4 km east of Cape Felix | 69.8858 | -97.8580 | N1 | 2.6% | testimony, terrain, distance | yes, clear ground | rank varies 2 to 49 (middle run 8); top 20 in 101 of 116 runs |
| 6 | Ground at Victory Point | 69.6664 | -98.2859 | S1 | 2.3% | testimony, visibility, terrain | yes, clear ground | rank varies 1 to 48 (middle run 9); top 20 in 91 of 116 runs |
| 7 | Cape Felix camp, NlLf-7 (position 1 of 4). Also put here: Schwatka's seven-foot pillar near Cape Felix * | 69.8807 | -98.0132 | N1 | 2.3% | testimony, distance, terrain | yes, clear ground | rank varies 3 to 35 (middle run 9); top 20 in 99 of 116 runs |
| 9 | Ground 1 km south of Cape Felix camp * | 69.8716 | -98.0195 | N1 | 2.1% | testimony, distance, terrain | yes, clear ground | rank varies 3 to 34 (middle run 9); top 20 in 95 of 116 runs |
| 10 | Ground 2 km north-east of Cape Jane Franklin | 69.6109 | -98.3086 | S2 | 2.0% | testimony, terrain, visibility | yes, clear ground | rank varies 1 to 57 (middle run 21); top 20 in 56 of 116 runs |
| 11 | Ground 2 km south-west of Schwatka's seven-foot pillar near Cape Felix | 69.8447 | -98.0457 | N2 | 1.9% | testimony, distance, visibility | yes, clear ground | rank varies 4 to 29 (middle run 10); top 20 in 103 of 116 runs |
| 12 | Ground 6 km south-east of Cape Felix | 69.8714 | -97.8244 | N3 | 1.8% | testimony, terrain, distance | weakly | rank varies 5 to 59 (middle run 19); top 20 in 61 of 116 runs |
| 13 | Victory Point. Also put here: Su-pung-er's stone-covered place; Bayne and Jamme's cemented vault * | 69.6667 | -98.3000 | S2 | 1.7% | testimony, visibility, distance | yes, clear ground | rank varies 2 to 60 (middle run 16); top 20 in 73 of 116 runs |
| 16 | Cape Felix camp, NlLf-7 (position 2 of 4) * | 69.8623 | -98.0276 | N1 | 1.7% | testimony, distance, terrain | yes, clear ground | rank varies 6 to 37 (middle run 15); top 20 in 79 of 116 runs |
| 17 | Ground 5 km north-east of Cape Maria Louisa | 69.7838 | -98.1780 | N2 | 1.6% | terrain, testimony, distance | yes, clear ground | rank varies 1 to 47 (middle run 11); top 20 in 93 of 116 runs |
| 18 | cairn near Victory Point (position 1 of 2) * | 69.6750 | -98.3015 | S1 | 1.5% | testimony, visibility, distance | yes, clear ground | rank varies 2 to 62 (middle run 21); top 20 in 52 of 116 runs |
| 19 | Ground 2 km north of Irving's grave | 69.6476 | -98.2780 | S2 | 1.5% | testimony, visibility, terrain | yes, clear ground | rank varies 6 to 54 (middle run 21); top 20 in 48 of 116 runs |
| 20 | Ground at Crozier's Landing | 69.6279 | -98.2882 | S2 | 1.5% | testimony, terrain, visibility | yes, clear ground | rank varies 4 to 58 (middle run 26); top 20 in 39 of 116 runs |
| 21 | Ground 3 km south of Cape Maria Louisa | 69.7193 | -98.2527 | S1 | 1.4% | testimony, visibility, distance | yes, clear ground | rank varies 9 to 37 (middle run 21); top 20 in 56 of 116 runs |
| 22 | Schwatka's seven-foot pillar near Cape Felix (position 1 of 2) * | 69.8599 | -98.0160 | N1 | 1.4% | testimony, distance, terrain | yes, clear ground | rank varies 7 to 47 (middle run 20); top 20 in 58 of 116 runs |
| 23 | Ground 1 km north of cairn near Victory Point * | 69.6852 | -98.2938 | S1 | 1.4% | testimony, visibility, distance | yes, clear ground | rank varies 5 to 59 (middle run 26); top 20 in 37 of 116 runs |

The full list has 239 positions. 90 lie on scored ground and are ranked; the other 149 cannot be scored (outside the grid, at sea, or standing for a whole region) and are listed without a rank, with the reason. The twenty above lie in N1, N2, N3, S1, S2. The best of them holds 3.356% of the score and is ranked first in 65 of the 116 runs counted (58 settings of the stress test for each of the two runs). None of the twenty stays in the top 20 in every run; 3 stay there in at least nine runs in ten. Ranks are those of the full list: a number is skipped where several entries share one position. The ranking is among the listed positions only. In every one of the 116 runs the best-scoring kilometre of the whole grid is one of them or overlaps one.
<!-- top20:end -->

`*` shares ground with a line above it: the two positions are less than 2 km apart. "Lifted
by" names the factors that score above the grid's average there, the strongest first; the
full list gives the evidence for each with source and page. "Searched" is whether a search on
record covered the ground, and how well: a search over snow is weak evidence that nothing is
there. The rank of every site in every run is in
[`results/site_ranks_by_variation.csv`](results/site_ranks_by_variation.csv).

## Why the north: distance from the ships

<!-- distance10:start -->
The distance factor measures from the ships' position as the Victory Point Note prints it in its entry of 28 May 1847: 70°05′N 98°23′W (McClintock 1859, ch. XV; text L7136; evidence row E0114), used as printed. That is two weeks before Franklin died on 11 June 1847 (the Note's entry of 1848: McClintock 1859, ch. XV; text L7200; E0118); how far the ice carried the ships in between is not known. The entry of 1847 wrongly puts the winter of 1846-47 at Beechey Island; that winter was 1845-46.

The factor is exp(-(d - 25.1) / 40): d is the distance in kilometres from the ships to a 500 m cell, and 25.1 km is the distance to the nearest land of the grid (at Cape Felix). The nearest ground scores 1.00 and ground 40 km farther scores 0.37. The fall-off of 40 km is a judgement: no source fixes it.

| Rank | Site | Lat, Long | Distance from the ships | Distance factor | Rank with the factor switched off | Zone |
|---|---|---|---|---|---|---|
| 1 | Ground 1 km north-east of Cape Felix camp | 69.8886, -97.9986 | 26.1 km | 0.97 | 4 | N1 |
| 2 | Ground 2 km south-east of Cape Felix | 69.8921, -97.9257 | 27.5 km | 0.94 | 5 | N1 |
| 3 | Cape Felix camp, NlLf-7 (position 4 of 4) | 69.8874, -97.9870 | 26.5 km | 0.97 | 6 | N1 |
| 4 | Ground 3 km north of cairn near Victory Point | 69.7023, -98.2733 | 42.6 km | 0.65 | 1 | S1 |
| 5 | Ground 4 km east of Cape Felix | 69.8858, -97.8580 | 29.7 km | 0.89 | 7 | N1 |
| 6 | Ground at Victory Point | 69.6664, -98.2859 | 46.5 km | 0.58 | 3 | S1 |
| 7 | Cape Felix camp, NlLf-7 (position 1 of 4) | 69.8807, -98.0132 | 26.6 km | 0.97 | 16 | N1 |
| 7 | Schwatka's seven-foot pillar near Cape Felix (position 2 of 2) | 69.8807, -98.0132 | 26.6 km | 0.97 | 16 | N1 |
| 9 | Ground 1 km south of Cape Felix camp | 69.8716, -98.0195 | 27.3 km | 0.94 | 19 | N1 |
| 10 | Ground 2 km north-east of Cape Jane Franklin | 69.6109, -98.3086 | 52.6 km | 0.50 | 2 | S2 |

The distance is the great-circle distance from the ships' position to the site's own coordinates, on the sphere the scoring uses (radius 6,371 km); on the WGS84 ellipsoid it comes out about 0.4% longer. The factor is the average over the ground within 1 km of the site, weighted by score. Entries with the same coordinates share a rank (rank 7).

**What the table shows.** 7 of the 10 entries are in the northern block (N1). They lie 26.1 to 29.7 km from the ships, at most 4.6 km beyond the nearest land, and keep 0.89 to 0.97 of the factor. The other 3, in S1 and S2, lie 42.6 to 52.6 km away and keep 0.50 to 0.65.

**How much rests on it.** With the factor switched off (the run `no_distance` of the stress test), 4 of the 7 block entries stay in the top 10 and 3 of the other 3, and first place goes to the ground 3 km north of cairn near Victory Point (S1). Among single sites, the first place of the north rests on this factor: it is the nearest land to the ships. The rank of every site in that run and the others is in [`results/site_ranks_by_variation.csv`](results/site_ranks_by_variation.csv).
<!-- distance10:end -->

## Who has searched the top 10 sites

<!-- searches10:start -->
This is taken from the project's table of searches, [`docs/searched_areas_public.csv`](docs/searched_areas_public.csv): 361 records, of which 181 count as a search of ground. The rest repeat another record, report a plan, a remark, a flight or a visit, or were given no weight for another stated reason.

**How far the table can answer this.** It ties each record to a search zone, not to a track: a circle of 5 km (Cape Felix and the summer camp), or a band 4 or 5 km either side of a stretch of shore, drawn as an estimate from the place names in the source. So it cannot say that a party came within 1 km of a point. What is listed for a site is every record whose zone covers ground within 1 km of it. Sites in the same zone therefore share one record, and a search of a zone is not a search of every kilometre in it.

"Clear of snow" is what the source says of the ground at the time: yes, partly (part snow, or thawing), no (snow-covered) or not stated. It is never guessed.

| Rank | Site | Records | Clear of snow | Partly | Under snow | Not stated | Searched on clear ground by | Of those, covering the position itself |
|---|---|---|---|---|---|---|---|---|
| 1 | Ground 1 km north-east of Cape Felix camp | 21 | 8 | 1 | 8 | 4 | Schwatka 1879 (8 records) | 8 of 8 |
| 2 | Ground 2 km south-east of Cape Felix | 21 | 8 | 1 | 8 | 4 | Schwatka 1879 (8 records) | 8 of 8 |
| 3 | Cape Felix camp, NlLf-7 (position 4 of 4) | 21 | 8 | 1 | 8 | 4 | Schwatka 1879 (8 records) | 8 of 8 |
| 4 | Ground 3 km north of cairn near Victory Point | 27 | 12 | 2 | 4 | 9 | Schwatka 1879 (5 records); Burwash 1930 (6 records); Dyke and Savelle 2006 (1 record) | 2 of 12 |
| 5 | Ground 4 km east of Cape Felix | 21 | 8 | 1 | 8 | 4 | Schwatka 1879 (8 records) | 6 of 8 |
| 6 | Ground at Victory Point | 27 | 12 | 2 | 4 | 9 | Schwatka 1879 (5 records); Burwash 1930 (6 records); Dyke and Savelle 2006 (1 record) | 12 of 12 |
| 7 | Cape Felix camp, NlLf-7 (position 1 of 4) | 21 | 8 | 1 | 8 | 4 | Schwatka 1879 (8 records) | 8 of 8 |
| 7 | Schwatka's seven-foot pillar near Cape Felix (position 2 of 2) | 21 | 8 | 1 | 8 | 4 | Schwatka 1879 (8 records) | 8 of 8 |
| 9 | Ground 1 km south of Cape Felix camp | 21 | 8 | 1 | 8 | 4 | Schwatka 1879 (8 records) | 8 of 8 |
| 10 | Ground 2 km north-east of Cape Jane Franklin | 27 | 12 | 2 | 7 | 6 | Schwatka 1879 (5 records); Burwash 1930 (6 records); Dyke and Savelle 2006 (1 record) | 12 of 12 |

**Flag: none of the 10 is without a search on snow-free ground on record.** For 7 of them (ranks 1, 2, 3, 5, 7 and 9) every such record is of one expedition, Schwatka 1879. For rank 4 the 2 that cover the position itself are of one expedition, Schwatka 1879; the others reach only within 1 km of it. Read the flag with the limit stated above: it is about the zone a site lies in, not about the kilometre round it.

**Ranks 1, 2, 3, 5, 7 and 9** (7 entries, 21 records; search zones: Z01 Cape Felix and the summer camp; Z02 Wall Bay to Victory Point; Z13 North-east coast: Cape Sabine to Cape Felix)

| Who | When | Ground clear of snow? | Method | Records | Sources |
|---|---|---|---|---|---|
| Hobson 1859 | 1859 | no | one spot examined (3), search on foot (3), passing journey (1) | S071, S072, S073, S074, S075, S076, S077 | Hobson 1859 |
| Hobson 1859 | 1859 | not stated | one spot examined (2), passing journey (2) | S078, S079, S080, S098 | Hobson 1859 |
| Schwatka 1879 | 1879 | yes | search on foot (4), one spot examined (3), passing journey (1) | S158, S159, S160, S161, S162, S163, S165, S166 | Gilder 1881 |
| Schwatka 1879 | 1879 | partly | search on foot (1) | S156 | Gilder 1881 |
| Rasmussen 1923 | 1923 | no | passing journey (1) | S359 | Rasmussen 1931 |

Not counted above, because the project's review gives them no weight as a search of this ground: flight (S237, Burwash 1930; S250, Burwash 1930); Inuit visit (testimony) (S113, Inuit visits; S114, Su-pung-er and his uncle); no ground searched (plan, remark or condition) (S106, Modern searchers, not named). They are in the file named below.

**Ranks 4 and 6** (2 entries, 27 records; search zones: Z02 Wall Bay to Victory Point; Z03 Victory Point and Crozier's Landing)

| Who | When | Ground clear of snow? | Method | Records | Sources |
|---|---|---|---|---|---|
| Hobson 1859 | 1859 | no | search on foot (2) | S081, S097 | Hobson 1859 |
| Hobson 1859 | 1859 | not stated | passing journey (2), one spot examined (1) | S078, S079, S080 | Hobson 1859 |
| McClintock 1859 | 1859 | no | search on foot (1) | S058 | McClintock 1859 |
| McClintock 1859 | 1859 | not stated | one spot examined (1), passing journey (1) | S059, S063 | McClintock 1859 |
| Schwatka 1879 | 1879 | yes | search on foot (3), one spot examined (2) | S147, S154, S155, S165, S166 | Gilder 1881 |
| Schwatka 1879 | 1879 | partly | search on foot (2) | S153, S156 | Gilder 1881 |
| Rasmussen 1923 | 1923 | no | passing journey (1) | S359 | Rasmussen 1931 |
| Burwash 1930 | 1930 | yes | search on foot (4), one spot examined (2) | S238, S239, S240, S241, S242, S244 | Burwash 1931 |
| Beattie and Savelle 1982 | 1982 | not stated | one spot examined (1), search on foot (1) | S285, S347 | Stenton 2017; Stenton 2020 |
| Modern searchers, not named | 1983-2017; 1991-2020 (dates of the works cited; field years not given) | not stated | search on foot (2) | S269, S348 | Stenton 2020; Taichman 2023 |
| Dyke and Savelle 2006 | 2006 | yes | search on foot (1) | S360 | Dyke 2009 |

Not counted above, because the project's review gives them no weight as a search of this ground: flight (S237, Burwash 1930; S250, Burwash 1930); no ground searched (plan, remark or condition) (S060, McClintock 1859); told of but not reached (S122, Hall 1869). They are in the file named below.

**Rank 10** (1 entry, 27 records; search zones: Z03 Victory Point and Crozier's Landing; Z04 Cape Jane Franklin, Back Bay and Collinson Inlet)

| Who | When | Ground clear of snow? | Method | Records | Sources |
|---|---|---|---|---|---|
| Hobson 1859 | 1859 | no | passing journey (2), search on foot (2) | S081, S084, S096, S097 | Hobson 1859 |
| McClintock 1859 | 1859 | no | passing journey (1), search on foot (1) | S057, S058 | McClintock 1859 |
| McClintock 1859 | 1859 | not stated | one spot examined (1), passing journey (1) | S059, S063 | McClintock 1859 |
| Schwatka 1879 | 1879 | yes | search on foot (4), one spot examined (1) | S147, S148, S154, S155, S169 | Gilder 1881 |
| Schwatka 1879 | 1879 | partly | search on foot (2) | S152, S153 | Gilder 1881 |
| Rasmussen 1923 | 1923 | no | passing journey (1) | S359 | Rasmussen 1931 |
| Burwash 1930 | 1930 | yes | search on foot (4), one spot examined (2) | S238, S239, S240, S241, S242, S244 | Burwash 1931 |
| Beattie and Savelle 1982 | 1982 | not stated | one spot examined (1), search on foot (1) | S285, S347 | Stenton 2017; Stenton 2020 |
| Modern searchers, not named | 1983-2017; 1991-2020 (dates of the works cited; field years not given) | not stated | search on foot (2) | S269, S348 | Stenton 2020; Taichman 2023 |
| Dyke and Savelle 2006 | 2006 | yes | search on foot (1) | S360 | Dyke 2009 |

Not counted above, because the project's review gives them no weight as a search of this ground: flight (S245, Burwash 1930; S251, Burwash 1930); told of but not reached (S122, Hall 1869). They are in the file named below.

Every record above, with who went, the method and the conditions in full, the zone, and its source and page, is in [`results/top10_site_searches.csv`](results/top10_site_searches.csv) (274 lines: one for each site and record, the records not counted among them).
<!-- searches10:end -->

## Start here

| What | Where |
|---|---|
| **Interactive map**: the score, the zones, every located piece of evidence, the ground searched, the wrecks and the ships' positions. Click a zone or a numbered pin for its evidence and reasoning | **[Open the map](https://sv14sv14.github.io/franklin-burial-study/)** (the file is [`docs/index.html`](docs/index.html)) |
| **Report**, eight pages, with a one-page summary first | [`docs/report.pdf`](docs/report.pdf), as a [web page](https://sv14sv14.github.io/franklin-burial-study/report.html), or the same text as [`docs/report.md`](docs/report.md) |
| **Evidence table**, public copy: 1,192 statements, each with source, page and whether the informant saw it | [`docs/evidence_public.csv`](docs/evidence_public.csv) |
| **Search table**, public copy: 361 records of who searched where, when and in what conditions | [`docs/searched_areas_public.csv`](docs/searched_areas_public.csv) |
| The sources | [`docs/sources.csv`](docs/sources.csv) |

The map is one self-contained file. Download it and open it in a browser, or turn on GitHub
Pages for the `docs/` folder and it opens at the site's address. The empty file
`docs/.nojekyll` tells GitHub Pages to serve the folder exactly as it is.

## How the ranking was made

1. **Evidence.** Every statement that bears on the question was copied word for word into a
   table with its source and page. Each is classed as *firsthand* (the informant saw it),
   *secondhand* (repeating others) or *unclear*. A searcher's or author's own conjecture is
   kept but marked *inference* and given no weight. Every quotation was checked against the
   text by machine.
2. **Searches.** Every search of the ground was logged with its conditions. A search over snow
   is weak evidence that nothing is there.
3. **Scoring.** The land was cut into 500 m squares. Each gets five factors: terrain, distance
   from the ships, fit to the testimony, visibility from the sea ice, and the chance that a
   grave there has been missed by the searches. The score is the five multiplied together.
4. **Stress test.** The scoring was run again under 59 changed settings to see what holds.

Eight settings are judgements with no source behind them. They are listed, each with its
reason and the side run that undoes it, in
[`data/scoring_weights.json`](data/scoring_weights.json) (part `decisions`).

## The rules the project keeps

They are set out in [`CLAUDE.md`](CLAUDE.md). In short:

- Zones are the ranking; no pin is the answer. The table of single sites above and the
  numbered pins of the map are a second view of the same scores. Each site is the ground
  within 1 km of a position, and no site is offered as the grave.
- Every claim cites source and page.
- Inuit testimony is weighted heavily, and always marked firsthand, secondhand or unclear.
- Coordinates are copied from a cited source or marked as estimates, with the basis stated.
- The Victory Point Note has a known error: it puts the winter of 1846-47 at Beechey Island.
  That winter was 1845-46. The error is flagged wherever the Note is quoted.
- Every area already searched is tracked, with its conditions.

## What is in each folder

| Folder | Holds |
|---|---|
| `docs/` | The finished product: map, report, public tables |
| `data/` | The working tables that can be published: the review of every row, the gazetteer of places, the scoring weights, the list of sources |
| `gis/` | Zones, searched areas, positions and where each comes from, the scoring results (`gis/scoring/`), earlier maps |
| `results/` | The ranked list of individual sites (`ranked_sites.csv`), the rank of each in every run of the stress test, and the search record of the ten best (`top10_site_searches.csv`) |
| `scripts/` | Every script used, in PowerShell 5.1 |

## What is not here, and why

- **The sources themselves** (`raw/`, `text/`). Several are in copyright. The public ones can be
  fetched again with `scripts/download_sources.ps1`.
- **The working evidence and search tables** (`data/evidence.csv`, `data/searched_areas.csv`).
  They hold a verbatim quotation for every row. The public copies in `docs/` keep every row and
  every citation, but give the quotation only for sources printed in 1930 or earlier. For later
  sources the `quote_status` column says the quotation is withheld, and `features_described`
  gives the substance in the project's own words. The rule for each source is in
  [`data/public_quote_policy.csv`](data/public_quote_policy.csv).
- **The elevation tiles and the 10 m terrain rasters** (`gis/arcticdem/`, `gis/terrain/*.tif`).
  They are too large. `scripts/download_arcticdem.ps1` and `scripts/build_terrain.ps1` make them
  again.
- **The working notes** (`notes/`): the log of the work, the full write-up of each zone, the
  stress test and the list of what is still to obtain. What the public needs from them is in
  the report and in the panels of the map. Some files here still name a note
  (`stress_test.md`, `ranked_zones.md`, `progress.md`); those are pointers for the people
  doing the work.

Because of this, the checks and the scoring cannot be run from a fresh copy of the repository
without first fetching the sources and rebuilding the working tables. The scripts are included
so that the method can be read.

## Rebuilding (on the machine that holds the full project)

```powershell
powershell -ExecutionPolicy Bypass -File scripts\verify_evidence.ps1
powershell -ExecutionPolicy Bypass -File scripts\build_scores.ps1
powershell -ExecutionPolicy Bypass -File scripts\stress_test_scores.ps1
powershell -ExecutionPolicy Bypass -File scripts\build_ranked_sites.ps1
powershell -ExecutionPolicy Bypass -File scripts\build_public_tables.ps1
powershell -ExecutionPolicy Bypass -File scripts\build_final_map.ps1
powershell -ExecutionPolicy Bypass -File scripts\build_report.ps1
powershell -ExecutionPolicy Bypass -File scripts\check_repository.ps1
```

The last one lists what would be published and stops if a withheld quotation, a personal
detail or an over-large file is among it. Run it before every push.

## Credits for data

- Elevation: Porter, C., et al. (2023), ArcticDEM - Mosaics, Version 4.1, Harvard Dataverse,
  doi:10.7910/DVN/3VDC4W. DEMs created by the Polar Geospatial Center from Maxar imagery.
  CC BY 4.0.
- Coastline: Natural Earth, 1:10 million, public domain.
- Place names: Canadian Geographical Names Database, Natural Resources Canada.
- The written sources are listed in [`docs/sources.csv`](docs/sources.csv). Rights in them stay
  with their owners.

## How it was made

The research, the tables, the scoring and the writing were done with an AI assistant (Claude,
by Anthropic) under the direction of the author, Scott Vaughan. The judgements are recorded so
that they can be challenged: change a line in `data/scoring_weights.json`, run the scoring
again, and see what moves.

## Licence

Copyright 2026 Scott Vaughan.

This work is licensed under the
[Creative Commons Attribution 4.0 International licence](https://creativecommons.org/licenses/by/4.0/)
(CC BY 4.0). The full text is in [`LICENSE`](LICENSE). You may copy, share and adapt the work
for any purpose, as long as you give credit, link to the licence and say what you changed.

Credit it as: Scott Vaughan, *Where is Sir John Franklin buried? Candidate burial zones on King
William Island* (2026), CC BY 4.0.

The licence covers what this project made: the report, the map page, the tables and the
project's own descriptions and classifications in them, the scoring results and the scripts.
It does not cover what belongs to others:

- **Quotations from the written sources** (the `exact_quote` column). Rights in the sources
  stay with their owners.
- **Data from others**, which keeps its own terms: see "Credits for data" above.
