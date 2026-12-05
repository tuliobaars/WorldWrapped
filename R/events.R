# Events lab: did an event coincide with a change in what the charts sounded like?
#
# The panel: one value per country and calendar day for each measure (the average of that day's chart
# entries), plus the day's #1 song.
#
# The experiment (ww_event_effect(); the same arithmetic runs in the browser, inst/app/www/js/engine.js,
# and the tests check they agree):
#   change(group)  = mean over the event window - mean over the `baseline` days before it, where a day's
#                    value for a group is the average of its countries that day (each country counts equally)
#   effect         = change(affected countries) - change(all other countries)  [difference in differences]
#                    (worldwide events have no other countries: effect = change(all countries))
#   placebo test   = the same effect for every ordinary window of the same length that starts on the
#                    same weekday and does not overlap the event (+/- the baseline). p = share of
#                    placebo effects at least as large (with +1 smoothing); z = effect / sd(placebo).
# Observational: a change during an event is not proof the event caused it. Function definitions only.

WW_EVENT_CATEGORIES <- c("Holiday & culture", "Religion", "Music release", "Music & awards", "Sport", "Politics",
                         "Disaster & weather", "Conflict & security", "Climate", "Celebrity & news", "Culture", "Economy & markets", "Other")

WW_EVENT_METRICS <- data.frame(
  key = c("valence", "energy", "danceability", "acousticness", "speechiness", "tempo", "explicit", "debuts"),
  label = c("Happiness", "Energy", "Danceability", "Acousticness", "Speechiness", "Tempo", "Explicit songs", "New entries"),
  up = c("happier", "more energetic", "more danceable", "more acoustic", "more spoken", "faster", "more explicit", "more new songs"),
  down = c("moodier", "calmer", "less danceable", "more electronic", "more sung", "slower", "cleaner", "fewer new songs"),
  scale = c(1, 1, 1, 1, 1, 250, 1, 1),          # values are stored as 16-bit fractions of this
  unit = c("pts", "pts", "pts", "pts", "pts", "BPM", "pts", "pts"),
  stringsAsFactors = FALSE
)

# ---- the panel ------------------------------------------------------------------------------------

# df: prepared chart rows (ww_prepare()); track_id: named vector tkey -> id (the "all" period ids).
ww_build_panel <- function(df, track_id, warmup = 14L) {
  mk <- df[df$country != WW_GLOBAL, c("date", "country", "name", "artists", "daily_rank", "is_explicit",
                                       "valence", "energy", "danceability", "acousticness", "speechiness", "tempo")]
  dates <- seq(min(mk$date), max(mk$date), by = "day")
  codes <- sort(unique(mk$country))
  nd <- length(dates); nm <- length(codes)
  di <- as.integer(mk$date - dates[1]) + 1L
  mi <- match(mk$country, codes)
  tid <- unname(track_id[ww_track_key(mk$name, mk$artists)])
  cell <- (mi - 1L) * nd + di                       # market-major: one block of days per market

  agg <- function(x) {
    ok <- !is.na(x)
    s <- rowsum(ifelse(ok, x, 0), cell, reorder = TRUE)
    n <- rowsum(as.numeric(ok), cell, reorder = TRUE)
    out <- rep(NA_real_, nd * nm)
    out[as.integer(rownames(s))] <- ifelse(n[, 1] > 0, s[, 1] / n[, 1], NA_real_)
    matrix(out, nd, nm)
  }
  values <- list()
  for (f in c("valence", "energy", "danceability", "acousticness", "speechiness", "tempo")) values[[f]] <- agg(mk[[f]])
  values$explicit <- agg(as.numeric(mk$is_explicit))
  # a song's first day on a country's chart is a "new entry"; the first `warmup` days of each country
  # cannot tell new songs from old ones, so they are left out
  o <- order(di)
  first_seen <- logical(length(di))
  first_seen[o] <- !duplicated((mi[o] - 1) * 1e6 + tid[o])
  deb <- agg(as.numeric(first_seen))
  for (m in seq_len(nm)) {
    have <- which(!is.na(deb[, m]))
    if (length(have)) deb[seq_len(min(nd, have[1] + warmup - 1L)), m] <- NA_real_
  }
  values$debuts <- deb
  top1 <- matrix(NA_integer_, nd, nm)
  one <- mk$daily_rank == 1L
  top1[cell[one]] <- tid[one]
  list(
    panel = list(dates = dates, codes = codes, values = values, top1 = top1),
    chart_days = data.frame(d = di, m = mi, id = tid, r = as.integer(mk$daily_rank))[o, ]
  )
}

# 16-bit quantisation for the front end (and back, so the tests can feed R the browser's numbers).
ww_panel_encode <- function(panel) {
  enc <- function(x, scale) {
    q <- round(pmin(pmax(x / scale, 0), 1) * 65534)
    q[is.na(q)] <- 65535
    jsonlite::base64_enc(writeBin(as.integer(q), raw(), size = 2, endian = "little"))
  }
  top <- panel$top1
  top[is.na(top)] <- 0L
  list(
    start = format(panel$dates[1]), days = length(panel$dates), codes = panel$codes,
    metrics = WW_EVENT_METRICS[, c("key", "label", "up", "down", "scale", "unit")],
    values = lapply(stats::setNames(WW_EVENT_METRICS$key, WW_EVENT_METRICS$key),
                    function(k) enc(panel$values[[k]], WW_EVENT_METRICS$scale[WW_EVENT_METRICS$key == k])),
    top1 = jsonlite::base64_enc(writeBin(as.integer(pmin(top, 65535L)), raw(), size = 2, endian = "little"))
  )
}

ww_panel_decode <- function(enc) {
  nd <- enc$days; nm <- length(enc$codes)
  dec16 <- function(b64) readBin(jsonlite::base64_dec(b64), "integer", n = nd * nm, size = 2, signed = FALSE, endian = "little")
  metrics <- if (is.data.frame(enc$metrics)) enc$metrics else WW_EVENT_METRICS
  values <- lapply(stats::setNames(metrics$key, metrics$key), function(k) {
    q <- dec16(enc$values[[k]])
    v <- ifelse(q == 65535L, NA_real_, q / 65534 * metrics$scale[metrics$key == k])
    matrix(v, nd, nm)
  })
  top <- matrix(dec16(enc$top1), nd, nm)
  top[top == 0L] <- NA_integer_
  list(dates = seq(as.Date(enc$start), by = "day", length.out = nd), codes = enc$codes, values = values, top1 = top)
}

# ---- the experiment ----------------------------------------------------------------------------------

# Places: "ALL", country codes, or region tokens ("region:Europe"), separated by spaces or commas.
ww_event_markets <- function(places, codes) {
  tok <- unlist(strsplit(toupper(trimws(paste(places, collapse = " "))), "[ ,;]+"))
  tok <- tok[nzchar(tok)]
  if (!length(tok) || "ALL" %in% tok) return(codes)
  regions <- sub("^REGION:", "", tok[startsWith(tok, "REGION:")])
  by_region <- codes[toupper(market_info(codes)$region) %in% gsub("_", " ", regions)]
  intersect(codes, unique(c(tok, by_region)))
}

ww_event_effect <- function(panel, start, end, places = "ALL", baseline = 28L, metrics = WW_EVENT_METRICS$key,
                            step = 7L, margin = 14L) {
  dates <- panel$dates; nd <- length(dates); codes <- panel$codes
  s <- as.integer(as.Date(start) - dates[1]) + 1L
  e <- as.integer(as.Date(end) - dates[1]) + 1L
  if (is.na(s) || is.na(e) || e < s) stop("the event needs a start date on or before its end date")
  if (s - baseline < 1L || e > nd) stop(sprintf("the event must fall between %s and %s (to leave %d days of baseline)",
                                                 format(dates[1] + baseline), format(dates[nd]), baseline))
  treated <- ww_event_markets(places, codes)
  if (!length(treated)) stop("no country matches the places of this event")
  control <- setdiff(codes, treated)
  ti <- match(treated, codes); ci <- match(control, codes)
  len <- e - s + 1L
  wmean <- function(g, a, b) { v <- g[a:b]; v <- v[!is.na(v)]; if (length(v)) sum(v) / length(v) else NA_real_ }
  gmean <- function(X, idx) {
    if (!length(idx)) return(rep(NA_real_, nrow(X)))
    sub <- X[, idx, drop = FALSE]
    n <- rowSums(!is.na(sub)); s <- rowSums(sub, na.rm = TRUE)
    ifelse(n > 0, s / n, NA_real_)
  }
  # placebo windows: same weekday, same length, not overlapping the event or its baseline
  starts <- seq(s %% step, nd, by = step)
  starts <- starts[starts - baseline >= 1L & starts + len - 1L <= nd & abs(starts - s) >= len + baseline]

  one <- function(key) {
    X <- panel$values[[key]]
    gT <- gmean(X, ti); gC <- gmean(X, ci)
    eff <- function(a) {
      b <- a + len - 1L
      ct <- wmean(gT, a, b) - wmean(gT, a - baseline, a - 1L)
      if (!length(ci)) return(ct)
      ct - (wmean(gC, a, b) - wmean(gC, a - baseline, a - 1L))
    }
    obs <- eff(s)
    pl_all <- vapply(starts, eff, 0)
    pl <- pl_all[!is.na(pl_all)]
    sdp <- if (length(pl) > 2) stats::sd(pl) else NA_real_
    per_market <- vapply(seq_along(codes), function(m) wmean(X[, m], s, e) - wmean(X[, m], s - baseline, s - 1L), 0)
    list(
      metric = key,
      treated_before = wmean(gT, s - baseline, s - 1L), treated_during = wmean(gT, s, e),
      control_before = if (length(ci)) wmean(gC, s - baseline, s - 1L) else NA_real_,
      control_during = if (length(ci)) wmean(gC, s, e) else NA_real_,
      effect = obs, placebo_sd = sdp, z = if (is.na(sdp) || sdp == 0) NA_real_ else obs / sdp,
      p = if (is.na(obs) || !length(pl)) NA_real_ else (1 + sum(abs(pl) >= abs(obs))) / (1 + length(pl)),
      n_placebo = length(pl), placebo = pl_all, per_market = per_market,
      series_treated = gT, series_control = gC
    )
  }
  res <- lapply(stats::setNames(metrics, metrics), one)
  # Family-wise test across the measures (max-statistic permutation): in every placebo window, the
  # largest |z| of any measure; the event's largest |z| is compared with that distribution. This is
  # what the verdict uses, so testing eight measures does not multiply the false alarms.
  zobs <- vapply(res, function(m) if (is.na(m$z)) NA_real_ else abs(m$z), 0)
  zpl <- vapply(res, function(m) if (is.na(m$placebo_sd) || m$placebo_sd == 0) rep(NA_real_, length(starts)) else abs(m$placebo / m$placebo_sd),
                numeric(length(starts)))
  zpl <- matrix(zpl, nrow = length(starts))
  maxpl <- apply(zpl, 1, function(r) if (all(is.na(r))) NA_real_ else max(r, na.rm = TRUE))
  maxpl <- maxpl[!is.na(maxpl)]
  mz <- if (all(is.na(zobs))) NA_real_ else max(zobs, na.rm = TRUE)
  family <- list(max_z = mz, n = length(maxpl),
                 p = if (is.na(mz) || !length(maxpl)) NA_real_ else (1 + sum(maxpl >= mz)) / (1 + length(maxpl)))
  list(start = as.Date(start), end = as.Date(end), baseline = baseline, treated = treated, control = control,
       metrics = res, family = family, from = max(1L, s - baseline - 7L), to = min(nd, e + margin))
}

# clear: the strongest change beats 95% of ordinary windows (after accounting for the eight measures);
# weak: 90%; none: otherwise.
ww_verdict <- function(p_family) {
  if (is.na(p_family)) "none" else if (p_family <= 0.05) "clear" else if (p_family <= 0.10) "weak" else "none"
}

# The headline of a result: the measure with the strongest placebo-tested change.
ww_event_headline <- function(res) {
  ef <- res$metrics
  z <- vapply(ef, function(m) if (is.na(m$z)) 0 else abs(m$z), 0)
  k <- names(which.max(z))
  m <- ef[[k]]
  fp <- res$family$p
  list(metric = k, effect = m$effect, z = m$z, p = m$p, p_family = fp, before = m$treated_before,
       during = m$treated_during, n_placebo = res$family$n, worldwide = !length(res$control),
       verdict = ww_verdict(fp))
}

# ---- songs that rose during an event -------------------------------------------------------------------

# chart_days: data.frame(d = day index, m = country index, id = track id, r = rank) (ww_build_panel()).
# Songs whose chart points per country-day grew most from the baseline to the event window, in the
# affected countries.
ww_event_songs <- function(chart_days, panel, start, end, places = "ALL", baseline = 28L, n = 6L, chart_size = 50L) {
  s <- as.integer(as.Date(start) - panel$dates[1]) + 1L
  e <- as.integer(as.Date(end) - panel$dates[1]) + 1L
  mi <- match(ww_event_markets(places, panel$codes), panel$codes)
  # chart_days is sorted by day (ww_build_panel()), so the window is one contiguous block
  lo <- findInterval(s - baseline - 0.5, chart_days$d) + 1L
  hi <- findInterval(e + 0.5, chart_days$d)
  cd <- chart_days[seq.int(lo, length.out = max(0L, hi - lo + 1L)), ]
  cd <- cd[cd$m %in% mi, ]
  during <- cd$d >= s
  pts <- chart_size + 1L - cd$r
  n_dur <- length(unique(cd$d[during])) * length(mi); n_bef <- length(unique(cd$d[!during])) * length(mi)
  if (!n_dur || !n_bef) return(data.frame(id = integer(), during = numeric(), before = numeric(), gain = numeric()))
  a <- tapply(pts[during], cd$id[during], sum) / n_dur
  b <- tapply(pts[!during], cd$id[!during], sum) / n_bef
  ids <- union(names(a), names(b))
  out <- data.frame(id = as.integer(ids), during = as.numeric(a[ids]), before = as.numeric(b[ids]))
  out[is.na(out)] <- 0
  out$gain <- out$during - out$before
  out <- out[order(-out$gain), ]
  utils::head(out[out$gain > 0, ], n)
}

# ---- the catalogue ---------------------------------------------------------------------------------------

# Curated events (data/events/*.csv: id, name, start, end, category, places, description, reference).
ww_read_events <- function(dirs = ww_event_dirs()) {
  files <- unlist(lapply(dirs, list.files, pattern = "\\.csv$", full.names = TRUE))
  if (!length(files)) return(data.frame())
  ev <- do.call(rbind, lapply(files, function(f) {
    d <- utils::read.csv(f, stringsAsFactors = FALSE, colClasses = "character", encoding = "UTF-8", strip.white = TRUE)
    d[, c("id", "name", "start", "end", "category", "places", "description", "reference")]
  }))
  ev$start <- as.Date(ev$start); ev$end <- as.Date(ifelse(nzchar(ev$end), ev$end, as.character(ev$start)))
  ev$source <- "Curated"
  ev[!is.na(ev$start), ]
}

# Everything the Events lab needs: the panel, the catalogue (curated + news spikes), and for each
# catalogue event its headline result and the songs that rose.
ww_build_events <- function(df, track_id, chart_size = 50L, articles = ww_news_load(), events_dirs = ww_event_dirs(),
                            baseline = 28L, progress = FALSE) {
  built <- ww_build_panel(df, track_id)
  panel <- built$panel; chart_days <- built$chart_days
  first_ok <- panel$dates[1] + baseline; last_ok <- panel$dates[length(panel$dates)]
  cur <- ww_read_events(events_dirs)
  news <- if (nrow(articles)) ww_news_events(ww_news_by_topic(articles), first_ok, last_ok) else list()
  news_df <- if (length(news)) data.frame(
    id = vapply(news, `[[`, "", "id"), name = vapply(news, `[[`, "", "name"),
    start = as.Date(vapply(news, function(e) format(e$start), "")), end = as.Date(vapply(news, function(e) format(e$end), "")),
    category = vapply(news, `[[`, "", "category"), places = vapply(news, `[[`, "", "places"),
    description = vapply(news, `[[`, "", "description"), reference = "", source = vapply(news, `[[`, "", "source"),
    stringsAsFactors = FALSE) else NULL
  cat <- rbind(cur, news_df)
  cat <- cat[cat$start >= first_ok & cat$end <= last_ok, ]
  cat <- cat[order(cat$start), ]
  if (progress) message("WorldWrapped: testing ", nrow(cat), " events ...")
  heads <- lapply(seq_len(nrow(cat)), function(i) {
    r <- tryCatch(ww_event_effect(panel, cat$start[i], cat$end[i], cat$places[i], baseline), error = function(e) NULL)
    if (is.null(r)) return(NULL)
    h <- ww_event_headline(r)
    h$songs <- ww_event_songs(chart_days, panel, cat$start[i], cat$end[i], cat$places[i], baseline, chart_size = chart_size)
    h
  })
  keep <- !vapply(heads, is.null, TRUE)
  cat <- cat[keep, ]; heads <- heads[keep]
  names(heads) <- cat$id
  headlines <- lapply(news, function(e) { h <- e$headlines; h$date <- format(h$date); h })
  names(headlines) <- vapply(news, `[[`, "", "id")
  list(panel = panel, chart_days = chart_days, catalogue = cat, results = heads,
       headlines = headlines[intersect(names(headlines), cat$id)], baseline = baseline,
       news_counts = ww_eda_news_counts(panel, articles))   # for the Explore chapter's example
}
