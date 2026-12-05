# Analysis layer: everything the front end shows is computed here, once per period, from the
# prepared chart rows (ww_prepare()). Function definitions only (safe for Shiny's R/ auto-loading).
#
# Measures (explained in the UI next to every number, LUM-P-02):
# - entry:        one song on one country's chart on one day.
# - chart points: a song earns 50 points a day at #1, down to 1 point at #50, in every chart it is on.
#                 Summed over the period, points rank songs by how high *and* how long they charted.
# - reach:        the number of countries whose chart a song appeared on at least once.
# - world:        the 72 country charts together (Spotify's Global Top 50 is kept apart, so songs are
#                 not counted twice).

WW_BUNDLE_VERSION <- 10L
WW_KEYS <- c("C", "C\u266f", "D", "E\u266d", "E", "F", "F\u266f", "G", "A\u266d", "A", "B\u266d", "B")

ww_track_key <- function(name, artists) paste(name, artists, sep = "\u001f")

# Split collaborations ("A, B") into artists, keeping names that contain a comma intact.
split_artists <- function(x) {
  for (i in seq_along(WW_COMMA_ARTISTS)) x <- gsub(WW_COMMA_ARTISTS[i], paste0("\u0001", i, "\u0001"), x, fixed = TRUE)
  parts <- strsplit(x, ",\\s*")
  lapply(parts, function(p) {
    for (i in seq_along(WW_COMMA_ARTISTS)) p <- gsub(paste0("\u0001", i, "\u0001"), WW_COMMA_ARTISTS[i], p, fixed = TRUE)
    p[nzchar(p)]
  })
}

# Periods: the whole range plus every calendar year with at least four weeks of charts.
ww_periods <- function(df) {
  dates <- sort(unique(df$date))
  yrs <- table(format(dates, "%Y"))
  years <- names(yrs)[yrs >= 28]
  fmt <- function(d) format(d, "%b %Y")
  all <- data.frame(id = "all", label = "All time", from = min(dates), to = max(dates), days = length(dates))
  per_year <- lapply(years, function(y) {
    d <- dates[format(dates, "%Y") == y]
    data.frame(id = y, label = y, from = min(d), to = max(d), days = length(d))
  })
  out <- do.call(rbind, c(list(all), per_year))
  out$range <- paste(fmt(out$from), "\u2013", fmt(out$to))
  out$partial <- out$id != "all" & out$days < 300
  out
}

# ---- one period -------------------------------------------------------------------------------

ww_build_period <- function(df, period) {
  chart_size <- max(df$daily_rank, na.rm = TRUE)
  df$tkey <- ww_track_key(df$name, df$artists)
  df$pts <- chart_size + 1L - df$daily_rank
  mk <- df[df$country != WW_GLOBAL, ]

  # Track x chart (every country, plus the Global Top 50)
  tc <- df |>
    dplyr::group_by(country, tkey) |>
    dplyr::summarise(
      entries = dplyr::n(), points = sum(pts), best_rank = min(daily_rank),
      rank_sum = sum(daily_rank), days_at_1 = sum(daily_rank == 1L), .groups = "drop"
    )
  tc_m <- tc[tc$country != WW_GLOBAL, ]

  # Track attributes (first appearance; audio features are per recording)
  first <- df[!duplicated(df$tkey), c("tkey", "name", "artists", "album_name", "album_cover_url", "release_year",
                                      "is_explicit", "duration_ms", "key", "mode", WW_FEATURES, "tempo")]
  # A song re-released on a later album keeps its original year
  yr <- df[!is.na(df$release_year), c("tkey", "release_year")]
  yr <- yr[order(yr$release_year), ]
  yr <- yr[!duplicated(yr$tkey), ]
  first$release_year <- yr$release_year[match(first$tkey, yr$tkey)]
  reach <- tc_m |>
    dplyr::group_by(tkey) |>
    dplyr::summarise(
      markets = dplyr::n(), number_one_markets = sum(days_at_1 > 0), entries = sum(entries),
      points = sum(points), best_rank = min(best_rank), avg_rank = sum(rank_sum) / sum(entries),
      days_at_1 = sum(days_at_1), .groups = "drop"
    )
  glob <- tc[tc$country == WW_GLOBAL, c("tkey", "best_rank", "entries")]
  names(glob) <- c("tkey", "global_best", "global_days")
  tracks <- first |>
    dplyr::inner_join(reach, by = "tkey") |>
    dplyr::left_join(glob, by = "tkey") |>
    dplyr::arrange(dplyr::desc(points), dplyr::desc(markets))
  tracks$id <- seq_len(nrow(tracks))
  track_id <- stats::setNames(tracks$id, tracks$tkey)
  # the song's main Spotify id (a song can have several recordings; the one that charted most)
  sids <- df[!is.na(df$spotify_id) & nzchar(df$spotify_id), c("tkey", "spotify_id")]
  tracks$sid <- NA_character_
  if (nrow(sids)) {
    cnt <- dplyr::count(sids, tkey, spotify_id)
    cnt <- cnt[order(cnt$tkey, -cnt$n), ]
    cnt <- cnt[!duplicated(cnt$tkey), ]
    tracks$sid <- cnt$spotify_id[match(tracks$tkey, cnt$tkey)]
  }

  # Artists (collaborations split; an artist gets the full credit of every song they are on)
  art_parts <- split_artists(tracks$artists)
  art <- data.frame(
    artist = unlist(art_parts),
    idx = rep(seq_len(nrow(tracks)), lengths(art_parts)),
    stringsAsFactors = FALSE
  )
  art <- cbind(art, tracks[art$idx, c("entries", "points", "days_at_1")])
  art_markets <- tc_m |>
    dplyr::mutate(idx = unname(track_id[tkey])) |>
    dplyr::select(country, idx)
  art_markets <- merge(art_markets, art[, c("artist", "idx")], by = "idx")
  artists <- art |>
    dplyr::group_by(artist) |>
    dplyr::summarise(entries = sum(entries), points = sum(points), tracks = dplyr::n(),
                     number_ones = sum(days_at_1 > 0), .groups = "drop") |>
    dplyr::left_join(
      art_markets |> dplyr::group_by(artist) |> dplyr::summarise(markets = dplyr::n_distinct(country), .groups = "drop"),
      by = "artist"
    ) |>
    dplyr::arrange(dplyr::desc(points))

  # Countries: audio profile, habits and how local their charts are
  local_tracks <- reach$tkey[reach$markets == 1]
  profiles <- df |>
    dplyr::group_by(country) |>
    dplyr::summarise(
      dplyr::across(dplyr::all_of(WW_FEATURES), ~ mean(.x, na.rm = TRUE)),
      tempo = mean(tempo, na.rm = TRUE),
      explicit = mean(is_explicit, na.rm = TRUE),
      duration_s = mean(duration_ms, na.rm = TRUE) / 1000,
      major = mean(mode == 1, na.rm = TRUE),
      entries = dplyr::n(),
      days = dplyr::n_distinct(date),
      tracks = dplyr::n_distinct(tkey),
      number_ones = dplyr::n_distinct(tkey[daily_rank == 1L]),
      local_share = mean(tkey %in% local_tracks),  # share of chart entries by songs charting only here
      .groups = "drop"
    )
  lt <- tc_m |>
    dplyr::group_by(country) |>
    dplyr::summarise(local_tracks = mean(tkey %in% local_tracks), .groups = "drop")
  profiles <- dplyr::left_join(profiles, lt, by = "country")
  profiles$local_tracks[profiles$country == WW_GLOBAL] <- NA_real_
  profiles$local_share[profiles$country == WW_GLOBAL] <- NA_real_
  profiles <- cbind(market_info(profiles$country)[, c("name", "region", "flag")], profiles)
  profiles <- profiles[, c("country", "name", "region", "flag", setdiff(names(profiles), c("country", "name", "region", "flag")))]

  # The world = the country charts together
  dna <- as.list(vapply(c(WW_FEATURES, "tempo"), function(f) mean(mk[[f]], na.rm = TRUE), numeric(1)))
  key_tab <- table(factor(mk$key, 0:11), factor(mk$mode, 0:1))
  top_key <- which(key_tab == max(key_tab), arr.ind = TRUE)[1, ]
  overview <- list(
    n_markets = length(unique(mk$country)),
    n_tracks = length(unique(df$tkey)),
    n_artists = nrow(artists),
    n_days = length(unique(df$date)),
    n_entries = nrow(mk),
    has_global = any(df$country == WW_GLOBAL),
    chart_size = chart_size,
    explicit = mean(mk$is_explicit, na.rm = TRUE),
    duration_s = mean(mk$duration_ms, na.rm = TRUE) / 1000,
    major = mean(mk$mode == 1, na.rm = TRUE),
    top_key = paste(WW_KEYS[top_key[[1]]], c("minor", "major")[top_key[[2]]]),
    top_key_share = max(key_tab) / sum(key_tab),
    local_tracks = mean(reach$markets == 1),
    reach = list(one = mean(reach$markets == 1), few = mean(reach$markets >= 2 & reach$markets <= 9),
                 many = mean(reach$markets >= 10 & reach$markets <= 49), most = mean(reach$markets >= 50)),
    throwback = mean(as.integer(format(mk$date, "%Y")) - mk$release_year >= 5, na.rm = TRUE)
  )

  # Daily mood of the world
  mood <- mk |>
    dplyr::group_by(date) |>
    dplyr::summarise(dplyr::across(c(danceability, energy, valence), ~ mean(.x, na.rm = TRUE)), .groups = "drop") |>
    dplyr::arrange(date)

  # Momentum: average rank in the first half of the period vs the second half
  mid <- min(df$date) + as.numeric(diff(range(df$date))) / 2
  momentum <- mk |>
    dplyr::group_by(tkey) |>
    dplyr::summarise(
      n_early = sum(date <= mid), n_late = sum(date > mid),
      rank_early = mean(daily_rank[date <= mid]), rank_late = mean(daily_rank[date > mid]), .groups = "drop"
    ) |>
    dplyr::filter(n_early >= 5, n_late >= 5) |>
    dplyr::mutate(improvement = rank_early - rank_late) |>
    dplyr::arrange(dplyr::desc(improvement)) |>
    utils::head(15) |>
    dplyr::left_join(tracks[, c("tkey", "id", "name", "artists", "markets")], by = "tkey")

  # How far the #1 anthem spread: countries charting it, day by day
  anthem <- tracks$tkey[1]
  spread <- mk[mk$tkey == anthem, ] |>
    dplyr::count(date, name = "markets") |>
    tidyr::complete(date = sort(unique(df$date)), fill = list(markets = 0L)) |>
    dplyr::arrange(date)

  # Facts for the story cards
  facts <- list()
  reign <- tc_m[which.max(tc_m$days_at_1), ]
  if (nrow(reign) && reign$days_at_1 > 0) {
    facts$reign <- list(id = track_id[[reign$tkey]], country = reign$country, days = reign$days_at_1)
  }
  n1 <- tracks[which.max(tracks$number_one_markets), ]
  if (nrow(n1) && n1$number_one_markets > 0) facts$number_ones <- list(id = n1$id, markets = n1$number_one_markets)
  old <- tracks[!is.na(tracks$release_year) & tracks$entries >= 20, ]
  if (nrow(old)) {
    old <- old[order(old$release_year, -old$points), ][1, ]
    facts$oldest <- list(id = old$id, year = old$release_year)
  }
  gl <- tc[tc$country == WW_GLOBAL & tc$days_at_1 > 0 & tc$tkey %in% names(track_id), ]
  if (nrow(gl)) {
    gl <- gl[order(-gl$days_at_1, gl$best_rank), ]
    top <- utils::head(gl, 5)
    facts$global_no1 <- list(id = I(unname(track_id[top$tkey])), days = I(top$days_at_1), n_songs = nrow(gl))
  }
  if (nrow(mood) >= 14) {
    peak <- mood[which.max(mood$valence), ]
    day_top <- mk[mk$date == peak$date, ] |> dplyr::count(tkey, sort = TRUE)
    facts$peak_happy <- list(date = peak$date, valence = peak$valence,
                             id = track_id[[day_top$tkey[1]]], markets = day_top$n[1])
    low <- mood[which.min(mood$valence), ]
    facts$low_happy <- list(date = low$date, valence = low$valence)
  }

  keep_tracks <- c("id", "tkey", "name", "artists", "album_name", "album_cover_url", "release_year", "is_explicit",
                   "duration_ms", "markets", "entries", "points", "best_rank", "avg_rank", "days_at_1",
                   "number_one_markets", "global_best", "global_days", WW_FEATURES, "tempo", "key", "mode", "sid")
  list(
    period = period,
    overview = overview,
    dna = dna,
    tracks = tracks[, keep_tracks],
    artists = as.data.frame(artists),
    profiles = as.data.frame(profiles),
    mood = as.data.frame(mood),
    momentum = as.data.frame(momentum),
    spread = as.data.frame(spread),
    facts = facts,
    track_charts = tc |> dplyr::mutate(id = unname(track_id[tkey])) |>
      dplyr::select(id, country, entries, points, best_rank, rank_sum, days_at_1) |> as.data.frame()
  )
}

# ---- the bundle -------------------------------------------------------------------------------

ww_build_bundle <- function(df, source = NA_character_, sample = FALSE, progress = interactive(), with_events = TRUE,
                            events_dirs = ww_event_dirs(), articles = ww_news_load(), sources = ww_news_sources()) {
  periods <- ww_periods(df)
  built <- lapply(seq_len(nrow(periods)), function(i) {
    p <- periods[i, ]
    if (isTRUE(progress)) message("WorldWrapped: building period ", p$label, " ...")
    sub <- if (p$id == "all") df else df[df$date >= p$from & df$date <= p$to, ]
    ww_build_period(sub, as.list(p))
  })
  names(built) <- periods$id
  codes <- sort(unique(df$country[df$country != WW_GLOBAL]))

  # Events lab: the country-day panel, the event catalogue and each event's tested result
  events <- NULL
  if (isTRUE(with_events)) {
    tr <- built[["all"]]$tracks
    events <- ww_build_events(df, stats::setNames(tr$id, tr$tkey), chart_size = built[["all"]]$overview$chart_size,
                              articles = articles, events_dirs = events_dirs, progress = progress)
    # the strongest clear result of each period, for the story card
    for (pid in names(built)) {
      pr <- built[[pid]]$period
      cat <- events$catalogue
      ok <- cat$start >= pr$from & cat$end <= pr$to
      res <- events$results[cat$id[ok]]
      res <- res[vapply(res, function(r) identical(r$verdict, "clear"), TRUE)]
      if (length(res)) {
        local <- !vapply(res, `[[`, TRUE, "worldwide")
        pick <- if (any(local)) res[local] else res
        best <- names(pick)[which.max(vapply(pick, function(r) abs(r$z), 0))]
        row <- cat[cat$id == best, ]
        riser <- events$results[[best]]$songs$id[1]
        riser <- if (length(riser) && !is.na(riser)) tr[tr$id == riser, c("name", "artists")] else NULL
        built[[pid]]$facts$news_effect <- c(list(event_id = best, name = row$name, places = row$places, start = row$start,
                                                 end = row$end, source = row$source,
                                                 riser = if (!is.null(riser) && nrow(riser)) as.list(riser)), events$results[[best]][
                                                   c("metric", "effect", "z", "p_family", "before", "during", "n_placebo", "worldwide")])
      }
    }
  }
  # the news desk: stories across outlets, with what the charts did meanwhile
  if (isTRUE(progress)) message("WorldWrapped: building the news desk ...")
  news <- ww_build_news(articles, sources, events)
  # the catalogue the "You" chapter matches your own listening against
  codes_panel <- if (!is.null(events)) events$panel$codes else codes
  start_panel <- if (!is.null(events)) events$panel$dates[1] else min(df$date)
  catalogue <- ww_build_catalogue(df, built[["all"]]$tracks, codes_panel, start_panel)
  # stock indexes, when they have been fetched (ww_indexes_fetch()): their experiments
  stocks <- if (!is.null(events)) ww_build_stocks(ww_indexes_load(), events$panel) else NULL
  list(
    version = WW_BUNDLE_VERSION,
    built_at = format(Sys.time(), "%Y-%m-%d %H:%M:%S %Z"),
    source = source,
    sample = sample,
    periods = periods,
    default_period = if ("all" %in% periods$id) "all" else periods$id[1],
    markets = market_info(c(codes, if (any(df$country == WW_GLOBAL)) WW_GLOBAL)),
    data = built,
    events = events,
    news = news,
    catalogue = catalogue,
    stocks = stocks
  )
}

# ---- payloads served to the front end ----------------------------------------------------------

# Everything one country shows in the Countries chapter.
ww_market_payload <- function(bundle, period, code, top_n = 20) {
  p <- bundle$data[[period]]
  if (is.null(p)) stop("unknown period: ", period, call. = FALSE)
  prof <- p$profiles[p$profiles$country == code, ]
  if (!nrow(prof)) return(list(code = code, period = period, empty = TRUE))
  tc <- p$track_charts[p$track_charts$country == code, ]
  tc <- tc[order(-tc$points, tc$best_rank), ]
  info <- p$tracks[match(tc$id, p$tracks$id), c("name", "artists", "album_name", "album_cover_url", "release_year", "markets", "sid")]
  top <- cbind(tc[seq_len(min(top_n, nrow(tc))), c("id", "entries", "points", "best_rank", "days_at_1")],
               info[seq_len(min(top_n, nrow(tc))), ])
  top$avg_rank <- round(tc$rank_sum[seq_len(nrow(top))] / tc$entries[seq_len(nrow(top))], 1)
  only_here <- cbind(tc[, c("id", "entries", "points", "best_rank")], info)
  only_here <- utils::head(only_here[only_here$markets == 1, ], 5)

  # Top artist of the country by chart points
  parts <- split_artists(info$artists)
  art <- data.frame(artist = unlist(parts), points = rep(tc$points, lengths(parts)), stringsAsFactors = FALSE)
  top_artist <- if (nrow(art)) {
    a <- stats::aggregate(points ~ artist, art, sum)
    a <- a[order(-a$points), ][1, ]
    list(artist = a$artist, points = a$points, tracks = sum(vapply(parts, function(x) a$artist %in% x, logical(1))))
  }
  list(
    code = code, period = period, empty = FALSE,
    profile = as.list(prof),
    top = top,
    only_here = only_here,
    top_artist = top_artist
  )
}

# Track search (Shiny searches every song; the HTML file searches the songs it embeds).
ww_track_search <- function(bundle, period, query, limit = 12) {
  tr <- bundle$data[[period]]$tracks
  q <- trimws(tolower(query))
  if (!nzchar(q)) return(tr[0, c("id", "name", "artists", "markets", "points")])
  hit <- grepl(q, tolower(tr$name), fixed = TRUE) | grepl(q, tolower(tr$artists), fixed = TRUE)
  utils::head(tr[hit, c("id", "name", "artists", "markets", "points")], limit)
}

# One song's journey: where it charted, how high, for how long.
ww_track_record <- function(bundle, period, id) {
  p <- bundle$data[[period]]
  tr <- p$tracks[p$tracks$id == id, ]
  if (!nrow(tr)) return(NULL)
  ch <- p$track_charts[p$track_charts$id == id, c("country", "entries", "best_rank", "days_at_1", "points")]
  ch <- ch[order(ch$best_rank, -ch$entries), ]
  list(track = as.list(tr[, setdiff(names(tr), "tkey")]), charts = ch)
}
