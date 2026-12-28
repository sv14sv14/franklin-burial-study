# Franklin burial location project — brief

Long-term research project. Question: where is Sir John Franklin most likely buried?

Franklin died 11 June 1847 while HMS *Erebus* and HMS *Terror* were beset in the ice of
Victoria Strait, off the northwest coast of King William Island. The ships were deserted on
22 April 1848. Source for both dates: the Victory Point Note (see rule 2).

## Goal

A **ranked list of candidate burial zones**, each with its evidence and reasoning. Three
families of hypothesis must stay on the list until evidence removes them:

1. Land burial (grave, vault or cairn on King William Island or nearby).
2. Sea burial through the ice in Victoria Strait.
3. Body kept aboard *Erebus* (and so carried to wherever it happened to the ship).

**Never a single answer.** Output is always zones with relative likelihood. Single sites may
be ranked inside the zones as a second view (rule 1), but no one point is offered as the grave.

## Rules

1. **Zones are the ranking; no pin is the answer.** Every deliverable ranks zones and states
   the reasoning and the uncertainty for each. Single sites may be ranked and shown as
   numbered pins as a second view of the same scores (the user's decision, 2026-12-28),
   on four conditions: the zones stay in the deliverable and stay the ranking; a site is the
   ground within a stated distance of a position, not a point; each site gives its relative
   score, its zone and how far its rank moves across the stress test; and no site is ever
   offered as the grave.
2. **The Victory Point Note has a known date error.** It says the 1846-47 winter was spent
   at Beechey Island. That is wrong: the Beechey Island winter was 1845-46. The winter of
   1846-47 was spent beset off northwest King William Island. Never repeat the note's error;
   when quoting the note, flag it.
3. **Inuit testimony is weighted heavily.** Inuit testimony correctly located both wrecks.
   But always record whether each account is **firsthand** (the informant saw it) or
   **secondhand** (the informant is repeating what others said). If the source does not make
   this clear, record it as `unclear`, never guess.
4. **Every claim cites source and page.** No source and page, no claim.
5. **Never invent coordinates.** Coordinates are copied from a cited source, or they are
   marked as estimates (`estimate`) with the basis for the estimate stated.
6. **Track every area already searched** so it can be excluded. Record who searched, when,
   what ground they covered, the conditions (snow cover matters: a search over snow is weak
   evidence of absence), and what they found. Keep this in `data/searched_areas.csv`.

## Working conventions

- Page citations in `data/evidence.csv` use the printed page number of the edition held in
  `raw/` where the text preserves it. Where it does not (Project Gutenberg plain text has no
  page numbers), cite chapter plus the line number in the matching file in `text/`, in the
  form `ch. XV; text L5421`. Say which form is used in the `page` column.
- `exact_quote` must be copied verbatim from the file in `text/`. OCR errors are left as they
  are in the quote and corrected, if needed, only in `notes`.
- Place names are recorded as written in the source (`place_name_as_written`) and separately
  as a modern identification (`modern_location_estimate`), which is always an estimate unless
  a source fixes it.
- An account relayed through an interpreter and then written down by an explorer is still
  classed by what the informant personally witnessed. The chain of transmission goes in
  `notes`.
- Later interpretation (Woodman, Potter, Stenton and others) is kept apart from the primary
  record. Do not let a modern author's reading overwrite what the source says.

## evidence.csv protocol

Columns: `id, source, page, year_recorded, informant, firsthand_or_secondhand,
place_name_as_written, modern_location_estimate, exact_quote, features_described, notes`.

- `source` is a key from `data/sources.csv` (which gives the full citation and the text file).
- `page` is `p. 398; text L12345` for paged books, `p. 398 (inferred); text L...` where the
  text file marks the number as inferred, `unnumbered (leaf 12); text L...` for unnumbered
  leaves, `ch. XV; text L5421` for the Gutenberg texts. `text L` is the line in the file in
  `text/` where the quote starts.
- `year_recorded` is the year the observation was made or the testimony taken down, not the
  year of publication.
- `informant` is the person whose knowledge it is, named as the source writes it. For a
  searcher's own find: `Schwatka (own observation)`.
- `firsthand_or_secondhand` is `firsthand`, `secondhand` or `unclear`, judged by whether the
  informant personally saw what is described. A fourth value, `inference`, marks rows that
  are not testimony at all: a searcher's or author's own conjecture, opinion or analysis.
  Inference rows are kept because they shaped later searches, but they are never weighed as
  evidence of what was seen.
- `exact_quote` is one contiguous passage copied verbatim from the text file, OCR errors and
  all. No ellipses, no silent corrections.
- `modern_location_estimate` is words, not coordinates, and ends with `(estimate)` unless the
  source itself fixes the place.
- `features_described` starts with the type (grave, vault, cairn, camp, boat place, body,
  death of officer, ship, sea burial ...) and then lists the physical details.
- `notes` holds the chain of transmission (interpreter, who told whom), doubts, OCR
  corrections, and cross-references to other rows.

- Hobson 1859 is the exception on pages: its text file has no page breaks, so the journal
  page (511-522) is read from the PDF in `raw/`.
- Ids are permanent: `E0001`-`E0923` and `S001`-`S267` were assigned on 2026-12-23. New rows
  take the next free id. Never renumber, and never reuse the id of a deleted row.

Run `scripts/verify_evidence.ps1` after every edit (add `-Csv data\searched_areas.csv` for
the other table). It checks every quote against the text file and every page against the
page marker. A row that fails is not evidence yet.

`data/searched_areas.csv` uses: `id, source, page, year_searched, searcher, area_as_written,
modern_location_estimate, season_and_conditions, method, what_was_found, exact_quote, notes`.

## Folders

| Folder | Holds |
|---|---|
| `raw/` | Sources exactly as downloaded, one subfolder per source. Never edited. |
| `text/` | Clean plain-text versions of the sources, one file per source. |
| `data/` | `evidence.csv`, `searched_areas.csv`, and other structured tables. |
| `gis/` | Spatial data: zones, searched areas, DEM tiles, ice charts. |
| `notes/` | Working notes, `todo.md`, source log. `progress.md` holds the state of the work and the next steps: read it at the start of a session and update it at the end. |
| `scripts/` | Scripts used to download and clean sources. |
| `results/` | Tables made from the scoring for readers: `ranked_sites.csv`, the ranked list of individual sites asked for by the user on 2026-12-28 (a second view of the scores; the zones stay the ranking), the rank of each site in every run of the stress test, and `top10_site_searches.csv`, the search record of the ten best sites. Made by `scripts/build_ranked_sites.ps1`. |
| `docs/` | The finished product for the public: map page, report, public copies of the tables. Made by scripts, except `report.md`, which is the report's text. The public tables keep a verbatim quote only for sources that `data/public_quote_policy.csv` opens. |

## Environment note

This machine has no Python, Node or pdftotext. Scripts are PowerShell 5.1. PDF text comes
from archive.org OCR files or publisher HTML, not from local PDF extraction.
