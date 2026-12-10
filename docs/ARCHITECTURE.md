# WorldWrapped — Architecture, Methodology & Reference

This document holds the full technical reference for **WorldWrapped**: data paths and caches, the Shiny vs. standalone HTML delivery matrix, Events lab statistical methodology, News desk indicators and connectors, Your Spotify history matching, Stock market experiments, Explore upload validation, performance benchmarks, and `R CMD check` verification.

---

## Where things live & cache layout

| What | Where | Set with |
|---|---|---|
| Chart dataset | `data-raw/spotify_dataset.parquet` under the working directory (not shipped in the package) | `options(WorldWrapped.data = "...")` or `WORLDWRAPPED_DATA`; `ww_data_path()` shows the active path |
| Caches (bundle, chart days, rendered pages, fetched news, stock index closes) | `tools::R_user_dir("WorldWrapped", "cache")` | `options(WorldWrapped.cache = "...")` or `WORLDWRAPPED_CACHE` |
| Curated events, Explore templates, Guardian snapshot, news source registry | `inst/extdata/{events,examples,news}` | extra event CSVs: `options(WorldWrapped.events = "folder")` or `WORLDWRAPPED_EVENTS` |
| Front end (CSS, JS) | `inst/app/www` | – |
| Raw inputs & build scripts | `data-raw/` (excluded from package build): `news.R` (Guardian CSVs → `articles.csv.gz`), `examples.R` (Spotify JSON templates) | – |
| Media folder (album covers & preview URLs) | `data-raw/media/` in source tree, else `tools::R_user_dir("WorldWrapped", "data")/media` | `options(WorldWrapped.media = "...")` or `WORLDWRAPPED_MEDIA` |

The first start reads the parquet file (with `arrow`) and computes every chapter for every period, every event experiment, and the news desk once (~90 seconds). Subsequent starts take ~2 seconds and never touch the raw rows. Without a chart file, the app runs on a cached synthetic sample and labels it in the UI.

| Cache file | Contents | Rebuilt when |
|---|---|---|
| `worldwrapped.rds` | Every chapter for every period; Events lab (panel, catalogue, results); News desk | Parquet md5 or `WW_BUNDLE_VERSION` changes |
| `chart-days.rds` | Every chart entry as four integers; read only when Shiny lists songs that rose during *your* event | With the bundle |
| `page-shiny.html`, `page-html.html` | Pre-rendered page markup, so requests do not rebuild the tag tree | Bundle or package code changes |
| `news/fetched.csv.gz` | Articles fetched via `ww_news_fetch()` or **Fetch latest** in Shiny | Appended on every fetch; News desk rebuilds at next start |
| `stocks/indexes.csv.gz` | Daily closes of 15 stock indexes (`ww_indexes_fetch()`) | On every fetch; stock experiments rerun at next start |

Force a rebuild with `Rscript tools/build.R --rebuild` or `ww_load_bundle(rebuild = TRUE)`.

---

## Delivery formats & capability matrix

| | Shiny | Standalone HTML |
|---|---|---|
| Entry point | `WorldWrapped::run_app()`, or `shiny::runApp()` (`app.R` calls `ww_app()`) | `Rscript tools/build.R` (`ww_export_html(bundle, file)`) |
| Output | Running Shiny server | `dist/worldwrapped.html` (~5.1 MB without embedded covers; ~7 MB with covers) |
| Front end | `inst/app/www/css/worldwrapped.css` + `js/{engine,eda-engine,you-engine,worldwrapped,events,news,you,stocks,explore}.js` as one `htmlDependency` | The exact same files, inlined |
| Data | Periods & event catalogue embedded; countries, song records, search, events panel & song catalogue served on demand | Everything embedded as JSON (events panel & song catalogue decoded lazily on first use) |

Capability matrix (taiga DLV-21):

| Capability | Shiny | HTML |
|---|---|---|
| Runs without a server, offline, e-mailable | – | ✓ |
| Search every song of the period (~23,000) | ✓ (server) | ~800 embedded songs per period |
| A song's country-by-country history | Every song | Every song listed on the page |
| Countries, periods, themes, story deck, journey | ✓ | ✓ |
| Events lab: test any event (curated, news, or custom) | ✓ | ✓ (runs in browser) |
| Songs that rose during *custom* events | ✓ (server, any baseline) | – (catalogue events only, 28-day baseline) |
| Custom events: create, edit, import/export CSV, share link | ✓ (browser storage) | ✓ (browser storage) |
| Explore: upload CSV/JSON and compare with charts | ✓ (checked in browser + server; 1 MB chunks) | ✓ (checked in browser; never leaves device) |
| News desk: stories, coverage indicators, story sheets | ✓ | ✓ |
| News desk: fetch latest articles from sources | ✓ ("Fetch latest") | – (snapshot) |
| You: read Spotify history & compare with charts | ✓ (read in browser; server sends song catalogue only) | ✓ (read in browser) |
| You: query news sources for your listening years | ✓ ("Find the news of my years") | – (uses snapshot news) |
| Stock markets: crashes tested as events | ✓ | ✓ |
| Stock markets: 15-index experiments | ✓ (after "Fetch index data") | ✓ (when built with fetched data) |
| Album covers & 30-second previews | ✓ (served locally / stored preview URLs) | ✓ (top 150 covers embedded, others linked) |
| Save as standalone HTML / Print PDF | ✓ ("Save" in nav) / browser print | Built-in / print stylesheet |

> **Quarto:** The page is already a host-safe fragment (namespaced `.ww` CSS, ASCII assets, JSON payload), making `taiga::taiga_export_quarto()` a straightforward next step.

---

## Code architecture

```text
data-raw/spotify_dataset.parquet   (or options(WorldWrapped.data = ...))
  ├─ R/data.R        ww_read_charts(), ww_prepare()          clean rows (Global Top 50 → GLOBAL)
  ├─ R/analysis.R    ww_build_bundle()                        every chapter, for every period
  ├─ R/events.R      ww_build_events()                        country-day panel, catalogue, event tests
  │    ├─ inst/extdata/events/*.csv                           64 curated events
  │    └─ R/news.R   ww_news_episodes(), ww_news_events()     26 news spike events
  ├─ R/you.R         ww_build_catalogue()                     23,197 charted songs for matching
  ├─ R/media.R       ww_media_fetch(), ww_media_payload()     covers & 30s preview URLs
  ├─ R/stocks.R      ww_build_stocks()                        15-index market experiments
  ├─ R/news_desk.R   ww_build_news()                          stories, indicators, chart reactions
  │    ├─ inst/extdata/news/articles.csv.gz                   Guardian snapshot (10,880 articles)
  │    ├─ <cache>/news/fetched.csv.gz                         live fetched articles
  │    └─ inst/extdata/news/sources.csv                       19-source registry
  └─ R/cache.R       ww_load_bundle()                         MD5-keyed cache
        ├─ R/page.R + R/mod_*.R   ww_page_html(bundle, mode)  shared markup (cached)
        └─ R/delivery.R           ww_payload() -> JSON        taiga_json_script
              ├─ Shiny:  ww_app() + ww_server(): input$ww_msg -> handler -> "ww-msg" (taiga DLV-11)
              └─ HTML:   ww_export_html() -> taiga_export_html()
```

Browser scripts in `inst/app/www/js/`:
- `engine.js` — Events lab math (pure, tested to agree with `R/events.R` to `1e-9`).
- `eda-engine.js` — Explore CSV/JSON security validator and analyses (pure, matches `R/eda.R`).
- `you-engine.js` — Spotify history parser, normaliser, summary & matching (pure, matches `R/you.R`).
- `worldwrapped.js` — `LocalTransport` (HTML) vs. `ShinyTransport` (Shiny), lazy chapter rendering, player dock.
- `events.js`, `news.js`, `you.js`, `stocks.js`, `explore.js` — Interactive chapter controllers.

**Taiga integration:** Uses `taiga_json_script()`, `taiga_check_assets()`, `taiga_export_html()`, `taiga_contrast()`, and `taiga_css_vars()`. When `taiga` is not installed, `R/taiga_lite.R` (MIT) provides identical vendored helpers.

**Measures:** *Chart entry* = one song on one country's chart on one day. *Chart points* = 50 at #1 down to 1 at #50. *Reach* = number of country charts a song entered. *The world* = all 72 country/territory charts combined (Global Top 50 kept separate so songs aren't double-counted).

---

## Chapters & story cards

| Chapter | Modules | Highlights |
|---|---|---|
| Hero | `R/mod_hero.R` | Headline promise, count-up stats, period chips |
| Wrapped | `R/mod_wrapped_story.R`, `R/story_slides.R` | 17 data-computed story cards per period; autoplay, progress bars, keyboard (`← → P F`), fullscreen |
| At a glance | `R/mod_overview.R` | Six big-number tiles with sparklines; searchable/sortable chart dominators |
| Journey | `R/mod_journey.R` | Scroll-driven 72-country scatter regrouping by region and audio features |
| Trends | `R/mod_insights.R` | Annotated daily global mood, repeat artists, rising stars |
| You | `R/mod_you.R`, `R/you.R`, `js/you*.js` | Private in-browser Spotify history analysis, taste twins, early finds, mood & news alignment |
| Events lab | `R/mod_events.R`, `R/events.R`, `js/engine.js` | Event study verdict, 8-measure z-score fingerprint, country dots, top rising songs |
| News desk | `R/mod_news.R`, `R/news_desk.R`, `js/news.js` | Multi-outlet stories, coverage bars, blind spots, story sheets, 19-source registry |
| Stock markets | `R/mod_stocks.R`, `R/stocks.R`, `js/stocks.js` | 4 market crashes as events + 15-index lag, worst-day, and cross-country experiments |
| Explore | `R/mod_explore.R`, `R/eda.R`, `js/eda*.js` | Secure CSV/JSON upload validator + lag correlation, top days & cross-country comparison |
| Countries | `R/mod_country.R` | Country vs. world or country vs. country verdict, paired audio bars, local heroes |
| The sound | `R/mod_audio_dna.R` | Hit formula bubble chart with selectable axes; average hit profile |

**Adding a story card:** Write `card_mine <- function(p) list(id = "mine", title = "...", tag = htmltools::tagList(...))` in `R/story_slides.R` using helpers (`st_tag()`, `st_title()`, `st_big()`, `st_bar()`, `st_duo()`), add an accent in `WW_SLIDE_ACCENTS` (`R/lumen.R`), and register it in `WW_STORY_CARDS`.

---

## Events lab methodology

1. **Event sources:**
   - *Curated* (`inst/extdata/events/curated_events.csv`, 64 events): holidays, major music releases, sports, elections, disasters, conflicts. Extend with `options(WorldWrapped.events = "folder")` (`id, name, start, end, category, places, description, reference`).
   - *In the news* (26 events): coverage spikes across 21 topics (`WW_NEWS_TOPICS`) where a day has ≥5 on-topic articles well above the prior 4 weeks; adjacent spikes merge and map to tagged countries.
   - *Custom*: user-defined in-browser or imported/exported via CSV and share links.
2. **Difference-in-differences (`ww_event_effect()` / `engine.js`):** Across 8 measures (happiness, energy, danceability, acousticness, speechiness, tempo, explicit share, new entries):
   - *Change:* affected countries' event mean minus their baseline mean (2, 4, or 8 weeks prior).
   - *Effect:* affected change minus unaffected countries' change (controls for global waves; worldwide events disclose no control group).
   - *Placebo test:* max-statistic permutation test across all non-overlapping same-weekday windows over all 8 measures simultaneously (controls family-wise error). *Clear* beats 95% of windows; *weak* beats 90%. On the 90-event catalogue: 13 clear, 7 weak, 70 no change.
3. **Observational caveat:** Coincidence is not causation—the rising-songs panel surfaces confounders (e.g., *Vultures 1* during Super Bowl LVIII; *CHROMAKOPIA* on Halloween 2024).

---

## News desk, You & Stock markets details

### News desk
- **Coverage indicators:** Outlets & article counts; Ownership (public, state-funded, trust, non-profit, listed, private, aggregator); Based in & *local share*; Framing (`ww_news_framing()`: live blog, opinion, analysis, report); Intensity (peak vs. baseline ×) & staying power; Desks; Blind spots (*one outlet*, *one country*, *seen from abroad*, *loud news, quiet charts*); and *The charts* verdict. Political lean is intentionally **not rated** unless the user supplies `lean` and `lean_source` in `sources.csv`.
- **Source registry (`inst/extdata/news/sources.csv`):** 19 outlets spanning general news (Guardian API, BBC, Al Jazeera, NYT, NPR, DW, France 24, CBC, ABC AU, g1, El País, Le Monde), music press (Billboard, Rolling Stone, NME, Pitchfork, MBW), and aggregators (GDELT DOC 2.0, NewsAPI). Add any RSS 2.0, Atom, or RDF feed by appending a row. XML feeds parse safely with `xml2` (no entity expansion or network fetches).

### You (Spotify listening history)
- Accepts **extended streaming history** (`Streaming_History_Audio_*.json`), **account data** (`StreamingHistory_music_*.json`, `StreamingHistory_podcast_*.json`), or the entire `my_spotify_data.zip` (decompressed in-browser via `DecompressionStream`).
- **Privacy:** Files never leave the browser in either HTML or Shiny mode. Personal fields (`ip_addr`, `username`, `user_agent`) are ignored before parsing.
- **Matching:** Exact Spotify track URI when present, otherwise normalised title + main artist hash (`ww_build_catalogue()`: 23,197 songs, 1.3 MB). Matching R API: `s <- ww_you_read("my_spotify_data.zip"); ww_you_summary(s, ww_load_bundle())`.
- **Cards:** Listening totals, top songs/artists with previews, habits (skips, shuffle, offline, incognito, start/end reasons, platforms), local-time weekday×hour heatmap, travel countries, monthly timeline, chart overlap & taste twins & early finds, mood vs. country charts (weekly-shift permutation test), and personal reaction to news stories (Benjamini-Hochberg adjusted).

### Stock markets
1. **Market shocks as events:** Aug 2024 global crash, Dec 2024 Fed sell-off, Jan 2025 DeepSeek sell-off, Apr 2025 tariff crash — none produced a clear family-wise chart shift (p = 0.99, 0.16, 0.34, 0.55).
2. **Day-by-day lag correlation:** Daily index log returns vs. country chart happiness/energy changes (±7 days), weekly-shift permutation tested and BH-adjusted across 15 indexes.
3. **Worst 5% trading days:** Next-day chart shift across all 8 measures, family-wise tested.
4. **Across countries:** Period return and volatility vs. country chart happiness and energy.
- Fetch daily closes for the 15 indexes from Stooq (`inst/extdata/stocks/indexes.csv`) via `ww_indexes_fetch()` or **Fetch index data** in Shiny.

---

## Explore: validation & upload checks

Accepts UTF-8 CSV/TSV/TXT (≤5 MB) or JSON/JSONL/NDJSON (≤30 MB), up to 200,000 rows and 50 CSV columns / 120 JSON fields. Nested JSON flattens deterministically (`parent.child`), recognises Spotify exports automatically, and drops personal-data fields.

| Group | Checks (`ww_eda_validate()` in `R/eda.R`, mirrored in `eda-engine.js`) |
|---|---|
| Security | Allowed extensions only; binary/magic-byte signatures (executables, archives, PDF, Office, images, Wasm, UTF-16); NUL/control bytes; valid UTF-8; size/row/cell limits; HTML/XML/`<script>`/`javascript:` markup; R/Python/shell/SQL code injection; spreadsheet formula injection (`=`, `@`, non-numeric `+`/`-`); long base64 payloads; strict JSON (≤32 depth, no `__proto__`/`constructor`/`prototype`, decoded-string scanning) |
| Format | Delimiter, unique headers, rectangular rows, balanced quotes, JSON shapes, personal-data stripping, date parsing, numeric column detection |
| Consistency | ISO/country place matching, duplicate days, overlap with chart dates, future dates, missingness, zero-variance columns |

Nothing uploaded is ever evaluated (`jsonlite::parse_json()` only; static test verifies validator contains no `eval`/`parse`/`source`/`system`). Comparisons: daily lag correlation (±28 days, weekly-shift p-values), top 10%/25%/50% days (family-wise across 8 measures), and across-country scatter (Pearson/Spearman).

---

## Covers, previews & autoplay

Run `Rscript tools/build.R --media` or `WorldWrapped::ww_media_fetch()` to fetch and cache 256×256 covers (`covers/<id>.jpg`) and 30-second preview URLs (`media.csv`) via Spotify embed, Spotify oEmbed, and iTunes Search API (polite throttling, resumable every 25 tracks). Shiny serves covers locally; standalone HTML embeds the top 150 (`options(WorldWrapped.embed_covers = n)`). Autoplay respects browser gesture gates, provides mute switches in the nav bar, story deck (**M**), and player dock, and stays silent in `?capture` mode.

---

## Performance benchmarks

Measured in headless Chromium with a software GPU (worst-case environment):

| Metric | Before | After |
|---|---|---|
| HTML time to interactive | 3.1–4.5 s | 0.5–0.9 s |
| Period switch | 220–310 ms | 3–5 ms |
| Scroll smoothness (software GPU) | 13–16 fps | 42–51 fps (lite) / 28–30 fps (full) |
| Shiny cold-cache startup | ~6 s | ~2 s |
| Shiny page request | 0.85–2.8 s | 0.03–0.06 s |
| Explore 43k-row upload (browser + server) | – | 2.1 s |
| Explore 190k-row (4.5 MB) upload (Shiny) | – | 8.3 s |

Key optimisations: lazy chapter rendering via `IntersectionObserver`, `ResizeObserver`-sized SVGs, inert `<template>`s for inactive period decks, `content-visibility: auto`, auto-detected *Lite effects* on software GPUs (`?lite` / `?full` overrides), and pre-rendered cached HTML in R.

---

## Design tokens, tests & troubleshooting

- **Taiga Lumen conformance (`tests/testthat/test-design.R`):** All custom properties scoped to `.ww` and `.ww[data-theme="paper"]`; WCAG contrast checked across both themes (filled buttons use `#0071e3`, text/focus `#2997ff`); system font stack; glass only on floating chrome with solid fallback; reduced-motion, print, and `?capture` static states verified.
- **Test suite (`devtools::test()`):** 1,674 checks covering R–JS parity (`engine.js`, `eda-engine.js`, `you-engine.js`), 131 Explore CSV/JSON security fixtures, News desk connectors, You matching, Stock market planted-link tests, media fetching, and design conformance.
- **Browser smoke & screenshots:** `python tools/smoke.py dist/worldwrapped.html` (or `http://127.0.0.1:7002`) and `python tools/screenshots.py [url]`.
- **Package check:** `R CMD check --as-cran --no-manual` passes with 0 errors and 0 warnings (installed size 3.7 MB; raw data excluded via `.Rbuildignore`).
- **Troubleshooting legacy copies:** If you see `ww_app masks WorldWrapped::ww_app()` or missing namespace exports after copying over an older folder, run `Rscript tools/doctor.R`, remove stale `www/` or `data/` folders, restart R without restoring `.RData`, and rerun `devtools::test()`.
