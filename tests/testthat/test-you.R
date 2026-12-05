# You: reading Spotify histories (extended and account data), the summary, recognising songs (normalised
# keys and hashes), the catalogue, and the agreement of R (R/you.R) with the browser (you-engine.js).

tpl <- function(f) ww_extdata("examples", f)

test_that("titles and artists are normalised and hashed the same way everywhere", {
  expect_equal(ww_you_key(c("luther (with sza)", "Caf\u00e9 del Mar [feat. X]", "APT.", "Hello - Remastered"),
                          c("Kendrick Lamar", "\u00c9nergie", "ROS\u00c9", "Adele")),
               c("luther|kendricklamar", "cafedelmar|energie", "apt|rose", "helloremastered|adele"))
  h <- ww_you_hash(c("abc", "", "\U0001F600x"))
  expect_equal(unname(h[, 1]), c(17414191, 7, 16955319))
  expect_equal(unname(h[, 2]), c(30119001, 11, 17812723))
  expect_equal(nchar(WW_YOU_FOLD_FROM), nchar(WW_YOU_FOLD_TO))
})

test_that("the extended history and the account data are read, without personal fields", {
  ext <- ww_you_read(tpl("spotify_extended_history.json"))
  expect_true(nrow(ext) > 1000)
  expect_false(any(c("ip_addr", "username", "user_agent", "ip_addr_decrypted") %in% names(ext)))
  expect_true(all(ext$kind == "music"))
  expect_setequal(unique(ext$country), c("BR", "PT"))
  expect_true(inherits(ext$ts, "POSIXct"))
  acc <- ww_you_read(tpl("spotify_streaming_history.json"))
  expect_true(all(acc$country == ""))
  expect_true(all(is.na(acc$skipped)))
  # the same file twice: every stream once
  expect_equal(nrow(ww_you_read(rep(tpl("spotify_extended_history.json"), 2))), nrow(ext))
  # a folder, and files that are not histories
  d <- tempfile("ww-you-"); dir.create(d)
  file.copy(tpl("spotify_extended_history.json"), file.path(d, "Streaming_History_Audio_2024_0.json"))
  writeLines("[]", file.path(d, "Userdata.json"))
  expect_equal(nrow(ww_you_read(d)), nrow(ext))
  expect_error(ww_you_read(tpl("spotify_recently_played.json")), "no streams")
  # a podcast file of the account data
  pod <- tempfile(fileext = ".json")
  writeLines('[{"endTime":"2024-10-01 08:15","podcastName":"A Show","episodeName":"Ep 1","msPlayed":1200000},
               {"endTime":"2024-10-02 08:15","podcastName":"A Show","episodeName":"Ep 2","msPlayed":900000}]', pod)
  pd <- ww_you_read(pod)
  expect_equal(pd$kind, c("podcast", "podcast"))
  expect_equal(pd$show, c("A Show", "A Show"))
})

test_that("the documentation's timestamp forms are read", {
  t <- ww_you_time(c("2024-09-01T09:41:28Z", "2024-09-01 13:30:30", "2024-09-01 21:04", "2024-09-01T09:41:28.123Z", "yesterday"))
  expect_equal(format(t[1:4], "%Y-%m-%d %H:%M:%S", tz = "UTC"),
               c("2024-09-01 09:41:28", "2024-09-01 13:30:30", "2024-09-01 21:04:00", "2024-09-01 09:41:28"))
  expect_true(is.na(t[5]))
})

test_that("the summary counts plays, skips, habits and streaks with the stated rules", {
  s <- ww_you_read(tpl("spotify_extended_history.json"))
  x <- ww_you_summary(s)
  expect_equal(x$totals$plays, sum(s$ms >= 30000))
  expect_equal(x$totals$hours, sum(s$ms) / 3.6e6)
  expect_equal(x$habits$skipped, mean(s$skipped))
  expect_equal(sum(x$countries), nrow(s))
  expect_equal(x$top_tracks$minutes[1], round(max(tapply(s$ms, s$uri, sum)) / 60000, 2))
  # the account data has no skip flag and no reason: skips are unknown, not zero
  a <- ww_you_summary(ww_you_read(tpl("spotify_streaming_history.json")))
  expect_true(is.na(a$habits$skipped))
})

test_that("your songs are matched to the charts by id, else by title and artist", {
  b <- sample_bundle()
  expect_false(is.null(b$catalogue))
  cat <- ww_catalogue_decode(b$catalogue)
  expect_equal(cat$n, nrow(b$data$all$tracks))
  mus <- data.frame(uri = c("spotify:track:2plbrEY59IikOBgBGLjaoe", "", "spotify:track:xxxxxxxxxxxxxxxxxxxxxx", ""),
                    track = c("x", "APT.", "Espresso", "Nobody Knows"), artist = c("y", "ROSE", "Sabrina Carpenter", "Nobody"),
                    stringsAsFactors = FALSE)
  i <- ww_you_match(mus, cat)
  tr <- b$data$all$tracks
  expect_equal(tr$name[i[1:3]], c("Die With A Smile", "APT.", "Espresso"))
  expect_true(is.na(i[4]))
  s <- ww_you_read(tpl("spotify_extended_history.json"))
  ch <- ww_you_summary(s, b)$charts
  expect_equal(ch$matched_songs, 7)                                      # seven of the template's eight songs are in the sample's charts
  expect_true(ch$matched > 0.8 && ch$matched < 1)
  expect_true(all(abs(ch$profile[1:5] - 0.5) < 0.5))
})

test_that("the browser reads, summarises and matches like R (DLV-31)", {
  node <- Sys.which("node")
  skip_if(!nzchar(node), "Node.js is not installed")
  b <- sample_bundle()
  files <- c(tpl("spotify_extended_history.json"), tpl("spotify_streaming_history.json"))
  tmp <- tempfile(fileext = ".json")
  strs <- c("luther (with sza)", "Caf\u00e9 del Mar [feat. X]", "\u00c5ngstr\u00f6m \u2014 \u201cquoted\u201d!", "\uc548\ub155 (with \uce5c\uad6c)",
            "\u00fe\u00f8\u00e7 \u0142\u00f3d\u017a", "Beyonc\u00e9", "  spaced   out  ", "\U0001F600 emoji")
  writeLines(ww_to_json(list(rules = ww_eda_rules(), you = ww_you_rules(), catalogue = b$catalogue, strs = strs,
                             files = lapply(files, function(f) paste(readLines(f, warn = FALSE, encoding = "UTF-8"), collapse = "\n")))), tmp, useBytes = TRUE)
  js <- sprintf(paste0(
    "const E = require(%s); const Y = require(%s); const fs = require('fs'); const d = JSON.parse(fs.readFileSync(%s, 'utf8'));",
    "const fold = Y.makeFold(d.you.fold_from, d.you.fold_to); const L = d.rules.limits, J = d.rules.json;",
    "const keys = d.strs.map(s => Y.norm(s, fold)); const hashes = d.strs.map(s => Y.hash(s));",
    "const out = {keys, hashes, files: []}; const cat = Y.decodeCatalogue(d.catalogue);",
    "for (const txt of d.files) { const t = E.jsonTable(txt, 'json', L, J); const r = Y.fromTable(t); const rows = Y.combine([r.rows]);",
    "  const s = Y.summary(rows, d.you.offsets); const idx = Y.match(rows, cat, fold); const ch = Y.charts(rows, idx, cat, 'BR');",
    "  out.files.push({kind: r.kind, n: rows.length, totals: s.totals, top: s.top_tracks.slice(0, 5).map(x => [x.key, x.ms, x.plays]),",
    "    artists: s.top_artists.slice(0, 5).map(x => [x.key, x.ms]), habits: s.habits, streak: s.streak,",
    "    countries: s.countries.map(c => [c.code, c.streams]), matched: ch.matched, songs: ch.matched_songs, profile: ch.profile}); }",
    "process.stdout.write(JSON.stringify(out));"),
    shQuote(normalizePath(file.path(ww_asset_dir(), "js", "eda-engine.js"))), shQuote(normalizePath(file.path(ww_asset_dir(), "js", "you-engine.js"))), shQuote(tmp))
  j <- jsonlite::fromJSON(paste(system2(node, c("-e", shQuote(js)), stdout = TRUE), collapse = ""), simplifyVector = FALSE)
  expect_equal(unlist(j$keys), ww_you_norm(strs))
  h <- ww_you_hash(strs)
  expect_equal(unlist(j$hashes), paste(h[, 1], h[, 2], sep = ":"))
  for (k in seq_along(files)) {
    s <- ww_you_read(files[k]); x <- ww_you_summary(s, b); f <- j$files[[k]]
    expect_equal(f$n, nrow(s), label = basename(files[k]))
    expect_equal(f$totals$plays, x$totals$plays)
    expect_equal(f$totals$hours, x$totals$hours, tolerance = 1e-12)
    expect_equal(f$totals$days, x$totals$days)
    expect_equal(f$totals$tracks, x$totals$tracks)
    expect_equal(f$totals$artists, x$totals$artists)
    expect_equal(f$totals$first, x$totals$first)
    expect_equal(f$streak, x$streak)
    expect_equal(vapply(f$top, `[[`, "", 1), utils::head(x$top_tracks$key, 5))
    expect_equal(vapply(f$top, function(t) t[[2]] / 60000, 0), utils::head(x$top_tracks$minutes, 5), tolerance = 0.01)
    expect_equal(vapply(f$artists, `[[`, "", 1), utils::head(x$top_artists$key, 5))
    sk <- f$habits$skipped
    if (is.na(x$habits$skipped)) expect_null(sk) else expect_equal(sk, x$habits$skipped, tolerance = 1e-12)
    if (length(x$countries)) expect_equal(vapply(f$countries, `[[`, "", 1), names(x$countries))
    expect_equal(f$matched, x$charts$matched, tolerance = 1e-12)
    expect_equal(f$songs, x$charts$matched_songs)
    expect_equal(unname(unlist(f$profile)[1:6]), unname(x$charts$profile), tolerance = 1e-9)
  }
})

test_that("a window of your days is tested against your own ordinary weeks", {
  node <- Sys.which("node")
  skip_if(!nzchar(node), "Node.js is not installed")
  js <- sprintf(paste0(
    "const Y = require(%s); let seed = 3; const rnd = () => (seed = (seed * 1103515245 + 12345) %% 2147483648) / 2147483648;",
    "const noise = Array.from({length: 400}, () => 60 + 20 * (rnd() - 0.5)); const bump = noise.slice(); for (let i = 200; i < 207; i++) bump[i] += 60;",
    "const a = Y.windowTest(bump, 0, 200, 206), c = Y.windowTest(noise, 0, 10, 16);",
    "let hits = 0, n = 0; for (let s = 40; s < 390; s++) { const r = Y.windowTest(noise, 0, s, s + 6); if (r) { n++; if (r.p <= 0.05) hits++; } }",
    "process.stdout.write(JSON.stringify({p: a.p, effect: a.effect, none: c, rate: hits / n}));"), shQuote(normalizePath(file.path(ww_asset_dir(), "js", "you-engine.js"))))
  j <- jsonlite::fromJSON(paste(system2(node, c("-e", shQuote(js)), stdout = TRUE), collapse = ""), simplifyVector = FALSE)
  expect_lt(j$p, 0.05)                                                     # a planted week of extra listening is found
  expect_gt(j$effect, 40)
  expect_null(j$none)                                                      # no baseline before day 10: no test
  expect_lt(j$rate, 0.12)                                                  # on noise, about one window in twenty
})

test_that("the page has the You chapter, the catalogue and the handlers", {
  b <- sample_bundle()
  html <- as.character(ww_page(b, "html"))
  expect_match(html, 'id="you"', fixed = TRUE)
  expect_match(html, 'data-section="you"', fixed = TRUE)
  expect_match(html, "never uploaded", fixed = TRUE)
  js <- page_json(html)
  expect_equal(js$you$catalogue, "embedded")
  expect_equal(js$you$fold_from, WW_YOU_FOLD_FROM)
  expect_true(all(c("you-engine.js", "you.js") %in% basename(ww_assets()$js)))
  f <- tempfile(fileext = ".html")
  ww_export_html(b, f)
  expect_match(paste(readLines(f, warn = FALSE), collapse = "\n"), 'id="ww-catalogue"', fixed = TRUE)
  h <- ww_handlers(b)
  cat <- ww_reply(h, list(id = "c", kind = "catalogue"))
  expect_true(cat$ok)
  expect_true(jsonlite::validate(ww_reply_json(cat)))
  bad <- ww_reply(h, list(id = "n", kind = "news-interval", from = "2024-05-01", to = "2024-01-01"))
  expect_false(bad$ok)
  expect_match(bad$error, "start and an end")
  old <- ww_reply(h, list(id = "n", kind = "news-interval", from = "1990-01-01", to = "1991-01-01"))
  expect_match(old$error, "between 2000 and today")
})

test_that("chart songs carry their Spotify id, and the cards get preview buttons", {
  b <- sample_bundle()
  expect_true(all(grepl("^[0-9A-Za-z]{22}$", b$data$all$tracks$sid)))
  js <- page_json(as.character(ww_page(b, "html")))
  expect_true(all(grepl("^[0-9A-Za-z]{22}$", unlist(js$periods$all$tracks$sid))))
  deck <- as.character(ww_page(b, "html"))
  expect_match(deck, 'class="ww-play is-lg st-vinyl-play"', fixed = TRUE)
  expect_match(deck, 'data-action="preview"', fixed = TRUE)
  expect_match(deck, 'data-player=""', fixed = TRUE)
  expect_null(ww_play_btn(list(sid = "not-an-id", name = "x", artists = "y")))
})

test_that("the catalogue says where and when each song charted", {
  df <- data.frame(
    date = as.Date(c("2024-01-01", "2024-01-01", "2024-01-01", "2024-01-02", "2024-01-02", "2024-01-03", "2024-01-03")),
    country = c("GLOBAL", "BR", "JP", "BR", "GLOBAL", "US", "JP"),
    name = c("A", "A", "B", "A", "C", "C", "C"), artists = c("x", "x", "y", "x", "z", "z", "z"),
    spotify_id = c("aaaaaaaaaaaaaaaaaaaaaa", "aaaaaaaaaaaaaaaaaaaaaa", "bbbbbbbbbbbbbbbbbbbbbb", "AAAAAAAAAAAAAAAAAAAAAA",
                   "cccccccccccccccccccccc", "cccccccccccccccccccccc", "cccccccccccccccccccccc"),
    stringsAsFactors = FALSE)
  tracks <- data.frame(tkey = ww_track_key(c("A", "B", "C"), c("x", "y", "z")), name = c("A", "B", "C"), artists = c("x", "y", "z"),
                       markets = c(1L, 1L, 2L), best_rank = 1L, valence = c(0.5, 0.25, 1), energy = 0.5, danceability = 0.5,
                       acousticness = 0.5, speechiness = 0.5, tempo = c(120, 80, NA), stringsAsFactors = FALSE)
  codes <- c("BR", "JP", "US")
  cat <- ww_build_catalogue(df, tracks, codes, as.Date("2024-01-01"))
  bits <- matrix(as.integer(jsonlite::base64_dec(cat$bits)), nrow = 1)
  where <- lapply(1:3, function(i) codes[bitwAnd(bitwShiftR(bits[1, i], 0:2), 1L) == 1L])
  expect_equal(where, list("BR", "JP", c("JP", "US")))                    # the Global Top 50 is not a country
  first <- readBin(jsonlite::base64_dec(cat$first), "integer", n = 3, size = 2, signed = FALSE, endian = "little")
  expect_equal(first, c(0L, 0L, 2L))                                       # C first charted in a country on day 2
  d <- ww_catalogue_decode(cat)
  expect_equal(d$features$valence, c(127, 64, 254) / 254)
  expect_equal(d$features$tempo, c(120, 80, NA))
  expect_equal(length(d$sid), 4)                                           # every recording of every song
  expect_equal(sort(d$sidx), c(1L, 1L, 2L, 3L))
})
