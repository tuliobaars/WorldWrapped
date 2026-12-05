# Stock markets: do the charts feel the markets? The main stock indexes of the countries with a chart,
# set against what those countries' charts sounded like, with the Explore chapter's tests:
#   1. day by day   each index's daily return against its country's daily change in chart happiness
#                   (and energy), at lags of up to a week either way; tested against copies of the
#                   return series shifted by whole weeks; the p-values are then adjusted across the
#                   indexes (Benjamini-Hochberg), so testing fifteen indexes does not manufacture a find.
#   2. bad days     the chart measures the day after the index's worst 5% of days, against the other
#                   days; family-wise across the eight measures (as in the Events lab).
#   3. across       each country's index return and volatility over the charts' period against its
#                   charts' average happiness and energy: one dot per country.
#   4. shocks       market crashes as events in the Events lab (inst/extdata/events: Economy & markets).
# The index data is not shipped: ww_indexes_fetch() downloads daily closes (Stooq, no key) into the
# cache; the next build (or "Fetch index data" in the Shiny app) runs the experiments.
# Function definitions only.

#' The stock indexes WorldWrapped can compare with the charts
#'
#' The registry of stock indexes (one per country with a chart, where a free daily series exists):
#' name, country, currency, and the data source and symbol.
#'
#' @param file The registry (a CSV file); by default the one shipped with the package.
#' @return A data frame, one row per index.
#' @examples
#' ww_indexes()[, c("name", "country", "symbol")]
#' @export
ww_indexes <- function(file = ww_extdata("stocks", "indexes.csv")) {
  if (!nzchar(file) || !file.exists(file)) stop("WorldWrapped: stock index registry not found", call. = FALSE)
  utils::read.csv(file, stringsAsFactors = FALSE, colClasses = "character", encoding = "UTF-8", na.strings = character())
}

ww_indexes_file <- function() file.path(ww_cache_dir(), "stocks", "indexes.csv.gz")

# Daily closes from a CSV in Stooq's format (Date,Open,High,Low,Close,Volume) or FRED's
# (observation_date or DATE, then the series, "." for missing).
ww_indexes_parse <- function(text, id) {
  d <- utils::read.csv(text = text, stringsAsFactors = FALSE, colClasses = "character", check.names = FALSE)
  names(d) <- tolower(names(d))
  dc <- intersect(c("date", "observation_date"), names(d))
  if (!length(dc)) stop("no date column (", if (nchar(text) < 120) trimws(text) else "unexpected answer", ")")
  vc <- if ("close" %in% names(d)) "close" else setdiff(names(d), dc)[1]
  v <- suppressWarnings(as.numeric(d[[vc]]))
  out <- data.frame(date = as.Date(d[[dc[1]]]), id = id, close = v, stringsAsFactors = FALSE)
  out[!is.na(out$date) & !is.na(out$close) & out$close > 0, ]
}

#' Download daily stock index closes
#'
#' Fetches the daily closes of the indexes in the registry ([ww_indexes()]) from Stooq (CSV, no key)
#' for the window `from` to `to`, and writes them to the cache, where the next analysis build and the
#' Shiny app's stock market chapter read them. Needs the 'curl' package and a network connection; an
#' index that fails is reported and skipped.
#'
#' @param ids Ids of the indexes to fetch (default: all).
#' @param from,to The window (default: the charts' period).
#' @param indexes The registry.
#' @param file The cache file.
#' @param url The Stooq download address (a `file://` folder with `<id>.csv` files works too, for tests
#'   and offline mirrors).
#' @param pause Seconds between two requests.
#' @param quiet Suppress progress messages?
#' @return A data frame, one row per index: `id`, `ok`, `days`, `message`.
#' @examples
#' \dontrun{
#' ww_indexes_fetch()
#' }
#' @export
ww_indexes_fetch <- function(ids = NULL, from = as.Date("2023-09-01"), to = as.Date("2025-06-30"), indexes = ww_indexes(),
                             file = ww_indexes_file(), url = "https://stooq.com/q/d/l/", pause = 1, quiet = FALSE) {
  sel <- if (is.null(ids)) indexes else indexes[indexes$id %in% ids, ]
  got <- list(); status <- list()
  for (i in seq_len(nrow(sel))) {
    x <- sel[i, ]
    res <- tryCatch({
      txt <- if (startsWith(url, "file://")) {
        paste(readLines(file.path(sub("^file://", "", url), paste0(x$id, ".csv")), warn = FALSE), collapse = "\n")
      } else {
        Sys.sleep(pause)
        ww_news_get(url, list(s = x$symbol, d1 = format(as.Date(from), "%Y%m%d"), d2 = format(as.Date(to), "%Y%m%d"), i = "d"))
      }
      d <- ww_indexes_parse(txt, x$id)
      if (!nrow(d)) stop("no data")
      list(ok = TRUE, rows = d, message = sprintf("%d days, %s to %s", nrow(d), min(d$date), max(d$date)))
    }, error = function(e) list(ok = FALSE, rows = NULL, message = conditionMessage(e)))
    if (!quiet) message("WorldWrapped stocks: ", x$name, ": ", res$message)
    status[[length(status) + 1L]] <- data.frame(id = x$id, ok = res$ok, days = NROW(res$rows), message = res$message, stringsAsFactors = FALSE)
    if (!is.null(res$rows)) got[[length(got) + 1L]] <- res$rows
  }
  if (length(got) && !is.null(file)) {
    new <- do.call(rbind, got)
    old <- ww_indexes_load(file)
    if (!is.null(old)) new <- rbind(old[!old$id %in% unique(new$id), ], new)
    dir.create(dirname(file), showWarnings = FALSE, recursive = TRUE)
    con <- gzfile(file, "w")
    utils::write.csv(data.frame(date = format(new$date), id = new$id, close = new$close), con, row.names = FALSE)
    close(con)
  }
  do.call(rbind, status)
}

ww_indexes_load <- function(file = ww_indexes_file()) {
  if (!file.exists(file)) return(NULL)
  d <- utils::read.csv(file, stringsAsFactors = FALSE, colClasses = c("character", "character", "numeric"))
  d$date <- as.Date(d$date)
  d[!is.na(d$date) & !is.na(d$close), ]
}

# Benjamini-Hochberg adjusted p-values (stats::p.adjust, kept explicit for the front end's wording).
ww_bh <- function(p) stats::p.adjust(p, method = "BH")

# The experiments. idx: ww_indexes_load(); panel: the Events lab's country-day panel.
ww_build_stocks <- function(idx, panel, registry = ww_indexes(), q = 0.05, maxlag = 7L) {
  if (is.null(idx) || !nrow(idx)) return(NULL)
  dates <- panel$dates; nd <- length(dates)
  reg <- registry[registry$id %in% unique(idx$id) & registry$country %in% panel$codes, ]
  if (!nrow(reg)) return(NULL)
  metrics <- WW_EVENT_METRICS$key
  series <- list(); rows <- list(); bad <- list()
  for (k in seq_len(nrow(reg))) {
    x <- idx[idx$id == reg$id[k], ]
    x <- x[order(x$date), ]
    ret <- c(NA, diff(log(x$close)))                        # daily log return, from one trading day to the next
    r <- rep(NA_real_, nd); lv <- rep(NA_real_, nd)
    at <- match(x$date, dates)
    r[at[!is.na(at)]] <- ret[!is.na(at)]
    lv[at[!is.na(at)]] <- x$close[!is.na(at)]
    ci <- match(reg$country[k], panel$codes)
    val <- panel$values$valence[, ci]; en <- panel$values$energy[, ci]
    dv <- c(NA, diff(val)); de <- c(NA, diff(en))
    a <- 1L; b <- nd
    days <- sum(!is.na(r))
    if (days < 60) next
    lc_v <- tryCatch(ww_eda_lagcor(r, dv, a, b, maxlag), error = function(e) NULL)
    lc_e <- tryCatch(ww_eda_lagcor(r, de, a, b, maxlag), error = function(e) NULL)
    lag0 <- ww_eda_cor(r, dv)
    # the day after the worst days: x = minus the return, moved one day later
    neg <- c(NA, -r[-nd])
    ys <- lapply(stats::setNames(metrics, metrics), function(m) panel$values[[m]][, ci])
    hl <- tryCatch(ww_eda_highlow(neg, ys, a, b, q = q), error = function(e) NULL)
    rows[[length(rows) + 1L]] <- data.frame(
      id = reg$id[k], name = reg$name[k], country = reg$country[k], days = days,
      first = format(min(x$date)), last = format(max(x$date)),
      total_return = x$close[nrow(x)] / x$close[1] - 1, volatility = stats::sd(ret, na.rm = TRUE) * sqrt(252),
      happiness = mean(val, na.rm = TRUE), energy = mean(en, na.rm = TRUE),
      r0 = unname(lag0[["r"]]), lag_v = if (is.null(lc_v)) NA else lc_v$lag, r_v = if (is.null(lc_v)) NA else lc_v$r_best,
      p_v = if (is.null(lc_v)) NA else lc_v$p, lag_e = if (is.null(lc_e)) NA else lc_e$lag,
      r_e = if (is.null(lc_e)) NA else lc_e$r_best, p_e = if (is.null(lc_e)) NA else lc_e$p,
      bad_days = if (is.null(hl)) NA else hl$high_days, bad_p = if (is.null(hl)) NA else hl$p_family,
      bad_metric = if (is.null(hl)) NA else names(which.max(abs(hl$z))),
      bad_diff = if (is.null(hl)) NA else hl$diff[[names(which.max(abs(hl$z)))]],
      stringsAsFactors = FALSE)
    keep <- which(!is.na(lv))
    series[[reg$id[k]]] <- list(level = round(lv, 2), valence = round(val, 4))
  }
  if (!length(rows)) return(NULL)
  tab <- do.call(rbind, rows)
  tab$q_v <- ww_bh(tab$p_v); tab$q_e <- ww_bh(tab$p_e); tab$q_bad <- ww_bh(tab$bad_p)
  across <- function(xcol, ycol) {
    ok <- !is.na(tab[[xcol]]) & !is.na(tab[[ycol]])
    n <- sum(ok)
    if (n < 5) return(NULL)
    ct <- stats::cor.test(tab[[xcol]][ok], tab[[ycol]][ok])
    cs <- suppressWarnings(stats::cor.test(tab[[xcol]][ok], tab[[ycol]][ok], method = "spearman"))
    list(x = xcol, y = ycol, n = n, r = unname(ct$estimate), p = ct$p.value, rho = unname(cs$estimate), p_rho = cs$p.value)
  }
  list(
    start = format(dates[1]), days = nd, table = tab, series = series,
    across = Filter(Negate(is.null), list(across("total_return", "happiness"), across("volatility", "happiness"),
                                          across("total_return", "energy"), across("volatility", "energy"))),
    q = q, maxlag = maxlag, fetched = format(max(idx$date))
  )
}
