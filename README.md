# WorldWrapped

**Spotify Wrapped for the planet.** 583 days of Spotify's daily Top 50 charts across 72 countries and territories (plus the Global Top 50), transformed into a cinematic story deck, a scroll-driven journey, an observational **Events Lab**, a Ground News-style **News Desk**, a **Stock Markets** testbed, and a private in-browser analyzer for **your own Spotify history**—with 30-second audio previews built in.

Shipped as one **Taiga Lumen** front end two ways: a live **Shiny app** and a **single offline HTML file** (~5.1 MB, zero server required). `R CMD check --as-cran` passes with 0 errors and 0 warnings.

[![WorldWrapped Hero](docs/features/01-hero.jpg)](docs/features/01-hero.jpg)

---

## Story Deck & Global Journey

Flip through **17 data-computed story cards** per period (*All time, 2023, 2024, 2025*) with autoplay progress bars, keyboard controls (`← → P F`), and instant audio previews—then scroll through 72 country dots that regroup by region, happiness, energy, danceability, and local heroes.

[![Wrapped Story Deck](docs/features/02-wrapped.jpg)](docs/features/02-wrapped.jpg)

- **Cinema & Paper themes:** Toggle between high-contrast dark cinema mode and an editorial light paper theme at any time.
- **Zero-lag switching:** Period chips rewrap every number across all chapters in 3–5 ms via lazy SVG rendering.
- **Song sheets & 30s previews:** Click any track to inspect its country-by-country chart climb and play a 30-second preview in the floating dock (mute with **M**).

---

## Events Lab & News Desk

Did the Paris Olympics make France's charts more energetic? Did Carnival shift Brazil's danceability? **Events Lab** tests 64 curated events, 26 news spikes, or any custom event you define using difference-in-differences and a max-statistic placebo test across 8 audio measures—surfacing the exact songs behind every shift.

| | |
|---|---|
| [![Events Lab Verdict](docs/features/11-events.jpg)](docs/features/11-events.jpg)<br>**Events Lab** — Family-wise placebo verdict across 8 audio measures | [![Events Lab Songs](docs/features/14-events-songs.jpg)](docs/features/14-events-songs.jpg)<br>**The evidence** — One dot per country and the songs driving the spike |

Paired directly with the lab, the **News Desk** groups 19 outlets (Guardian API, BBC, NYT, Al Jazeera, Billboard, Pitchfork, GDELT, and more) into stories with coverage bars for **ownership, home country, framing, intensity, and blind spots**—showing what the charts did while the headlines broke.

[![News Desk Stories](docs/features/19-news-stories.jpg)](docs/features/19-news-stories.jpg)

---

## Your Spotify History — 100% Private in Your Browser

Drop your `my_spotify_data.zip` or JSON files (*Extended Streaming History* or *Account Data*) straight into the **You** chapter. Your files **never leave your browser**—even in Shiny mode—and personal fields (`ip_addr`, `username`, `user_agent`) are skipped before parsing.

| | |
|---|---|
| [![Your Listening Summary](docs/features/23-you.jpg)](docs/features/23-you.jpg)<br>**Your habits & top songs** — Hours, streaks, local listening clock, and instant previews | [![You vs the Charts](docs/features/24-you-charts.jpg)](docs/features/24-you-charts.jpg)<br>**You vs. the world** — Taste twins, early finds before charting, mood & news alignment |

---

## Stock Markets & Bring Your Own Data

Do market crashes make the charts gloomier? **Stock Markets** tests four major sell-offs as events alongside lag-correlation, worst-5%-day, and cross-country volatility experiments across 15 global indexes. Want to test your own dataset? **Explore** accepts any timestamped CSV or JSON (up to 30 MB), runs a full security, format, and consistency audit first, and compares it against the charts.

[![Stock Markets Chapter](docs/features/25-stocks.jpg)](docs/features/25-stocks.jpg)

---

## Architecture

![How WorldWrapped works](docs/images/architecture.svg)

One R package (`WorldWrapped`) builds an MD5-keyed cache once (~90 s first run, ~2 s warm starts) and serves the exact same Taiga Lumen front end in Shiny or as a self-contained offline HTML file. Pure JavaScript engines (`engine.js`, `eda-engine.js`, `you-engine.js`) mirror R's math to `1e-9` parity so every interactive test works offline.

---

## Quick Start

```r
# From the package root
source("requirements.R")            # shiny, htmltools, jsonlite, dplyr, tidyr, tibble (+ optional arrow, curl, xml2)
devtools::install()                 # or: R CMD INSTALL .
WorldWrapped::run_app()             # launches the Shiny app (uses synthetic sample if parquet is absent)
```

```sh
Rscript tools/build.R               # writes dist/worldwrapped.html (self-contained offline HTML)
Rscript tools/build.R --media       # optionally fetch & cache album covers + 30s preview URLs
Rscript -e 'devtools::test()'       # run all 1,674 checks (R + Node.js parity tests)
```

> **Data path:** Place `spotify_dataset.parquet` in `data-raw/` or point `options(WorldWrapped.data = "...")` / `WORLDWRAPPED_DATA` at it. `shiny::runApp()` also works directly for Posit Connect or shinyapps.io.

---

## Deep-Dive Docs

- **[Architecture, Methodology & Reference](docs/ARCHITECTURE.md)** — Full Shiny vs. HTML capability matrix, cache & path layout, Events Lab DiD/placebo statistics, News Desk 19-source registry, Explore security validator, performance benchmarks, and troubleshooting.
- **[Full 26-Screenshot Gallery](docs/GALLERY.md)** — Every chapter, Events Lab view, News Desk sheet, Explore security check, audio preview dock, and Paper (light) theme.

> *Data: Spotify daily Top 50 per country from 18 October 2023 to 11 June 2025 (Hong Kong and Taiwan are included among the 72 country/territory charts). An unofficial analysis, not affiliated with Spotify. MIT licensed.*
