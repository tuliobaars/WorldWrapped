# You: your own Spotify listening against the world's charts.
#
# Your files (the account-data export, StreamingHistory_music_*.json, or the extended streaming history,
# Streaming_History_Audio_*.json, or the zip Spotify sends) are read in the browser
# (inst/app/www/js/you-engine.js) and never leave it, in the HTML file and in the Shiny app alike.
# What the browser needs from the charts is a compact catalogue of every charted song (ww_build_catalogue()):
# its sound, where and when it charted, and hashes of its Spotify ids and of its title and artist, to
# recognise your plays. R users can read their files with ww_you_read() and summarise them with
# ww_you_summary(), which follow the same rules as the browser (the tests check they agree).
# Function definitions only.

# ---- recognising songs: a normalised title and artist, hashed ---------------------------------------

WW_YOU_FOLD_FROM <- paste0("\u00e0\u00e1\u00e2\u00e3\u00e4\u00e5\u0101\u0103\u0105\u00e7\u0107\u0109\u010b\u010d",
                           "\u00e8\u00e9\u00ea\u00eb\u0113\u0115\u0117\u0119\u011b\u00ec\u00ed\u00ee\u00ef\u0129\u012b\u012d\u012f\u0131",
                           "\u00f1\u0144\u0146\u0148\u00f2\u00f3\u00f4\u00f5\u00f6\u00f8\u014d\u014f\u0151",
                           "\u00f9\u00fa\u00fb\u00fc\u0169\u016b\u016d\u016f\u0171\u0173\u00fd\u00ff\u0177",
                           "\u015b\u015d\u015f\u0161\u017a\u017c\u017e\u011f\u011d\u0121\u0123\u0142\u0111")
WW_YOU_FOLD_TO <- paste0("aaaaaaaaaccccc", "eeeeeeeeeiiiiiiiii", "nnnnooooooooo", "uuuuuuuuuuyyy", "sssszzzggggld")

# The same steps run in the browser (youKey() in you-engine.js): lower case, Latin accents folded,
# "(feat. ...)" and "(with ...)" dropped, punctuation, symbols and spaces removed.
ww_you_norm <- function(x) {
  x <- tolower(enc2utf8(as.character(x)))
  x[is.na(x)] <- ""
  x <- chartr(WW_YOU_FOLD_FROM, WW_YOU_FOLD_TO, x)
  x <- gsub("\\s*[(\\[](?:feat\\.?|ft\\.?|with)\\s[^)\\]]*[)\\]]", "", x, perl = TRUE)
  gsub("[\\p{P}\\p{S}\\s]+", "", x, perl = TRUE)
}

ww_you_key <- function(title, artist) paste0(ww_you_norm(title), "|", ww_you_norm(artist))

# Two polynomial hashes over the string's code points (exact in doubles, identical in JavaScript).
ww_you_hash <- function(x) {
  cps <- lapply(enc2utf8(as.character(x)), utf8ToInt)
  n <- length(cps); len <- lengths(cps)
  h1 <- rep(7, n); h2 <- rep(11, n)
  for (i in seq_len(max(c(0L, len)))) {
    on <- len >= i
    cp <- vapply(cps[on], `[`, 0L, i)
    h1[on] <- (h1[on] * 131 + cp) %% 2147483647
    h2[on] <- (h2[on] * 137 + cp) %% 2147483629
  }
  cbind(h1, h2)
}

ww_b64 <- function(raw) gsub("[\r\n]", "", jsonlite::base64_enc(raw))
ww_pack <- function(x, size) writeBin(as.integer(x), raw(), size = size, endian = "little")
ww_pack_u32 <- function(x) {                       # unsigned 32-bit, from doubles below 2^32
  x <- as.numeric(x)
  lo <- x %% 65536; hi <- (x - lo) / 65536
  as.raw(rbind(lo %% 256, lo %/% 256, hi %% 256, hi %/% 256))
}

# The catalogue the browser matches your plays against: one entry per charted song (the "all" period).
# df: the prepared chart rows; tracks: the all-time tracks (ww_build_period()); codes, start: the panel's
# countries and first day.
ww_build_catalogue <- function(df, tracks, codes, start) {
  n <- nrow(tracks)
  q8 <- function(v) { v <- round(pmin(pmax(v, 0), 1) * 254); v[is.na(v)] <- 255; v }
  feat <- rbind(q8(tracks$valence), q8(tracks$energy), q8(tracks$danceability), q8(tracks$acousticness),
                q8(tracks$speechiness), { t <- round(pmin(pmax(tracks$tempo - 40, 0), 254)); t[is.na(t)] <- 255; t })
  tkey <- ww_track_key(df$name, df$artists)
  mk <- df$country != WW_GLOBAL
  idx <- match(tkey, tracks$tkey)
  first <- tapply(as.numeric(df$date[mk]), idx[mk], min)
  first_day <- rep(65535, n)
  first_day[as.integer(names(first))] <- pmin(first - as.numeric(start), 65534)
  ci <- match(df$country, codes)
  pairs <- unique(data.frame(i = idx[mk], c = ci[mk]))
  pairs <- pairs[!is.na(pairs$i) & !is.na(pairs$c), ]
  nb <- ceiling(length(codes) / 8)
  bits <- matrix(0L, nb, n)
  for (k in seq_len(nrow(pairs))) {
    b <- (pairs$c[k] - 1L) %/% 8L + 1L
    bits[b, pairs$i[k]] <- bitwOr(bits[b, pairs$i[k]], bitwShiftL(1L, (pairs$c[k] - 1L) %% 8L))
  }
  first_artist <- vapply(split_artists(tracks$artists), function(a) if (length(a)) a[1] else "", "")
  kh <- ww_you_hash(ww_you_key(tracks$name, first_artist))
  ids <- unique(data.frame(sid = df$spotify_id, i = idx, stringsAsFactors = FALSE))
  ids <- ids[!is.na(ids$sid) & nzchar(ids$sid) & !is.na(ids$i), ]
  ids <- ids[!duplicated(ids$sid), ]
  sh <- if (nrow(ids)) ww_you_hash(ids$sid) else matrix(numeric(), 0, 2)
  list(
    n = n, start = format(start), codes = codes, version = 1L,
    feat = ww_b64(as.raw(as.vector(feat))),                 # 6 bytes per song: valence, energy, dance, acoustic, speech, tempo-40
    first = ww_b64(ww_pack(first_day, 2)),                  # first day on any country's chart (days after start)
    best = ww_b64(as.raw(pmin(tracks$best_rank, 255))),
    reach = ww_b64(as.raw(pmin(tracks$markets, 255))),
    year = ww_b64(as.raw({ y <- (tracks$release_year %||% rep(NA_real_, n)) - 1900; y[is.na(y) | y < 0 | y > 254] <- 255; y })),   # release year - 1900
    bits = ww_b64(as.raw(as.vector(bits))),                 # where it charted: one bit per country
    key1 = ww_b64(ww_pack_u32(kh[, 1])), key2 = ww_b64(ww_pack_u32(kh[, 2])),
    sid1 = ww_b64(ww_pack_u32(sh[, 1])), sid2 = ww_b64(ww_pack_u32(sh[, 2])),
    sidx = ww_b64(ww_pack(ids$i - 1L, 4)),
    features = c("valence", "energy", "danceability", "acousticness", "speechiness", "tempo")
  )
}

# ---- reading your files in R ------------------------------------------------------------------------

# The fields of one stream, whatever the file: the extended history (ts, ms_played, conn_country...), the
# account data (endTime, msPlayed, artistName, trackName) or its podcast file (podcastName, episodeName).
ww_you_fields <- function(d) {
  g <- function(...) {
    for (k in c(...)) if (!is.null(d[[k]])) return(d[[k]])
    rep(NA, NROW(d))
  }
  chr <- function(v) { v <- as.character(v); v[is.na(v)] <- ""; v }
  flag <- function(v) if (is.logical(v)) v else as.logical(v)
  out <- data.frame(
    ts = chr(g("ts", "endTime")), ms = as.numeric(g("ms_played", "msPlayed")),
    track = chr(g("master_metadata_track_name", "trackName")),
    artist = chr(g("master_metadata_album_artist_name", "artistName")),
    album = chr(g("master_metadata_album_album_name")), uri = chr(g("spotify_track_uri")),
    episode = chr(g("episode_name", "episodeName")), show = chr(g("episode_show_name", "podcastName")),
    country = toupper(chr(g("conn_country"))), platform = chr(g("platform")),
    reason_start = chr(g("reason_start")), reason_end = chr(g("reason_end")),
    shuffle = flag(g("shuffle")), skipped = flag(g("skipped")), offline = flag(g("offline")),
    incognito = flag(g("incognito_mode")), stringsAsFactors = FALSE
  )
  out
}

#' Read your Spotify streaming history
#'
#' Reads the files Spotify sends when you ask for your data: the extended streaming history
#' (`Streaming_History_Audio_*.json`, one record per stream with `ts`, `ms_played`, `conn_country`,
#' `spotify_track_uri`, `reason_start`, `reason_end`, `shuffle`, `skipped`, `offline`,
#' `incognito_mode`...) or the account data (`StreamingHistory_music_*.json` and
#' `StreamingHistory_podcast_*.json`: `endTime`, `msPlayed`, `artistName`, `trackName`). Give the zip
#' file, a folder, or the JSON files. Personal fields (IP address, user name, user agent) are not read.
#' The browser reads the same files with the same rules in the app's "You" chapter.
#'
#' @param path A zip file, a folder, or one or more JSON files.
#' @return A data frame, one row per stream: `ts` (UTC, POSIXct), `day` (Date), `ms`, `track`,
#'   `artist`, `album`, `uri`, `episode`, `show`, `kind` ("music", "podcast" or "other"), `country`,
#'   `platform`, `reason_start`, `reason_end`, `shuffle`, `skipped`, `offline`, `incognito`. Repeated
#'   streams (the same end time, song and duration, in two files) are kept once.
#' @examples
#' f <- system.file("extdata", "examples", "spotify_extended_history.json", package = "WorldWrapped")
#' s <- ww_you_read(f)
#' head(s[, c("ts", "ms", "track", "artist", "country")])
#' @export
ww_you_read <- function(path) {
  files <- character()
  for (p in path) {
    if (dir.exists(p)) {
      files <- c(files, list.files(p, pattern = "\\.json$", recursive = TRUE, full.names = TRUE, ignore.case = TRUE))
    } else if (grepl("\\.zip$", p, ignore.case = TRUE)) {
      ex <- tempfile("ww-you-")
      inside <- utils::unzip(p, list = TRUE)$Name
      want <- inside[grepl(WW_YOU_FILES, basename(inside), ignore.case = TRUE, perl = TRUE)]
      utils::unzip(p, files = want, exdir = ex)
      files <- c(files, file.path(ex, want))
    } else files <- c(files, p)
  }
  files <- files[grepl(WW_YOU_FILES, basename(files), ignore.case = TRUE, perl = TRUE) | length(path) == length(files)]
  rows <- lapply(files, function(f) {
    d <- jsonlite::fromJSON(f, simplifyVector = TRUE)
    if (!is.data.frame(d) || !nrow(d)) return(NULL)
    ww_you_fields(d)
  })
  s <- do.call(rbind, rows)
  if (is.null(s) || !nrow(s)) stop("WorldWrapped: no streams found in ", paste(basename(path), collapse = ", "), call. = FALSE)
  s <- s[!is.na(s$ms), ]
  s$ts <- ww_you_time(s$ts)
  s <- s[!is.na(s$ts), ]
  s <- s[!duplicated(paste(format(s$ts, "%Y-%m-%d %H:%M:%S"), ifelse(nzchar(s$uri), s$uri, paste(s$track, s$artist)), s$ms)), ]
  s$day <- as.Date(s$ts, tz = "UTC")
  s$kind <- ifelse(nzchar(s$episode) | (nzchar(s$show) & !nzchar(s$track)), "podcast",
                   ifelse(nzchar(s$track) | nzchar(s$uri), "music", "other"))
  s <- s[order(s$ts), ]
  rownames(s) <- NULL
  s[, c("ts", "day", "ms", "track", "artist", "album", "uri", "episode", "show", "kind", "country", "platform",
        "reason_start", "reason_end", "shuffle", "skipped", "offline", "incognito")]
}

# "2024-09-01T09:41:28Z", "2024-09-01 09:41:28" (the documentation's form) or "2024-09-01 09:41"
# (account data), all UTC.
ww_you_time <- function(x) {
  x <- sub("(\\.[0-9]+)?Z$", "", sub("T", " ", as.character(x)))
  out <- rep(NA_real_, length(x))
  long <- grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}$", x)
  short <- grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}$", x)
  out[long] <- as.numeric(as.POSIXct(x[long], tz = "UTC", format = "%Y-%m-%d %H:%M:%S"))
  out[short] <- as.numeric(as.POSIXct(x[short], tz = "UTC", format = "%Y-%m-%d %H:%M"))
  as.POSIXct(out, origin = "1970-01-01", tz = "UTC")
}

# The file names Spotify uses for listening histories.
WW_YOU_FILES <- "^(Streaming_?History|StreamingHistory)[^/]*\\.json$"

#' Summarise your Spotify listening
#'
#' The headline numbers of the "You" chapter, computed in R with the browser's rules: a play counts
#' from 30 seconds; a stream is skipped when Spotify says so, or (when it does not say) when it ended
#' with the forward button; songs are matched to the charts by their Spotify id, else by title and
#' artist.
#'
#' @param streams Your streams, from [ww_you_read()].
#' @param bundle Optional: the analysis bundle ([ww_load_bundle()]), to compare your listening with
#'   the charts.
#' @return A list: `totals`, `top_tracks`, `top_artists`, `habits`, `countries`, `streak`, and with a
#'   bundle, `charts` (the share of your music on charted songs, your sound against your country's and
#'   the world's charts).
#' @examples
#' f <- system.file("extdata", "examples", "spotify_extended_history.json", package = "WorldWrapped")
#' ww_you_summary(ww_you_read(f))$totals
#' @export
ww_you_summary <- function(streams, bundle = NULL) {
  s <- streams
  mus <- s[s$kind == "music", ]
  key <- ifelse(nzchar(mus$uri), mus$uri, paste(mus$track, mus$artist, sep = " \u2014 "))
  top <- function(k, label) {
    if (!nrow(mus)) return(data.frame())
    ms <- tapply(mus$ms, k, sum); pl <- tapply(mus$ms >= 30000, k, sum)
    o <- order(-ms, -pl, names(ms))
    ks <- names(ms)[o]
    out <- data.frame(key = ks, minutes = round(as.numeric(ms[o]) / 60000, 2), plays = as.integer(pl[o]), stringsAsFactors = FALSE)
    out$label <- label[match(ks, k)]
    utils::head(out, 10)
  }
  days <- sort(unique(s$day))
  streak <- if (length(days) > 1) {
    d <- as.numeric(days); br <- c(TRUE, diff(d) != 1)
    max(tabulate(cumsum(br)))
  } else length(days)
  skip <- ifelse(!is.na(mus$skipped), mus$skipped, ifelse(nzchar(mus$reason_end), mus$reason_end == "fwdbtn", NA))
  rate <- function(v) { v <- v[!is.na(v)]; if (length(v)) mean(v) else NA_real_ }
  cc <- s$country[nzchar(s$country)]
  out <- list(
    totals = list(streams = nrow(s), plays = sum(s$ms >= 30000), hours = sum(s$ms) / 3.6e6,
                  music_hours = sum(mus$ms) / 3.6e6, podcast_hours = sum(s$ms[s$kind == "podcast"]) / 3.6e6,
                  first = format(min(s$day)), last = format(max(s$day)), days = length(days),
                  tracks = length(unique(key)), artists = length(unique(mus$artist[nzchar(mus$artist)]))),
    top_tracks = top(key, paste(mus$track, mus$artist, sep = " \u2014 ")),
    top_artists = top(mus$artist, mus$artist),
    habits = list(skipped = rate(skip), shuffle = rate(mus$shuffle), offline = rate(mus$offline),
                  incognito = rate(mus$incognito)),
    countries = if (length(cc)) sort(table(cc), decreasing = TRUE) else integer(),
    streak = streak
  )
  if (!is.null(bundle) && nrow(mus)) out$charts <- ww_you_charts(mus, bundle)
  out
}

# The catalogue, decoded (R's twin of the browser's reader).
ww_catalogue_decode <- function(cat) {
  dec <- function(b) as.integer(jsonlite::base64_dec(b))
  u32 <- function(b) { m <- matrix(dec(b), nrow = 4); m[1, ] + 256 * m[2, ] + 65536 * m[3, ] + 16777216 * m[4, ] }
  feat <- matrix(dec(cat$feat), nrow = 6)
  deq <- function(v, tempo = FALSE) ifelse(v == 255L, NA_real_, if (tempo) v + 40 else v / 254)
  list(
    n = cat$n, codes = cat$codes,
    features = data.frame(valence = deq(feat[1, ]), energy = deq(feat[2, ]), danceability = deq(feat[3, ]),
                          acousticness = deq(feat[4, ]), speechiness = deq(feat[5, ]), tempo = deq(feat[6, ], TRUE)),
    key = paste(u32(cat$key1), u32(cat$key2)),
    sid = if (nzchar(cat$sid1)) paste(u32(cat$sid1), u32(cat$sid2)) else character(),
    sidx = if (nzchar(cat$sidx)) readBin(jsonlite::base64_dec(cat$sidx), "integer", n = 1e7, size = 4, endian = "little") + 1L else integer()
  )
}

# Which catalogue song each stream is (NA when it never charted): by Spotify id, else title and artist.
ww_you_match <- function(mus, cat) {
  h <- function(x) { m <- ww_you_hash(x); paste(m[, 1], m[, 2]) }
  sid <- sub("^spotify:track:", "", mus$uri)
  by_sid <- cat$sidx[match(ifelse(nzchar(sid), h(sid), ""), cat$sid)]
  by_key <- match(h(ww_you_key(mus$track, mus$artist)), cat$key)
  ifelse(!is.na(by_sid), by_sid, by_key)
}

# Your music against the charts (used by ww_you_summary(); the browser does the same from the catalogue).
ww_you_charts <- function(mus, bundle) {
  cat <- ww_catalogue_decode(bundle$catalogue)
  i <- ww_you_match(mus, cat)
  m <- !is.na(i)
  w <- mus$ms[m]
  prof <- vapply(names(cat$features), function(f) {
    v <- cat$features[[f]][i[m]]; ok <- !is.na(v)
    if (any(ok)) sum(v[ok] * w[ok]) / sum(w[ok]) else NA_real_
  }, 0)
  list(matched = sum(mus$ms[m]) / sum(mus$ms), matched_songs = length(unique(i[m])), profile = prof)
}

# Usual offset from UTC (hours, standard time, the largest city) of each country with a chart, to
# place your streams in your local day. Approximate: summer time and countries with several time zones
# are not modelled, and the app says so.
WW_YOU_OFFSETS <- c(
  AE = 4, AR = -3, AT = 1, AU = 10, BE = 1, BG = 2, BO = -4, BR = -3, BY = 3, CA = -5, CH = 1, CL = -4, CO = -5,
  CR = -6, CZ = 1, DE = 1, DK = 1, DO = -4, EC = -5, EE = 2, EG = 2, ES = 1, FI = 2, FR = 1, GB = 0, GR = 2,
  GT = -6, HK = 8, HN = -6, HU = 1, ID = 7, IE = 0, IL = 2, IN = 5.5, IS = 0, IT = 1, JP = 9, KR = 9, KZ = 5,
  LT = 2, LU = 1, LV = 2, MA = 1, MX = -6, MY = 8, NG = 1, NI = -6, NL = 1, NO = 1, NZ = 12, PA = -5, PE = -5,
  PH = 8, PK = 5, PL = 1, PT = 0, PY = -3, RO = 2, SA = 3, SE = 1, SG = 8, SK = 1, SV = -6, TH = 7, TR = 3,
  TW = 8, UA = 2, US = -5, UY = -3, VE = -4, VN = 7, ZA = 2
)

# What the browser needs to read your files the same way as R.
ww_you_rules <- function() {
  list(fold_from = WW_YOU_FOLD_FROM, fold_to = WW_YOU_FOLD_TO, offsets = as.list(WW_YOU_OFFSETS),
       files = WW_YOU_FILES, play_ms = 30000L)
}
