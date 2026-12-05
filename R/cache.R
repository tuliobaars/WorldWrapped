# Caches, so the app starts in about a second and never touches the raw rows. They live in
# ww_cache_dir() (tools::R_user_dir("WorldWrapped", "cache") unless set otherwise):
#   worldwrapped.rds   the bundle: every chapter for every period, the Events lab, the news desk
#   chart-days.rds     every chart entry as 4 integers (day, country, song, rank); read only when the
#                      Shiny app looks for the songs that rose during a user's event
#   page-shiny.html    the rendered page, so no request re-renders the tag tree
# The bundle is keyed by the chart file's md5; the page by the bundle and the package code.
# Function definitions only.

ww_cache_path <- function(name = "worldwrapped.rds") file.path(ww_cache_dir(), name)

ww_fingerprint <- function(path) {
  if (is.na(path) || !file.exists(path)) return(NA_character_)
  paste(file.size(path), unname(tools::md5sum(path)), sep = ":")
}

#' Load (or build) the analysis bundle
#'
#' Everything the app shows is computed once from the chart file and cached. The cache is used when it
#' matches the chart file's md5 and the bundle version; otherwise the bundle is rebuilt (a couple of
#' minutes for the full data; it needs 'arrow' to read parquet) and cached. Without a chart file a
#' small synthetic sample is used, and the app says so.
#'
#' @param data_path Path of the chart file (parquet, csv or rds), or `NA` for the synthetic sample.
#'   Defaults to [ww_data_path()].
#' @param cache Path of the bundle cache file.
#' @param rebuild Rebuild even when the cache is valid?
#' @param progress Print progress messages?
#' @return The bundle: a list with the periods, every chapter's data, the Events lab and the news desk.
#' @examples
#' \donttest{
#' b <- ww_load_bundle(data_path = NA, progress = FALSE)   # the synthetic sample (a few seconds)
#' b$periods
#' }
#' @export
ww_load_bundle <- function(data_path = ww_data_path(), cache = ww_cache_path(), rebuild = FALSE, progress = TRUE) {
  fp <- ww_fingerprint(data_path)
  if (!is.na(fp) && !rebuild && file.exists(cache)) {
    b <- tryCatch(readRDS(cache), error = function(e) NULL)
    if (!is.null(b) && identical(b$version, WW_BUNDLE_VERSION) && identical(b$fingerprint, fp)) return(ww_refresh_extras(b, cache))
  }
  if (is.na(fp)) {
    if (progress) {
      if (!is.na(data_path)) warning("WorldWrapped: chart file not found at ", data_path, "; using synthetic sample data.", call. = FALSE)
      else message("WorldWrapped: no chart file (data-raw/spotify_dataset.parquet, or options(WorldWrapped.data = ...)): ",
                   "running on a small synthetic sample.")
    }
    # the sample is cached too (keyed by the code), so a start without data is quick as well
    sf <- file.path(dirname(cache), "sample.rds")
    key <- paste(WW_BUNDLE_VERSION, ww_code_key())
    if (!rebuild && file.exists(sf)) {
      b <- tryCatch(readRDS(sf), error = function(e) NULL)
      if (!is.null(b) && identical(b$sample_key, key)) return(b)
    }
    b <- ww_build_bundle(ww_prepare(ww_sample_charts()), source = "sample", sample = TRUE, progress = FALSE)
    b$fingerprint <- fp
    b$sample_key <- key
    try({ dir.create(dirname(sf), showWarnings = FALSE, recursive = TRUE); saveRDS(b, sf, compress = FALSE) }, silent = TRUE)
    return(b)
  }
  if (progress) message("WorldWrapped: building the analysis cache from ", data_path, " (once per data file: a minute or two; ",
                        "later starts take seconds) ...")
  t0 <- Sys.time()
  df <- ww_prepare(ww_read_charts(data_path))
  b <- ww_build_bundle(df, source = basename(data_path), progress = progress)
  b$fingerprint <- fp
  dir.create(dirname(cache), showWarnings = FALSE, recursive = TRUE)
  if (!is.null(b$events$chart_days)) {
    saveRDS(b$events$chart_days, file.path(dirname(cache), "chart-days.rds"))
    b$events$chart_days <- NULL
  }
  b$stocks_key <- ww_fingerprint(ww_indexes_file())
  b$news_key <- ww_fingerprint(ww_news_fetch_file())
  saveRDS(b, cache, compress = FALSE)   # uncompressed: reads about twice as fast
  if (progress) message(sprintf("WorldWrapped: cache written to %s in %.0f s", cache, as.numeric(difftime(Sys.time(), t0, units = "secs"))))
  b
}

# Every chart entry (for the songs of user events), from the bundle or lazily from its own cache file.
ww_chart_days <- local({
  memo <- NULL
  function(bundle) {
    if (!is.null(bundle$events$chart_days)) return(bundle$events$chart_days)
    if (is.null(memo)) {
      f <- ww_cache_path("chart-days.rds")
      if (file.exists(f)) memo <<- readRDS(f)
    }
    memo
  }
})

# A fingerprint of the package code (the R sources under load_all, the lazy-load database when installed).
ww_code_key <- function() {
  dir <- system.file("R", package = "WorldWrapped")
  files <- if (nzchar(dir)) list.files(dir, full.names = TRUE) else character()
  paste(c(WW_VERSION, unname(tools::md5sum(files))), collapse = "|")
}

# The rendered page. Cached on disk for the real data; rendered on the fly for the sample.
ww_page_html <- function(bundle, mode = c("shiny", "html"), theme = "dark") {
  mode <- match.arg(mode)
  render <- function() as.character(ww_page(bundle, mode, theme = theme))
  if (isTRUE(bundle$sample) || is.na(bundle$fingerprint %||% NA)) return(render())
  key <- paste(c(bundle$fingerprint, bundle$built_at, bundle$stocks_key %||% "", bundle$news_key %||% "", ww_media_key(), theme, ww_code_key()), collapse = "|")
  f <- ww_cache_path(paste0("page-", mode, ".html"))
  kf <- paste0(f, ".key")
  if (file.exists(f) && file.exists(kf) && identical(readLines(kf, warn = FALSE), key)) {
    html <- readChar(f, file.size(f), useBytes = TRUE)
    Encoding(html) <- "UTF-8"
    return(html)
  }
  html <- render()
  dir.create(dirname(f), showWarnings = FALSE, recursive = TRUE)
  con <- file(f, open = "wb"); writeBin(charToRaw(enc2utf8(html)), con); close(con)
  writeLines(key, kf)
  html
}

# Index data or news fetched after the cache was built (ww_indexes_fetch(), ww_news_fetch(), or the
# Shiny app's fetch buttons): the stock market experiments and the news desk are rebuilt (seconds) and
# the cache updated, without rebuilding the rest. (The Events lab's news events follow at the next
# full rebuild: Rscript tools/build.R --rebuild.)
ww_refresh_extras <- function(b, cache) {
  sk <- ww_fingerprint(ww_indexes_file()); nk <- ww_fingerprint(ww_news_fetch_file())
  if ((identical(b$stocks_key, sk) && identical(b$news_key, nk)) || is.null(b$events)) return(b)
  if (!identical(b$stocks_key, sk)) { b["stocks"] <- list(ww_build_stocks(ww_indexes_load(), b$events$panel)); b$stocks_key <- sk }
  if (!identical(b$news_key, nk)) { b["news"] <- list(ww_build_news(ww_news_load(), ww_news_sources(), b$events)); b$news_key <- nk }
  try(saveRDS(b, cache, compress = FALSE), silent = TRUE)
  b
}
