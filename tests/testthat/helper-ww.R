# Helpers for the tests (testthat loads the package, with its internal functions, before this file).
# A small bundle is built from the synthetic sample (fast, deterministic); tests that need the real
# data use the user's analysis cache when it exists, and are skipped otherwise.

# the user's real cache, looked up before the tests point the cache somewhere temporary
if (is.null(getOption("WorldWrapped.test_real_cache"))) options(WorldWrapped.test_real_cache = ww_cache_path())
ww_real_cache <- getOption("WorldWrapped.test_real_cache")
options(WorldWrapped.cache = file.path(tempdir(), "ww-test-cache"), WorldWrapped.data = "")

# Small event and news files for the sample's dates (Nov 2024 - Feb 2025).
sample_event_dirs <- local({
  d <- NULL
  function() {
    if (!is.null(d)) return(d)
    root <- tempfile("ww-events-")
    ev <- file.path(root, "events"); nw <- file.path(root, "news")
    dir.create(ev, recursive = TRUE); dir.create(nw, recursive = TRUE)
    writeLines(c("id,name,start,end,category,places,description,reference",
                 "xmas,Christmas,2024-12-24,2024-12-26,Holiday & culture,ALL,,Christmas",
                 "br-party,A party in Brazil,2025-01-10,2025-01-16,Culture,BR,,",
                 "europe-week,A European week,2025-02-01,2025-02-07,Sport,region:Europe,,",
                 "too-early,Too early,2024-11-02,2024-11-03,Other,US,,"), file.path(ev, "events.csv"))
    days <- seq(as.Date("2024-11-01"), as.Date("2025-02-28"), by = "day")
    # the raw Guardian format (data-raw/news/guardian), turned into the compact article table
    n <- ifelse(days >= as.Date("2025-01-20") & days <= as.Date("2025-01-22"), 12L, ifelse(seq_along(days) %% 9 == 0, 1L, 0L))
    rows <- unlist(lapply(seq_along(days), function(i) if (n[i]) sprintf(
      "%sT10:00:00Z;storm;The Guardian;\"Weather; Japan\";Storm batters Japan coast (%d);Heavy storm in Tokyo;https://example.org/%d-%d;World news",
      format(days[i]), seq_len(n[i]), i, seq_len(n[i]))))
    writeLines(c("data;pais;fonte;tema;titulo;lide;link;secao", rows), file.path(nw, "guardian_storm_3anos.csv"))
    articles <- ww_news_compact(ww_news_relevant(ww_read_news(nw)), source = "guardian")
    d <<- list(events = ev, news = nw, articles = articles)
    d
  }
})

sample_bundle <- local({
  b <- NULL
  function() {
    if (is.null(b)) {
      dirs <- sample_event_dirs()
      b <<- suppressWarnings(ww_build_bundle(ww_prepare(ww_sample_charts()), source = "sample", sample = TRUE, progress = FALSE,
                                             events_dirs = dirs$events, articles = dirs$articles))
    }
    b
  }
})

real_bundle <- function() {
  testthat::skip_if_not(file.exists(ww_real_cache), "no analysis cache (run Rscript tools/build.R)")
  b <- readRDS(ww_real_cache)
  testthat::skip_if_not(identical(b$version, WW_BUNDLE_VERSION), "the analysis cache is out of date (run Rscript tools/build.R)")
  b
}

# Parse the JSON embedded in a page (taiga_json_script writes every "<" as \u003c).
page_json <- function(html) {
  m <- regmatches(html, regexpr('(?s)<script type="application/json" id="ww-data">.*?</script>', html, perl = TRUE))
  jsonlite::fromJSON(sub("</script>$", "", sub('^<script type="application/json" id="ww-data">', "", m)), simplifyVector = FALSE)
}
