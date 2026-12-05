# WorldWrapped

**The world, wrapped.** Spotify Wrapped for the planet: 583 days of Spotify's daily Top 50 charts
from 72 countries (plus the Global Top 50), told as a story deck, a scroll-driven journey and a set of
explorable chapters. An **Events lab** tests whether news, holidays, disasters, releases or any event you
define coincided with a change in what the charts sounded like. A **News desk** groups the stories behind
those events across outlets, with Ground News-style coverage indicators (who told it, who owns them, where
they are based, how they framed it, blind spots) and what the charts did meanwhile. An **Explore** chapter
takes your own timestamped data, CSV or JSON, checks it for safety and consistency first, and sets it
against the charts. **You** reads your own Spotify history (extended or basic) in the browser and sets
your listening against your country's charts, the world's and the news of your years. **Stock markets**
asks whether the charts feel the markets. The most famous songs play a **30-second preview**.

**A note on words.** Spotify calls each country (or territory) with its own chart a *market*, and the
data's `country` column uses that sense. WorldWrapped now says *countries* everywhere you read it: it
is about music and the events around it, and "markets" suggested financial markets. The word survives
only in code names (`ww_market_json()`, `bundle$markets`, the `#markets` anchor) and in the new Stock
markets chapter, where it means what it says. Hong Kong and Taiwan are territories with their own
charts; "countries" includes them.

WorldWrapped is an R package (`WorldWrapped`, 0.0.0.9000): `R CMD check --as-cran` passes with no errors
or warnings (see [Package and check](#package-and-check)).

The interface follows **taiga Lumen**, the "cinema story" dialect of lumenJourney
([`taiga/inst/guides/lumen/STYLEGUIDE.md`](taiga/inst/guides/lumen/STYLEGUIDE.md)). It ships one
front end two ways: a **Shiny app** and a **standalone HTML file**.

| | |
|---|---|
| [![Hero](docs/features/01-hero.jpg)](docs/features/01-hero.jpg) Hero: headline promise and count-up stats | [![Wrapped](docs/features/02-wrapped.jpg)](docs/features/02-wrapped.jpg) Wrapped: 18 story cards |
| [![Events lab](docs/features/11-events.jpg)](docs/features/11-events.jpg) Events lab: a tested verdict | [![Events evidence](docs/features/14-events-songs.jpg)](docs/features/14-events-songs.jpg) Events lab: one dot per country, and the songs that rose |
| [![News desk](docs/features/19-news-stories.jpg)](docs/features/19-news-stories.jpg) News desk: stories, coverage bars, blind spots | [![A story](docs/features/20-news-story.jpg)](docs/features/20-news-story.jpg) News desk: one story, its coverage and the charts' reaction |
| [![You](docs/features/23-you.jpg)](docs/features/23-you.jpg) You: your Spotify history, your numbers and habits | [![You and the charts](docs/features/24-you-charts.jpg)](docs/features/24-you-charts.jpg) You: your sound, taste twins, early finds, your mood against the charts |
| [![Stock markets](docs/features/25-stocks.jpg)](docs/features/25-stocks.jpg) Stock markets: crashes tested as events, the indexes | [![Preview](docs/features/26-preview.jpg)](docs/features/26-preview.jpg) A 30-second preview in the player dock |
| [![Explore checks](docs/features/15-explore-checks.jpg)](docs/features/15-explore-checks.jpg) Explore: every upload checked first | [![Explore JSON](docs/features/22-explore-json.jpg)](docs/features/22-explore-json.jpg) Explore: a Spotify streaming history (JSON) |
| [![At a glance](docs/features/03-glance.jpg)](docs/features/03-glance.jpg) At a glance: big-number tiles | [![Journey](docs/features/04-journey.jpg)](docs/features/04-journey.jpg) Journey: one dot per country |
| [![Countries](docs/features/06-markets.jpg)](docs/features/06-markets.jpg) Countries: a country against the world | [![Paper](docs/features/10-paper-markets.jpg)](docs/features/10-paper-markets.jpg) The paper (light) theme |

More in [`docs/features/`](docs/features/) (captions and provenance in `manifest.json`).

## Quick start

```r
# from the package root (the folder with DESCRIPTION)
source("requirements.R")            # shiny, htmltools, jsonlite, dplyr, tidyr, tibble; arrow, curl, xml2 (optional)
devtools::install()                 # or: R CMD INSTALL .
WorldWrapped::run_app()             # the Shiny app (reads data-raw/spotify_dataset.parquet from the working directory)
```

```sh
Rscript tools/build.R               # writes dist/worldwrapped.html: one offline file, open it in any browser
Rscript -e 'devtools::test()'       # the tests (or devtools::check())
```

`shiny::runApp()` on the package folder also works (for Posit Connect or shinyapps.io): `app.R` loads the
package with `pkgload::load_all()` and calls `ww_app()`. Shiny then warns that the folder "appears to
contain an R package"; that is expected, and `R/_disable_autoload.R` stops it from sourcing `R/` itself.

**Where things live.**

| What | Where | Set with |
|---|---|---|
| The chart file | `data-raw/spotify_dataset.parquet` under the working directory (not shipped in the package) | `options(WorldWrapped.data = "...")` or `WORLDWRAPPED_DATA`; `ww_data_path()` shows the one in use |
| Caches (bundle, chart days, rendered pages, fetched news, stock index closes) | `tools::R_user_dir("WorldWrapped", "cache")` | `options(WorldWrapped.cache = "...")` or `WORLDWRAPPED_CACHE` |
| Curated events, Explore templates, the Guardian snapshot, the news source registry | `inst/extdata/{events,examples,news}` | more event CSVs: `options(WorldWrapped.events = "folder")` or `WORLDWRAPPED_EVENTS` |
| The front end (CSS, JS) | `inst/app/www` | – |
| Raw inputs and the scripts that turn them into shipped files | `data-raw/` (excluded from the build): `news.R` (Guardian CSVs to `articles.csv.gz`), `examples.R` (the Spotify JSON templates) | – |

The first start reads the parquet file (with `arrow`) and computes every chapter for every period, every
event's experiment and the news desk, once (about 90 seconds). After that the app starts in about two
seconds and never touches the raw rows. The cache files:

| File | What | Rebuilt when |
|---|---|---|
| `worldwrapped.rds` | every chapter for every period; the Events lab (panel, catalogue, results); the news desk | the parquet's md5 or `WW_BUNDLE_VERSION` changes |
| `chart-days.rds` | every chart entry as four integers; read only when Shiny lists the songs that rose during *your* event | with the bundle |
| `page-shiny.html`, `page-html.html` | the rendered page, so no request re-renders the tag tree | the bundle or the package code changes |
| `news/fetched.csv.gz` | articles fetched from the sources' feeds and APIs (`ww_news_fetch()`, or "Fetch latest" in Shiny) | appended on every fetch; the news desk is rebuilt from it at the next start |
| `stocks/indexes.csv.gz` | daily closes of the stock indexes (`ww_indexes_fetch()`, or "Fetch index data" in Shiny) | on every fetch; the stock market experiments rerun at the next start |

`Rscript tools/build.R --rebuild` (or `ww_load_bundle(rebuild = TRUE)`) forces a rebuild, for example after
editing event files or fetching news. Without a chart file the app runs on a small synthetic sample, and
says so in the UI.

## Delivery formats

| | Shiny | Standalone HTML |
|---|---|---|
| Entry point | `WorldWrapped::run_app()`, or `shiny::runApp()` (`app.R` calls `ww_app()`) | `Rscript tools/build.R` (`ww_export_html(bundle, file)`) |
| Output | a running app | `dist/worldwrapped.html` (5.1 MB without covers, data included; about 2 MB more with the embedded covers) |
| Front end | `inst/app/www/css/worldwrapped.css` and `inst/app/www/js/{engine,eda-engine,you-engine,worldwrapped,events,news,you,stocks,explore}.js`, one `htmlDependency` | the same files, inlined |
| Data | the periods and the event catalogue are embedded; countries, song records, search, the events panel and the song catalogue (for You) come from the server on request | everything embedded as JSON (the events panel and the song catalogue in their own elements, decoded when first needed) |

Capability matrix (taiga DLV-21):

| Capability | Shiny | HTML |
|---|---|---|
| Runs without a server, offline, e-mailable | – | ✓ |
| Search every song of the period (about 23,000) | ✓ (server) | the ~800 songs the file embeds per period |
| A song's country-by-country history | every song | every song the page lists |
| Countries, periods, themes, story deck, journey | ✓ | ✓ |
| Events lab: test any event, curated, from the news or your own | ✓ | ✓ (the experiment runs in the browser) |
| Songs that rose during *your own* events | ✓ (server, any baseline) | – (catalogue events only, 28-day baseline) |
| Your events: create, edit, import/export CSV, share as a link | ✓ (browser storage) | ✓ (browser storage) |
| Explore: upload your own data (CSV or JSON) and compare it with the charts | ✓ (checked in the browser, then again by the server; large files travel in 1 MB pieces) | ✓ (checked in the browser; the file never leaves it) |
| News desk: stories, coverage indicators, story sheets | ✓ | ✓ |
| News desk: fetch the latest articles from the sources | ✓ ("Fetch latest") | – (a snapshot; the button says so) |
| You: read your Spotify history and compare it with the charts | ✓ (read in the browser; the server sends only the song catalogue) | ✓ (read in the browser) |
| You: ask the sources for the news of your listening years | ✓ ("Find the news of my years") | – (uses the news in the file) |
| Stock markets: crashes as events | ✓ | ✓ |
| Stock markets: the index experiments | ✓ (after "Fetch index data", or a build with fetched data) | ✓ (when the build had fetched data) |
| Album covers | ✓ (stored, served locally) | ✓ (the best-known embedded, others linked) |
| 30-second previews, autoplay with mute | ✓ (stored preview addresses; Spotify's player otherwise) | ✓ (the same; online) |
| Save the page as a standalone HTML file | ✓ ("Save" in the nav) | it is one |
| Print / PDF | browser print | ✓ ("Print" in the nav; print stylesheet) |

Quarto is the third format of the taiga delivery model. It is not built or tested here. The page is
already a host-safe fragment (namespaced CSS, ASCII assets, JSON data), so `taiga::taiga_export_quarto()`
around the same fragment that `ww_export_html()` builds should be a small next step.

## Events lab

Did the Paris Olympics make France's charts more energetic? Did Carnival make Brazil's more danceable?
Pick an event and the lab answers in plain language, with the evidence next to it.

**Where the events come from**

- *Curated* (`inst/extdata/events/curated_events.csv`, 64 events): holidays (Christmas, Carnival, Lunar New Year,
  Ramadan, Diwali...), music (album release weeks, the Grammys, Super Bowl halftime shows, Eurovision,
  the Bob Marley and Amy Winehouse biopics), sport, elections, disasters and conflicts, each with dates,
  places and a reference article to check them against. Add rows to the file, or point
  `options(WorldWrapped.events = "folder")` at more CSV files: `id, name, start, end, category, places, description, reference`.
- *In the news* (26 events): spikes in the news desk's coverage of 21 topics (`R/news.R`), so far from
  The Guardian (raw files in `data-raw/news/guardian/`, shipped as the 10,880 on-topic articles of
  `inst/extdata/news/articles.csv.gz`) plus whatever the desk has fetched. The searches were full text, so most rows only mention the keyword in
  passing (only 1–45% name it in the title, lead or tags). An article counts for a topic only when its
  title, lead or tags match the topic's rule (`WW_NEWS_TOPICS`: "heatwave" and "heat wave", "Cop29",
  no Oscar Piastri, "attack" only with violence words, no football "attacking"...). A day is a spike when
  it has at least 5 articles and is well above the previous four weeks; nearby spike days merge into one
  event, placed in the countries its articles are tagged with. The lab shows the headlines and links.
- *Yours*: any name, dates, category and places (countries, regions or worldwide), from a form or a CSV
  file. They stay in your browser, export as CSV, and travel in share links.

**The experiment** (`ww_event_effect()` in R; `inst/app/www/js/engine.js` in the browser, tested to agree to
1e-9). For eight measures (happiness, energy, danceability, acousticness, speechiness, tempo, explicit
songs, new entries), from a panel of one value per country and day:

1. *Change*: the affected countries' average during the event minus their average over the baseline (2, 4
   or 8 weeks before).
2. *Effect*: that change minus the same change in all other countries (a difference in differences), which
   removes what happened everywhere at once. Worldwide events have no other countries, and say so.
3. *Placebo test*: the same comparison on every ordinary window of the same length that starts on the same
   weekday and does not touch the event. The verdict uses a max-statistic permutation test across the
   eight measures, so testing eight measures does not multiply false alarms: *clear* when the event beats
   95% of the windows, *weak* at 90%. On the catalogue that gives 13 clear, 7 weak and 70 no change.
4. *Evidence*: the eight measures as z-scores, the days around the event, one dot per country, the songs
   that gained most chart points, the #1 songs, and for news events the headlines. The lab warns when the
   baseline contains a holiday.

It is observational, and the lab says so: a change during an event is not proof of cause. The songs often
show the real story. The Super Bowl LVIII "effect" in the US is Kanye West and Ty Dolla $ign's *Vultures 1*,
released the same weekend. Halloween 2024's is Tyler, The Creator's *CHROMAKOPIA*.

**More event sources** (listed in the lab too): GDELT (news events by country and day, the broadest free
feed), the Wikipedia Current events portal, Wikipedia pageviews (attention to any topic), Google Trends,
Nager.Date (public holidays of 100+ countries as JSON), ACLED (political violence and protests), EM-DAT
(disasters), Copernicus ERA5 or Meteostat (weather, for heatwaves and cold snaps), MusicBrainz (release
dates), setlist.fm (concerts). Any of them can feed the lab as a CSV (`options(WorldWrapped.events = "folder")`).

## News desk

The stories behind the Events lab's news events, told by every outlet WorldWrapped reads, in the spirit
of Ground News: for each story, who covered it, who owns them, where they are based, how they framed it,
what went uncovered, and what the charts did meanwhile.

**Stories.** Every article is matched to the desk's 21 topics by its title, lead and tags
(`WW_NEWS_TOPICS`). A story is a spike in a topic's daily coverage across all outlets (at least five
articles and well above the four weeks before; nearby spike days merge), the same rule as the Events lab's
news events, so a story links to its experiment. The shipped snapshot gives 46 stories from June 2023 to
June 2026; the period pill filters them like the charts, and stories from days the charts do not cover
(after 11 June 2025) are one click away, without a music comparison.

**Indicators** (on every card as a coverage bar you can switch, and in full in the story sheet):

| Indicator | What it is |
|---|---|
| Outlets, articles | how many outlets told the story, with how many articles |
| Ownership | public broadcaster, state-funded, trust-owned, non-profit, listed company, private company, aggregator (from the source registry) |
| Based in | each outlet's home country; *local share*: the articles from outlets based in the places the story is about |
| Framing | live blog, opinion, analysis or report, from the address, section and title (`ww_news_framing()`) |
| Lean | **not rated**: WorldWrapped does not score outlets. Fill `lean` and `lean_source` (a published rating) in the registry to get this bar |
| Intensity, staying power | the peak day against the usual level (×); days with coverage in the two weeks after |
| Desks | the sections that carried it (World news, US news, Music...) |
| Blind spots | *one outlet*; *one country*; *seen from abroad* (no outlet based in the places involved); *loud news, quiet charts* (coverage at least 8× its usual level, no change in the charts) |
| The charts | the Events lab's verdict for the story's dates and places, with "Open in the Events lab" (or "Test it", which pre-fills your own event) |

**Sources.** The registry is `inst/extdata/news/sources.csv` (`ww_news_sources()`): 19 sources with
their country, language, ownership, owner, focus and connector. General news: The Guardian (Open Platform
API), BBC News, Al Jazeera English, The New York Times, NPR, Deutsche Welle (RDF), France 24, CBC News,
ABC News (Australia), g1 (Globo), El País, Le Monde; music: Billboard, Rolling Stone, NME, Pitchfork,
Music Business Worldwide; aggregators: GDELT DOC 2.0 (outlets worldwide, with their country and language)
and NewsAPI (needs `NEWSAPI_KEY`). Add a row to add an outlet: any RSS 2.0, Atom or RDF feed works.

**Fetching.** `ww_news_fetch()` reads the sources with their connectors (feeds: the latest items; the
Guardian, GDELT and NewsAPI: searched topic by topic over a window), keeps the articles that match a topic,
and appends them to `news/fetched.csv.gz` in the cache. In the Shiny app, **Fetch latest** does the same
from a form (pick sources and a window) and redraws the desk for your session; the next build
(`Rscript tools/build.R --rebuild`) bakes the fetched articles into the Events lab and the HTML file. A
source that fails is reported and skipped. Feeds are parsed with `xml2` without network access or entity
expansion. *This snapshot was built offline: it holds only The Guardian (10,880 on-topic articles), and the
feed and API addresses in the registry were written from the providers' documentation but could not be
tried from the sandbox.* With one outlet the desk says so, defaults its bars to framing, and drops the
"one outlet" badge from every card.

## You: your own Spotify listening

Drop the files Spotify sends when you ask for your data (Account > Privacy > *Download your data*), or
the whole `my_spotify_data.zip`: the **extended streaming history** (`Streaming_History_Audio_*.json`,
every stream of your account's life) or the **account data** (`StreamingHistory_music_*.json` and
`StreamingHistory_podcast_*.json`, the last year). Several files at once are fine; a stream that appears in
two files counts once. Try the made-up history (2022–2025, chart songs, a few songs that never charted,
a podcast, trips to Portugal, Japan and the United States) to see it all.

**Your files never leave your browser**, in the HTML file and in the Shiny app alike: the browser reads
them; the server only sends the song catalogue and, if you ask, the news of a date range. Each file goes
through the Explore chapter's JSON checks (size, UTF-8, valid JSON, depth, reserved keys), then only the
listening fields are read: `ip_addr(_decrypted)`, `username` and `user_agent(_decrypted)` never are. Zip
files are opened in the browser (`DecompressionStream`), reading only the listening files, with limits
on their stated and actual sizes.

**What the extended history tells** (from Spotify's field documentation): `ts` is when a stream ended
(UTC); `ms_played`; `conn_country` where you were; `platform`; the track, artist, album and
`spotify_track_uri`; podcast episodes (`episode_name`, `episode_show_name`); `reason_start` and
`reason_end` (how a song started and ended: picked, autoplay, forward button...); `shuffle`, `skipped`,
`offline`, `incognito_mode`. From those:

| Card | What |
|---|---|
| Your listening | hours of music and podcasts, plays (30 seconds or more, as Spotify counts), songs, artists, days, the longest run of days, countries |
| Top songs and artists | by minutes, for all years or one year; every song with a Spotify id has a preview button |
| Your habits | skips (Spotify's flag, else the forward button), shuffle, offline, private sessions; how songs started (you picked it, it followed the last one, you skipped to it...); the devices you played on |
| When you listen | weekday by hour, in the local time of the country you listened from (its usual offset; summer time aside); the share between midnight and 5 am |
| Where you listen | the countries of `conn_country`, with days and hours |
| Month by month | music hours per month, your biggest month |
| You and the charts | the share of your music that was chart songs, and chart songs of your country; your sound (happiness, energy, danceability, acousticness, speechiness, tempo of the chart songs you played, weighted by your minutes) against your country's charts and the world's; taste twins (each chart song's minutes shared among the countries where it charted, so local hits point at their country); early finds (songs you played at least twice before they first entered any Top 50); your chart hits |
| Your mood over time | your monthly happiness against your country's charts: the same month inside the charts' dates (Oct 2023–Jun 2025), and **the charts' average for that month of the year outside them**; inside, a day-by-day correlation on 7-day means and day-to-day changes, tested on copies of your series shifted by whole weeks |
| You and the news | the news desk's stories inside your dates: your minutes and your happiness during each story against the four weeks before, tested on your own ordinary weeks, then **adjusted for all the tests** (Benjamini-Hochberg), since with dozens of stories some move by chance. In Shiny, **Find the news of my years** asks the sources for your dates first (the Guardian API in quarterly slices, most relevant first; GDELT and the feeds when your dates are recent), then redraws the desk |

Songs are recognised by Spotify id (extended history), else by title and main artist, normalised the
same way in R and in the browser (lower case, accents folded, "(feat. ...)" dropped, punctuation removed)
and hashed. The catalogue (`ww_build_catalogue()`: 23,197 songs, their sound, first chart day, best rank,
and a bit per country where they charted) is 1.3 MB in the HTML file and sent on demand in Shiny.

In R: `s <- ww_you_read("my_spotify_data.zip"); ww_you_summary(s, ww_load_bundle())` gives the same
numbers (the tests check R and the browser agree on the templates).

## Stock markets

"Let's do a couple of experiments using global markets": four experiments, all in the app.

1. **Market shocks as events.** Four crashes are curated events (category *Economy & markets*): the
   global crash of 2–6 August 2024 (Japan, US, Korea, Taiwan), the Fed sell-off of 18–19 December 2024
   (US), the DeepSeek sell-off of 27–28 January 2025 (US) and the tariff crash of 3–9 April 2025
   (worldwide). **Result on the real data: none came with a clear change in the charts** of the places it
   hit (family-wise p = 0.99, 0.16, 0.34 and 0.55). The Fed day comes closest (speechiness down, z = −2.35,
   not significant once the eight measures are counted).
2. **Day by day.** Each index's daily log return against its country's day-to-day change in chart
   happiness and energy, at lags up to a week either way; tested on copies of the returns shifted by
   whole weeks; p-values adjusted across the indexes (Benjamini-Hochberg).
3. **The worst days.** The eight chart measures the day after an index's worst 5% of trading days,
   against the other days, family-wise across the measures.
4. **Across countries.** Each index's return and volatility over the charts' period against its
   country's average chart happiness and energy: one dot per country.

Experiments 2–4 need the daily closes of 15 indexes (S&P 500, Nasdaq, FTSE 100, DAX, CAC 40, IBEX 35,
FTSE MIB, AEX, SMI, Nikkei 225, Hang Seng, KOSPI, All Ordinaries, S&P/TSX, Ibovespa;
`inst/extdata/stocks/indexes.csv`). **They are not shipped, and this sandbox has no internet, so they
have not been run on real data**: `ww_indexes_fetch()` downloads them from Stooq (CSV, no key), or
**Fetch index data** in the Shiny app; the next start reruns the experiments (about 5 seconds) and the
HTML file gets them at the next build. The pipeline is tested on synthetic series (a planted link is
found in every index; noise is not, after adjustment). The Stooq symbols come from its conventions and
were not tried from here; an index that fails is reported and skipped.

## Covers, previews and autoplay

**Retrieve once, keep.** The chart data does not change, so album covers and 30-second previews are
retrieved once and stored in the **media folder**: `data-raw/media/` in the source tree (next to the chart
file), else `tools::R_user_dir("WorldWrapped", "data")/media`, or wherever `options(WorldWrapped.media = ...)`
or `WORLDWRAPPED_MEDIA` points. It holds `covers/<spotify id>.jpg` (256 × 256) and `media.csv` (one row per
song: cover, preview address, sources, size, date).

```sh
Rscript tools/build.R --media     # retrieve what is missing, then write the HTML file
```
```r
WorldWrapped::ww_media_fetch()    # the same from R; ww_media() lists what is stored
```

For each song the page can show (`ww_media_wanted()`: story cards, the top songs of every period, the
climbers, every country's top 15; about two to three thousand songs, most charted first), one request to
**Spotify's embed page** gives both the cover and the preview address; **Spotify's oEmbed** answer fills in
a missing cover, and the **iTunes Search API** (matched by normalised title and main artist) a missing
preview, or a cover at exactly 256 px. Covers are downloaded and made 256 × 256 by the first resizer
available: the `jpeg` or `magick` R package, ImageMagick, or macOS's built-in `sips`; without any, Spotify's
300 × 300 original is kept. Previews are kept as addresses (the audio streams when played). The fetch is
polite (a pause between songs, a stop after ten failures in a row), saves every 25 songs and skips what it
already has, so it can be stopped and run again. **This sandbox has no internet: the retrieval has been
tested only against local copies of the three services' answers**, and end to end with locally generated
covers and tones.

**Served.** In Shiny, covers come from the media folder (a resource path, no network) and the page learns
every stored preview; the app starts in under a second after the first time. The HTML file embeds the
covers of the 150 best-known songs (`options(WorldWrapped.embed_covers = n)`) and links the others to
Spotify's image server; without media the generated gradient covers stay.

**Your own songs.** In the You chapter (Shiny), the covers and previews of your top songs are looked up
and added to the same media folder: only their Spotify ids, titles and artists go to the server, and a
checkbox says so (untick it to keep everything in the browser).

**Autoplay, with a mute switch close by.** Songs with a stored preview play in an `<audio>` player (instant,
with progress, pause and mute); others fall back to Spotify's embedded player. What plays by itself:
the story deck plays each card's song while the deck is on screen (the anthem's record spins while it
plays; cards without a song keep the last one going; the next card's song is fetched ahead), a song sheet
plays its song, and the top song at a glance, a country's number one and your own top song play when you
reach them. Mute switches: in the navigation bar, in the deck's controls (or **M**), and in the player
dock at the bottom left; the choice is remembered. Browsers only allow sound after the visitor has clicked
or pressed a key on the page: until then the switches pulse and the dock says "Tap anywhere". Closing the
dock keeps things quiet for a minute. No sound in capture mode (`?capture`). Songs without a stored preview
warm Spotify's player once you have interacted with the page, so a click starts faster.

## Explore: your own data

Upload (or paste) any timestamped numbers and compare them with the charts. Try the three examples: the
news desk's daily coverage of 20 topics, the day length of each country (computed from latitude), and a
made-up Spotify listening history (JSON). Templates are in
[`inst/extdata/examples/`](inst/extdata/examples/), including three Spotify JSON files.

**What a file looks like.** UTF-8 CSV, TSV or TXT up to 5 MB, or JSON up to 30 MB; 200,000 rows; 50
columns (CSV) or 120 fields (JSON):

- a time column (named date, day, time, timestamp... or the first column of dates): `2024-05-17`,
  `2024-05-17T14:30+02:00` (times are combined per UTC day), `2024/05/17`, `17/05/2024` or `05/17/2024`
  (the column decides; when it cannot, an option does), or Unix seconds or milliseconds;
- one or more columns of numbers (a decimal comma is read in semicolon or tab files; empty, NA and - are
  missing);
- optionally a place column (market, country, code, conn_country...) with ISO codes or country names, or
  ALL/world. Without it, the data is worldwide.

**JSON** (`.json`, and JSON Lines as `.jsonl` / `.ndjson`) becomes the same table of text cells, so every
later check and analysis is shared, in R and in the browser alike:

- *Shapes*: an array of records; an object holding one under `items`, `data`, `records`, `results`,
  `rows`... (or under its only array of records), like Spotify's Web API; or columns (an object of
  equal-length arrays).
- *Flattening*: nested objects become `parent.child` columns; lists inside records are left out (and
  listed); `true`/`false` become 1/0; `null` is missing; numbers are written so the number reader gives
  them back exactly. Columns come in a fixed order (first appearance, level by level; integer-like keys
  first, as JavaScript orders them), so R and the browser see the same table.
- *Spotify*: the account-data export (`StreamingHistory_music_*.json`: `endTime`, `msPlayed`), the extended
  streaming history (`Streaming_History_Audio_*.json`: `ts`, `ms_played`, `conn_country`, booleans) and Web
  API responses (recently played: `items[].played_at`, `track.*`; saved or playlist tracks: `added_at`) are
  recognised and labelled. A `minutes_played` column is added next to milliseconds of listening, and
  picked by default (summed per day). The country of every play (`conn_country`) makes "across countries"
  possible for extended histories.
- *Personal data*: fields such as `ip_addr`, `username`, `user_agent`, `email` are left out before
  anything reads them (a "Personal data" line in the report says which); in any file, CSV too.

**The checks** (`ww_eda_validate()` in `R/eda.R`; the browser runs the same rules, shipped from R).
Each shows as a line in the report, in three groups. A failure stops the file.

| Group | Checks |
|---|---|
| Security | file type (`.csv`, `.tsv`, `.txt`, `.json`, `.jsonl`, `.ndjson` only); file signature (Windows, Linux and Mac programs, Java classes, scripts with `#!`, zip archives (also Office files and jars), PDF, old Office documents with macros, RTF, gzip/bzip2/7-zip/RAR, WebAssembly, images, UTF-16); binary content (NUL and control characters); encoding (valid UTF-8); size (bytes, rows, line and cell length); markup (HTML, XML, `<script>`, `onerror=`, `javascript:`, `data:` documents); code (`system()`, `eval()`, `exec()`, `library()`, `require()`, `source()`, `import os`, `__import__`, shell and PowerShell commands, `$(...)` and backticks, `rm -rf`, `curl http...`, SQL injection, function definitions); spreadsheet formulas (cells starting with `=`, `@`, or `+`/`-` when not a number: DDE and formula injection); encoded payloads (long base64 blobs); JSON: valid JSON only (no comments, trailing commas, NaN, single quotes, trailing data), at most 32 levels deep, no escaped control characters or broken surrogates, no reserved keys (`__proto__`, `constructor`, `prototype`), no empty keys; markup and code are looked for in the *decoded* keys and strings, so `\u003cscript` cannot hide (spreadsheet formulas do not apply: JSON is not opened by spreadsheets and only numbers are kept) |
| Format | structure (delimiter, unique column names, the same number of cells on every row, balanced quotes; or the JSON records and fields); personal data; the time column (readable dates, one format, real calendar days); values (numeric columns, cells that are not numbers, ignored text columns) |
| Consistency | places (unknown places dropped, or refused when most are unknown); repeated days; overlap with the charts' period; future dates; missing values; columns without variation |

Nothing in a file is ever evaluated: it is parsed as text and numbers, and every string from it is
escaped before it reaches the page (a test also checks that the validator's code contains no
`eval`/`parse`/`source`/`system`; JSON is parsed with `jsonlite::parse_json()`, which never reads files or
URLs). In the HTML file, the data stays in the browser. In Shiny, the browser checks first (instant
feedback), then sends the raw bytes to the server (in pieces of about 1 MB, joined in memory, kept at most
ten minutes), which checks them again with the R validator and has the final word. Nothing is stored.
A 17.8 MB extended history (26,000 plays) takes about 1.3 s in the browser and 5.5 s in R.

**The comparisons** (the browser computes them with `inst/app/www/js/eda-engine.js`, tested against the R
versions `ww_eda_lagcor()`, `ww_eda_highlow()` and `ww_eda_markets()`):

- *Over time*: your daily series against the daily average of the chosen countries' charts (country by
  country when your data has places), on day-to-day changes, without the weekly pattern, or as levels,
  with optional 7-day smoothing, at lags up to ±28 days. The p-value comes from copies of your series
  shifted by whole weeks, each also allowed its best lag. On independent series it raises false alarms
  4–4.3% of the time at 5% on changes (the default), and 5.7–7.3% on levels.
- *Your top days*: the eight chart measures on your top 10%, 25% or 50% days against the other days,
  tested family-wise like the Events lab.
- *Across countries*: each country's average of your variable against its charts' average, one dot per
  country, Pearson and Spearman correlations with t-tests.

You also pick the variable, the daily aggregation (mean, sum, max, min, count), the countries (all, a
region, one country), the chart measure and the window. The aligned data downloads as CSV.

## Speed

Measured in this repository's sandbox (headless Chromium with a software GPU, the slowest place it runs):

| | Before | After |
|---|---|---|
| HTML file: time to interactive | 3.1–4.5 s | 0.5–0.9 s |
| Switching the period | 220–310 ms | 3–5 ms |
| Scrolling (software GPU) | 13–16 fps, half the frames over 50 ms | 42–51 fps (lite effects), 28–30 fps (full) |
| Shiny: start to first response | about 6 s | about 2 s |
| Shiny: each page request | 0.85–2.8 s | 0.03–0.06 s |
| Explore, a 43,000-row upload, checked and compared (Shiny, browser and server) | – | 2.1 s |
| Explore, a 190,000-row, 4.5 MB upload (Shiny) | – | 8.3 s |

What changed: chapters render when they come near the screen (a period switch only marks them out of
date); charts learn their size from a `ResizeObserver` instead of forcing layouts; the other periods' story
decks wait in inert `<template>`s; offscreen chapters use `content-visibility: auto`; scroll work is
throttled to one frame; blurred blobs became gradients. *Lite effects* (no backdrop blur, no ambient
motion, flat shadows) switch on by themselves on software-rendered GPUs like sandboxes and remote desktops;
the footer has a Full/Lite switch, and `?lite` or `?full` in the address override it. In R: the app attaches
only `shiny`, reads an uncompressed cache, and serves a pre-rendered page.

## The chapters

One long page, like lumenJourney: a glass navigation bar with the chapters, a floating period pill
(All time, 2023, 2024, 2025) that rewraps *every* number, a cinema (dark) and a paper (light) theme.

| Chapter | Module | What it shows | Was |
|---|---|---|---|
| Hero | `R/mod_hero.R` | headline promise, count-up stats, period chips | – |
| Wrapped | `R/mod_wrapped_story.R`, `R/story_slides.R` | 17 story cards per period: autoplay with progress bars, pause, keyboard (← → P F), full screen | Wrapped Story (9 cards) |
| At a glance | `R/mod_overview.R` | six big-number tiles with mini charts; the chart dominators with search and sort | Global Overview |
| Journey | `R/mod_journey.R` | scroll-driven steps: 72 dots (one per country) regroup by region, then line up by happiness, danceability, energy, speechiness, acousticness, local songs | Insights (country ranking) |
| Trends | `R/mod_insights.R` | the world's mood day by day (annotated), names on repeat, rising stars | Insights |
| You | `R/mod_you.R`, `R/you.R`, `js/you-engine.js`, `js/you.js` | your Spotify history (extended or account data, JSON or the zip): numbers, top songs and artists by year (with previews), habits, hours, countries, your sound against your country's charts and the world's, taste twins, early finds, chart hits, your mood against the charts, you and the news | – |
| Events lab | `R/mod_events.R`, `R/events.R`, `R/news.R`, `js/engine.js`, `js/events.js` | test an event: verdict, eight measures, days around it, one dot per country, songs, headlines | – |
| News desk | `R/mod_news.R`, `R/news_desk.R`, `R/news.R`, `js/news.js` | stories across outlets: coverage bars (ownership, framing, based in, lean), intensity, places, blind spots, the charts' reaction; story sheets; the source registry; Fetch latest (Shiny) | – |
| Stock markets | `R/mod_stocks.R`, `R/stocks.R`, `js/stocks.js` | market crashes tested as events; 15 indexes against their countries' charts: day by day, the worst days, across countries | – |
| Explore | `R/mod_explore.R`, `R/eda.R`, `js/eda-engine.js`, `js/explore.js` | your own data (CSV or JSON): checks, then over time, top days and across countries | – |
| Countries | `R/mod_country.R` | "Comparing *country* with *the world or another country*": a verdict with a difference plot, key numbers, paired audio bars, the country's top songs, its local heroes | Country Deep Dive |
| The sound | `R/mod_audio_dna.R` | the hit formula: a bubble chart with both axes selectable; the average hit | Audio DNA |
| Song sheet | `js/worldwrapped.js` | any song: reach, best rank, points, where it charted country by country, and its preview | – |
| Player dock | `R/page.R`, `js/worldwrapped.js` | 30-second previews through Spotify's embedded player | – |

plotly, DT and bslib are gone: charts and lists are drawn by the front end in SVG and HTML, so the
look is Lumen's and the HTML file stays small and offline.

### The story cards

Each card is one function in `R/story_slides.R` that takes the period's data and returns
`list(id, title, tag)`, or `NULL` when the data cannot support it (the deck then simply skips it).
Every sentence is computed from the data.

The deck: the planet pressed play · the anthem · the podium · names on repeat · number one,
everywhere · the longest reign · the world's heartbeat · vibe check · mood swings · local heroes ·
biggest climber · parental advisory · the length of a hit · the key of the world · throwbacks · the
December effect · the news effect (the period's strongest clear event, with the song that rose most
with it) · your turn.

To add a card: write `card_mine <- function(p) { ...; list(id = "mine", title = "...", tag = htmltools::tagList(...)) }`
with the helpers of that file (`st_tag()`, `st_title()`, `st_big()`, `st_bar()`, `st_duo()`...), give it
an accent in `WW_SLIDE_ACCENTS` (`R/lumen.R`) and add it to `WW_STORY_CARDS`.

## How it works

```
data-raw/spotify_dataset.parquet   (or options(WorldWrapped.data = ...))
  └─ R/data.R        ww_read_charts(), ww_prepare()          clean rows (the Global Top 50 gets code GLOBAL)
  └─ R/analysis.R    ww_build_bundle()                        every chapter, for every period
  └─ R/events.R      ww_build_events()                        country-day panel, catalogue, each event tested
       ├─ inst/extdata/events/*.csv       curated events (ww_read_events())
       └─ news articles                   spikes (R/news.R: ww_news_episodes(), ww_news_events())
  └─ R/you.R         ww_build_catalogue()                     every charted song, for matching your listening
  └─ R/media.R       ww_media_fetch(), ww_media_payload()    covers and previews, stored in the media folder, served to the page
  └─ R/stocks.R      ww_build_stocks()                        the index experiments (when closes were fetched)
  └─ R/news_desk.R   ww_build_news()                          stories, indicators, the charts' reaction
       ├─ inst/extdata/news/articles.csv.gz   the Guardian snapshot (built by data-raw/news.R)
       ├─ <cache>/news/fetched.csv.gz         ww_news_fetch(): Guardian API, RSS/Atom/RDF, GDELT, NewsAPI
       └─ inst/extdata/news/sources.csv       the registry (ww_news_sources())
  └─ R/cache.R       ww_load_bundle()                         tools::R_user_dir("WorldWrapped", "cache"), keyed by the file's md5
        └─ R/page.R + R/mod_*.R   ww_page_html(bundle, mode)  the markup (same for both hosts; cached)
        └─ R/delivery.R           ww_payload() -> JSON        the data (taiga_json_script)
              ├─ Shiny:  ww_app() + ww_server(): input$ww_msg -> handler -> "ww-msg"   (taiga DLV-11)
              └─ HTML:   ww_export_html() -> taiga_export_html()
inst/app/www/js/engine.js        the events experiment (pure; the same arithmetic as R/events.R)
inst/app/www/js/eda-engine.js    Explore: the upload checks (CSV and JSON) and the analyses (pure; the same as R/eda.R)
inst/app/www/js/worldwrapped.js  reads data-mode: LocalTransport (HTML) or ShinyTransport (Shiny); lazy chapters
inst/app/www/js/events.js        the Events lab, plugged into the app
inst/app/www/js/news.js          the news desk, plugged into the app
inst/app/www/js/you-engine.js    You: reading Spotify files, summary, matching (pure; the same as R/you.R)
inst/app/www/js/you.js           You, plugged into the app (zip reading, the cards)
inst/app/www/js/stocks.js        Stock markets, plugged into the app
inst/app/www/js/explore.js       Explore, plugged into the app
```

- **taiga** is used for delivery and audits: `taiga_json_script()`, `taiga_check_assets()`,
  `taiga_export_html()`, `taiga_contrast()` and `taiga_css_vars()` (in the tests). It is a suggested
  package: when it is not installed, WorldWrapped uses a vendored copy of those few helpers
  (`R/taiga_lite.R`, MIT, same behaviour), so the package never reads code from outside itself.
- **Measures**, explained in the UI next to every number: a *chart entry* is one song on one country's
  chart on one day; *chart points* are 50 a day at #1 down to 1 at #50, in every country; *reach* is the
  number of country charts a song was on; *the world* is all country charts together, with the Global Top 50
  kept apart so songs are not counted twice. (The previous version counted the Global chart, whose
  country code is empty, as a 73rd "country".)

## Design notes (taiga Lumen)

- **Tokens.** Every colour, radius, shadow, easing and layout constant is a `--ww-*` custom property
  under one root class, `.ww`, for the cinema theme and `.ww[data-theme="paper"]`. Values come from
  `taiga/inst/css/lumen-tokens.css` and lumenJourney's extracted tokens
  (`taiga/inst/extdata/tokens/lumenJourney.json`). Nothing styles the host page.
- **Accent.** lumenJourney's blue (`#2997ff` for text and focus) with a violet-to-pink gradient on key
  words. Filled buttons use `#0071e3`, because white on `#2997ff` is only 3.0:1 (LUM-V-04). Spotify green
  was retired as the brand colour: green is Lumen's semantic "good" (LUM-V-05), and rising stars use it.
  The story cards keep a vivid per-card palette (`WW_SLIDE_ACCENTS`) on a stage that stays dark in both
  themes, like a screen. Audio features have a domain palette (`WW_FEATURE_META`) that reaches 3:1 on both
  canvases.
- **Type.** The system stack, no web fonts (LUM-V-09); tight, heavy display type with gradient key
  words; tabular numerals; the paper theme switches to lumenJourney's editorial light weights.
- **Glass** only on what floats: the nav after scrolling, the period pill, the journey's step cards, the
  tooltip, with a solid fallback (LUM-V-07). Ambient bokeh is fixed, slow (26–40 s) and off in print and
  capture mode (`?capture`).
- **Motion** uses Lumen's two curves; every count-up ends on its true value; reduced motion, print and
  capture all get still states. Keyboard: every control is a button, link, select or radio group, with
  visible focus rings; the story has arrow keys, P and F; the song sheet traps focus and closes on Esc.
- **Conformance is tested** (`tests/testthat/test-design.R`): text contrast in both themes, button
  label contrast, domain colours, one root class for every rule, reduced motion, focus, glass fallback,
  print, capture and slow ambient loops.

## Tests and tools

| | |
|---|---|
| `devtools::test()` | 1,674 checks. Explore: 131 files, 78 delimited-text and 53 JSON (with the three Spotify templates) (good ones, inconsistent ones, and programs, scripts, markup, code, formulas, payloads, invalid or hostile JSON that must be refused) checked by R and by the browser validator with identical verdicts, checks, wording and values; JSON flattening, key order, duplicate keys, numbers, shapes and limits; the Spotify templates; every file signature and forbidden extension; dates, time zones and calendars; the analyses finding planted links, a calibration of false alarms, and R-browser agreement; the Shiny server check and the chunked upload. News desk: the registry, dates in every format, RSS 2.0 / Atom / RDF / Guardian / GDELT / NewsAPI parsing (fixtures), topics and framing, fetching every connector offline from `file://` fixtures (append, de-duplication, failures), stories and indicators (one and several outlets), the page and the Shiny handler, colour contrast. Also: data cleaning, chart points, periods, countries, search, story cards, the journey, the Shiny transport, embedded vs served parity, the page cache, the offline HTML file, Lumen conformance, the events experiment and its browser twin. You: normalised keys and hashes (R against the browser on tricky strings), reading the extended history, the account data and its podcast file, folders and repeated files, the documentation's timestamp forms, the summary's rules, matching by id and by title, the browser's reading, summary and matching against R's on the templates, your-window tests (a planted week is found; noise flags about one window in twenty), the page, the catalogue and the handlers, preview buttons. Stock markets: the registry, Stooq and FRED formats, fetching from files, the experiments (planted links found, noise not, p-values never smaller after adjustment), the market shocks, the page. Media: Spotify embed pages, oEmbed and iTunes answers (local copies), JPEG sizes, fetching, resizing, storing, skipping what is stored, what the page and the Shiny handler get, the player and sound switches in the page. A perfect correlation has p = 0 in R and in the browser |
| `python tools/smoke.py dist/worldwrapped.html` | headless browser check of the HTML file: no console errors, every chapter renders (news desk, You and stock markets included), an Explore example, a refused CSV, a Spotify JSON example, a refused JSON, a story sheet, the made-up Spotify history read and compared, the preview dock, a period switch, a song sheet |
| `Rscript tools/doctor.R` | checks a copy of the project for the usual causes of test and check failures (see below) |
| `python tools/smoke.py http://127.0.0.1:7002` | the same against a running Shiny app |
| `python tools/screenshots.py [url]` | regenerates `docs/features/` (1440 × 900 at 2×, JPEG 90, 4:4:4) and its `manifest.json` |

The Python tools need `playwright` (and `pillow` for screenshots). Tests that need the real data read the
analysis cache when it exists and are skipped otherwise; the JavaScript parity tests need Node.js.

## Troubleshooting

**"`ww_app` masks `WorldWrapped::ww_app()`" when the app starts; `global.R` and `www` in the check's
top-level files; `data` warnings.** These come from files of the old app-folder layout left in the
project folder: copying a new version over an old one adds files but does not delete the old ones.
Shiny runs an old `global.R` before `app.R`, and that `global.R` `source()`s `R/`, which puts copies of the
package's functions in the global environment. This version ships an empty `global.R` (so copying it
replaces the old one), and its build ignores `global.R`, `www/` and `data/`; the chart file is still found
in the old `data/spotify_dataset.parquet` (better: move it to `data-raw/`). Then delete `www/` and `data/`.
A `.DS_Store` in the check directory is Finder's, from browsing `WorldWrapped.Rcheck`.

**The app is slow to start.** The first start builds the analysis cache from the chart file (a minute or
two); later starts read it (about a second after the package has loaded). If the chart file is not found,
the app runs on a synthetic sample (the navigation says "Sample data"): since this version that sample is
cached too. In the old layout the chart file sat in `data/` and was not found, so the sample was rebuilt at
every start, and the old `global.R` loaded everything a second time.

**The test "across countries ... correct correlations" fails with `actual: NA, expected: 0`.** On some
machines a perfect correlation comes out as exactly r = 1, for which the p-value code returned "missing";
it now returns 0, as `cor.test()` does, in R and in the browser (with a test that forces it).

### "Objects listed as exports, but not present in namespace"

If `devtools::test()` says `Objects listed as exports, but not present in namespace: run_app,
ww_data_path, ...` and `devtools::check()` fails with `undefined exports`, the `NAMESPACE` file and the
`R/` folder come from two different versions: the `NAMESPACE` lists this version's exported functions, but
the `R/` being loaded is older (it lacks `R/paths.R`, `R/news_desk.R` and friends, or an older
`R/delivery.R` without `run_app()`). The "`ww_app` masks `WorldWrapped::ww_app()`" conflicts mean that
copies of the package's functions also sit in your global environment (a file was `source()`d, the old
`global.R` ran, or RStudio restored a `.RData`).

1. Run `Rscript tools/doctor.R` in the project folder. It lists the missing files, the exports without
   a definition (and the file that defines each), a `Collate` field that leaves files out, and stray
   copies in your session.
2. Replace the whole project folder (at least `R/`, `NAMESPACE`, `man/`, `inst/`, `tests/`,
   `DESCRIPTION`) with this version's. Note that many of this version's files are new and not yet
   committed in git (`git status` lists them as untracked): copy the folder, not a git diff.
3. Restart R (Session > Restart R; untick "Restore .RData into workspace" in Tools > Global Options), then
   `devtools::document()`, `devtools::test()`, `devtools::check()`.

## Package and check

The project is the R package **WorldWrapped** (0.0.0.9000). What changed to make `devtools::check()`
clean (against the `00check.log` it came with):

| Check result | Fix |
|---|---|
| ERROR: tests could not find `ww_build_bundle` | `tests/testthat.R` is the standard `test_check("WorldWrapped")`; the helpers no longer `source()` `R/` (testthat loads the package) and point the cache at a temporary folder |
| WARNING: `data/` with non-data files | no `data/`: the parquet file moved to `data-raw/` (not shipped), events, examples and the news snapshot to `inst/extdata/`, the raw Guardian files to `data-raw/news/` |
| WARNING: non-ASCII characters in `R/news.R` | escaped (`\u00e9`...); every file in `R/` is ASCII |
| WARNING: undeclared imports; `requireNamespace()` of arrow and taiga | `DESCRIPTION` imports dplyr, htmltools, jsonlite, shiny, tibble, tidyr (and base packages); arrow, curl, taiga, xml2, testthat, withr are suggested and used behind `requireNamespace()` |
| WARNING: undocumented arguments | every exported function is documented with roxygen2 (`man/`): `run_app()`, `ww_app()`, `ww_load_bundle()`, `ww_export_html()`, `ww_data_path()`, `ww_read_charts()`, `ww_eda_validate()`, `ww_news_sources()`, `ww_news_fetch()`, `ww_you_read()`, `ww_you_summary()`, `ww_indexes()`, `ww_indexes_fetch()`; internal helpers are plain comments |
| WARNING: files with future timestamps | the zip kept the original clock; every file is re-stamped |
| NOTE: hidden files, non-standard top-level files | `.Rbuildignore` covers `app.R`, `requirements.R`, `renv.lock`, `data-raw`, `dist`, `docs`, `tools`, `taiga`, tarballs, `R/_disable_autoload.R` |
| NOTE: no visible binding for global variables | `R/globals.R` (`utils::globalVariables()` for dplyr's columns); `stats::runif()` |
| NOTE: installed size 54 MB | 3.7 MB: the data is no longer inside the package |
| Examples over 5 s | `ww_load_bundle()`'s example is `\donttest{}` |

Result here, with `R CMD check --as-cran --no-manual` (R 4.3.3, arrow and taiga not installed,
`_R_CHECK_FORCE_SUGGESTS_=false` as `devtools::check()` sets it): **0 errors, 0 warnings, 1 note**
("unable to verify current time": the sandbox has no network). Offline, `R CMD check` also needs the
suggested packages `jpeg` and `magick` installed (it looks missing suggested packages up on CRAN); online
that is automatic, and neither is required to use the package.

`DESCRIPTION` is written fresh (yours was not in the upload): merge your `Authors@R`, URL and BugReports.
The licence is MIT with a placeholder copyright holder in `LICENSE`.

## Notes

- `renv.lock` still lists plotly, DT, bslib and stringr, which the app no longer uses, and does not list
  taiga, curl or xml2. Run `renv::snapshot()` after `source("requirements.R")` to refresh it.
- The raw Guardian files (`data-raw/news/guardian/`, 38 MB, with the `append_csv.R` helper that came with
  them) cover June 2023 to June 2026. `Rscript data-raw/news.R` rebuilds `inst/extdata/news/articles.csv.gz`
  (the on-topic articles) after changing them or the topic rules.
- Data: Spotify's daily Top 50 per country from 18 October 2023 to 11 June 2025. 2023 and 2025 are
  partial years and are marked as such in the period chips. An unofficial analysis, not affiliated with
  Spotify.
