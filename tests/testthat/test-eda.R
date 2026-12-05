# Explore: the upload checks (security, format, consistency), the parsing, the analyses, and the
# agreement of R (R/eda.R) and the browser (www/js/eda-engine.js).

ids_of <- function(r, level) vapply(Filter(function(c) c$level == level, r$checks), `[[`, "", "id")

test_that("every file in the corpus is accepted or refused as it should be", {
  cs <- eda_corpus()
  for (nm in names(cs)) {
    r <- eda_validate_case(cs[[nm]])
    expect_identical(r$ok, cs[[nm]][[3]], label = nm)
    if (!cs[[nm]][[3]]) {
      expect_equal(ids_of(r, "fail")[1], cs[[nm]][[4]], label = nm)
      expect_null(r$data, label = nm)                                     # a refused file yields no data
    } else {
      expect_true(length(r$data$day) > 0, label = nm)
    }
  }
})

test_that("security checks run first, and a security failure stops everything", {
  for (nm in c("exe", "script", "formula_dde", "r_system", "payload")) {
    r <- eda_validate_case(eda_corpus()[[nm]])
    groups <- vapply(r$checks, `[[`, "", "group")
    expect_true(all(groups == "security"), label = nm)                    # nothing was parsed as data
    expect_equal(r$checks[[length(r$checks)]]$level, "fail", label = nm)
  }
})

test_that("each kind of executable content is refused", {
  cs <- eda_corpus()
  refused <- vapply(Filter(function(c) !c[[3]], cs), function(c) c[[4]], "")
  expect_true(all(c("file-type", "signature", "binary", "encoding", "markup", "code", "formula", "payload", "size") %in% refused))
  # programs and archives by their first bytes, whatever the file is called
  for (sig in WW_EDA_SIGNATURES$hex) {
    raw <- c(as.raw(strtoi(substring(sig, seq(1, nchar(sig), 2), seq(2, nchar(sig), 2)), 16L)), charToRaw("date,v\n2024-01-01,1\n"))
    expect_equal(ids_of(ww_eda_validate(raw, "innocent.csv"), "fail"), "signature", label = sig)
  }
  # only the text and JSON extensions
  for (ext in c("exe", "js", "html", "svg", "R", "py", "sh", "bat", "xlsx", "xlsm", "php", "csv.exe", "json.exe", "xml")) {
    expect_equal(ids_of(ww_eda_validate("date,v\n2024-01-01,1\n2024-01-02,2\n", paste0("f.", ext)), "fail"), "file-type", label = ext)
  }
})

test_that("the validator never evaluates what it reads", {
  marker <- tempfile("ww-pwned-")
  evil <- sprintf("date,v\n2024-01-01,1\n2024-01-02,system('touch %s')\n", marker)
  r <- ww_eda_validate(evil, "evil.csv")
  expect_false(r$ok)
  expect_false(file.exists(marker))
  # and the code cannot: no eval, parse, source or system call in the validator and the parsers
  for (f in list(ww_eda_validate, ww_eda_split, ww_eda_parse_times, ww_eda_numbers, ww_eda_places)) {
    body <- paste(deparse(f), collapse = "\n")
    expect_false(grepl("\\b(eval|evalq|parse|source|system2?|shell)\\(", body, perl = TRUE))
  }
  js <- paste(readLines(file.path(ww_asset_dir(), "js", "eda-engine.js"), warn = FALSE), collapse = "\n")
  expect_false(grepl("\\beval\\(|new Function|innerHTML|setTimeout\\(['\"]", js, perl = TRUE))
})

test_that("numbers: negatives pass, formulas do not, missing values are recognised", {
  ok <- ww_eda_validate("date,v\n2024-01-01,-1.5\n2024-01-02,+3\n2024-01-03,-\n2024-01-04,NA\n2024-01-05,1e3\n", "n.csv")
  expect_true(ok$ok)
  expect_equal(ok$data$values$v, c(-1.5, 3, NA, NA, 1000))
  comma <- ww_eda_validate("date;v\n2024-01-01;1,5\n2024-01-02;-2,25\n", "c.csv")
  expect_equal(comma$data$values$v, c(1.5, -2.25))                        # decimal commas in semicolon files
  for (cell in c("=1+1", "@A1", "+A1", "-A1*2", "=HYPERLINK(1)")) {
    r <- ww_eda_validate(sprintf("date,v,n\n2024-01-01,1,%s\n2024-01-02,2,x\n", cell), "f.csv")
    expect_equal(ids_of(r, "fail"), "formula", label = cell)
  }
})

test_that("dates: formats, time zones, calendars and day or month first", {
  p <- ww_eda_parse_times(c("2024-05-17", "2024-02-29", "2023-02-29", "2024-13-01"))
  expect_equal(ww_iso_day(p$day[1:2]), c("2024-05-17", "2024-02-29"))
  expect_true(all(is.na(p$day[3:4])))                                     # no 29 February in 2023, no month 13
  tz <- ww_eda_parse_times(c("2024-05-17T23:30:00-02:00", "2024-05-17T01:00+02:00", "2024-05-17T12:00Z"))
  expect_equal(ww_iso_day(tz$day), c("2024-05-18", "2024-05-16", "2024-05-17"))
  expect_true(tz$sub_daily)
  ep <- ww_eda_parse_times(c("1715904000", "1715904000000"))
  expect_equal(ww_iso_day(ep$day), c("2024-05-17", "2024-05-17"))
  amb <- ww_eda_parse_times(c("03/04/2024", "05/06/2024"))
  expect_true(amb$ambiguous)
  expect_equal(ww_iso_day(amb$day), c("2024-04-03", "2024-06-05"))       # day first by default
  expect_equal(ww_iso_day(ww_eda_parse_times(c("03/04/2024", "05/06/2024"), dayfirst = FALSE)$day), c("2024-03-04", "2024-05-06"))
  expect_equal(ww_eda_parse_times(c("31/01/2024", "01/02/2024"))$order, "dmy")
  expect_equal(ww_eda_parse_times(c("01/31/2024", "02/01/2024"))$order, "mdy")
  expect_equal(ww_days_from_civil(c(1970, 2000, 1969), c(1, 3, 12), c(1, 1, 31)), c(0, 11017, -1))
})

test_that("consistency: warnings for repairable problems, failures for the rest", {
  v <- function(txt) ww_eda_validate(txt, "x.csv", today = as.Date("2025-11-15"))
  expect_true("duplicates" %in% ids_of(v("date,v\n2024-01-01,1\n2024-01-01,2\n2024-01-02,3\n"), "warn"))
  expect_true("future" %in% ids_of(v("date,v\n2025-06-01,1\n2099-01-02,2\n"), "warn"))
  expect_true("coverage" %in% ids_of(v("date,v\n2019-01-01,1\n2019-01-02,2\n2024-01-02,2\n"), "warn"))
  expect_equal(ids_of(v("date,v\n2019-01-01,1\n2019-01-02,2\n"), "fail"), "coverage")
  expect_true("missing" %in% ids_of(v("date,v,w\n2024-01-01,1,\n2024-01-02,2,\n2024-01-03,,1\n"), "warn"))
  expect_true("constant" %in% ids_of(v("date,v\n2024-01-01,1\n2024-01-02,1\n"), "warn"))
  pl <- v("date,country,v\n2024-01-01,BR,1\n2024-01-01,Japan,2\n2024-01-02,Atlantis,3\n2024-01-02,world,4\n")
  expect_true("places" %in% ids_of(pl, "warn"))
  expect_equal(pl$data$place, c("BR", "JP", "ALL"))                       # codes, names and worldwide rows
  expect_equal(ids_of(v("date,country,v\n2024-01-01,Mars,1\n2024-01-02,Venus,2\n2024-01-03,BR,3\n"), "fail"), "places")
  tc <- v("date,v,label\n2024-01-01,1,a\n2024-01-02,2,b\n")
  expect_equal(tc$columns$ignored, "label")
  sb <- eda_validate_case(eda_corpus()$some_bad)
  expect_true("values" %in% ids_of(sb, "warn"))                         # 1 of 20 cells is not a number
  expect_equal(sum(is.na(sb$data$values$v)), 1)
})

test_that("limits: size, rows, columns, line and cell length", {
  L <- WW_EDA_LIMITS
  big <- as.raw(rep(0x31, L$bytes + 1))
  expect_equal(ids_of(ww_eda_validate(big, "big.csv"), "fail"), "size")
  many <- paste0("date,v\n", strrep("2024-01-01,1\n", L$rows + 1))
  expect_equal(ids_of(ww_eda_validate(many, "rows.csv"), "fail"), "size")
  wide <- paste0("date,", paste0("c", 1:L$cols, collapse = ","), "\n2024-01-01,", paste(rep(1, L$cols), collapse = ","),
                 "\n2024-01-02,", paste(rep(2, L$cols), collapse = ","), "\n")
  expect_equal(ids_of(ww_eda_validate(wide, "wide.csv"), "fail"), "structure")
  long_line <- paste0("date,v,n\n2024-01-01,1,", paste(rep("word", 2600), collapse = " "), "\n2024-01-02,2,x\n")
  expect_equal(ids_of(ww_eda_validate(long_line, "line.csv"), "fail"), "size")
})

test_that("the browser validator agrees with R on every file (DLV-31)", {
  node <- Sys.which("node")
  skip_if(!nzchar(node), "Node.js is not installed")
  cs <- c(eda_corpus(), eda_json_templates())
  enc <- lapply(cs, function(c) {
    raw <- if (is.raw(c[[1]])) c[[1]] else charToRaw(enc2utf8(c[[1]]))
    list(b64 = jsonlite::base64_enc(raw), name = c[[2]])
  })
  tmp <- tempfile(fileext = ".json")
  writeLines(ww_to_json(list(rules = ww_eda_rules(), cases = enc, markets = WW_MARKETS)), tmp)
  js <- sprintf(paste0(
    "const E = require(%s); const fs = require('fs'); const d = JSON.parse(fs.readFileSync(%s));",
    "const markets = d.markets.code.map((c, i) => ({code: c, name: d.markets.name[i]})); const out = {};",
    "for (const [nm, c] of Object.entries(d.cases)) { const r = E.validate(new Uint8Array(Buffer.from(c.b64, 'base64')), c.name, d.rules,",
    "  {first: '2023-10-18', last: '2025-06-11', today: '2025-11-15', markets});",
    "  out[nm] = {ok: r.ok, checks: r.checks.map(x => [x.id, x.level, x.detail]), data: r.data ? {day: r.data.day, place: r.data.place,",
    "  values: Object.fromEntries(Object.entries(r.data.values).map(([k, v]) => [k, v.map(x => x === x ? x : null)]))} : null}; }",
    "process.stdout.write(JSON.stringify(out));"),
    shQuote(normalizePath(file.path(ww_asset_dir(), "js", "eda-engine.js"))), shQuote(tmp))
  j <- jsonlite::fromJSON(paste(system2(node, c("-e", shQuote(js)), stdout = TRUE), collapse = ""), simplifyVector = FALSE)
  for (nm in names(cs)) {
    r <- eda_validate_case(cs[[nm]])
    expect_identical(j[[nm]]$ok, r$ok, label = nm)
    expect_identical(vapply(j[[nm]]$checks, function(x) paste(x[[1]], x[[2]]), ""),
                     vapply(r$checks, function(x) paste(x$id, x$level), ""), label = nm)
    expect_identical(vapply(j[[nm]]$checks, function(x) x[[3]], ""), vapply(r$checks, `[[`, "", "detail"), label = paste(nm, "wording"))
    if (r$ok) {
      expect_identical(unlist(j[[nm]]$data$day), r$data$day, label = nm)
      expect_identical(unlist(j[[nm]]$data$place), r$data$place, label = nm)
      for (k in names(r$data$values)) {
        expect_equal(vapply(j[[nm]]$data$values[[k]], function(x) if (is.null(x)) NA_real_ else x, 0), r$data$values[[k]], label = paste(nm, k))
      }
    }
  }
})

# a small panel where market BR's energy follows a known daily series
eda_panel <- function() {
  set.seed(7)
  dates <- seq(as.Date("2024-01-01"), by = "day", length.out = 300)
  codes <- c("BR", "DE", "FR", "JP", "MX", "US")
  # autocorrelated but not periodic (shifting a periodic series by whole weeks would barely change it,
  # which makes the shift test conservative: see the method note in the app)
  signal <- as.numeric(stats::filter(stats::rnorm(300), 0.7, method = "recursive"))
  values <- lapply(stats::setNames(WW_EVENT_METRICS$key, WW_EVENT_METRICS$key), function(k) matrix(0.5 + stats::rnorm(300 * 6, 0, 0.02), 300, 6))
  values$energy[, 1] <- 0.5 + 0.05 * signal
  list(panel = list(dates = dates, codes = codes, values = values, top1 = matrix(1L, 300, 6)), signal = signal)
}
eda_data <- function(dates, x, place = "ALL") list(day = format(dates), place = rep(place, length(dates)), values = list(x = x))

test_that("daily series: one value per place and day, with the aggregation asked for", {
  ep <- eda_panel()
  d <- list(day = c("2024-01-01", "2024-01-01", "2024-01-02", "2023-01-01"), place = c("BR", "BR", "BR", "BR"),
            values = list(x = c(1, 3, 5, 9)))
  for (fn in c("mean", "sum", "max", "min", "count")) {
    s <- ww_eda_daily(d, "x", fn, ep$panel)$BR
    expect_equal(s[1:2], switch(fn, mean = c(2, 5), sum = c(4, 5), max = c(3, 5), min = c(1, 5), count = c(2, 1)), label = fn)
    expect_true(all(is.na(s[-(1:2)])))                                      # 2023 is outside the panel
  }
})

test_that("over time: a planted link is found at its lag, noise is not", {
  ep <- eda_panel(); p <- ep$panel
  led <- c(ep$signal[-(1:3)], rep(NA, 3))                                  # the charts follow 3 days later
  dl <- ww_eda_daily(eda_data(p$dates, led, "BR"), "x", "mean", p)
  pr <- ww_eda_pair(dl, p, "energy", "BR")
  expect_true(pr$matched)
  r <- ww_eda_lagcor(ww_eda_prep(pr$x, 1, 300), ww_eda_prep(pr$y, 1, 300), 1, 300, maxlag = 7)
  expect_equal(r$lag, 3)
  expect_gt(r$r_best, 0.9)
  expect_lt(r$p, 0.05)
})

test_that("over time: on unrelated data the test raises false alarms about 5% of the time", {
  # independent pairs of autocorrelated series; a simulation of 300 pairs gives 4.0-4.3% on day-to-day
  # changes (the default) and 5.7-7.3% on raw levels
  set.seed(11)
  ar <- function(phi) as.numeric(stats::filter(stats::rnorm(300), phi, method = "recursive"))
  pv <- replicate(100, ww_eda_lagcor(ww_eda_prep(ar(0.5), 1, 300, 0, "change"), ww_eda_prep(ar(0.7), 1, 300, 0, "change"),
                                     1, 300, maxlag = 7)$p)
  expect_lte(mean(pv <= 0.05), 0.10)
  expect_gte(mean(pv <= 0.05), 0.01)
  expect_gt(stats::median(pv), 0.3)                                      # p-values spread over [0, 1]
})

test_that("transforms: day-to-day changes, weekly pattern, smoothing", {
  s <- c(1, 3, 6, 10, 15, 21, 28, 36, 45, 55, 66, 78, 91, 105)
  expect_equal(ww_eda_prep(s, 1, 14, 0, "change")[2:4], c(2, 3, 4))
  expect_true(is.na(ww_eda_prep(s, 1, 14, 0, "change")[1]))
  wk <- rep(c(10, 0, 0, 0, 0, 0, 0), 2)
  expect_equal(ww_eda_prep(wk, 1, 14, 0, "weekly"), rep(0, 14))           # a pure weekly pattern vanishes
  expect_equal(ww_eda_prep(1:14, 1, 14, 7, "level")[7], 4)               # trailing 7-day mean
})

test_that("top days: a planted difference is found and named", {
  ep <- eda_panel(); p <- ep$panel
  dl <- ww_eda_daily(eda_data(p$dates, ep$signal, "BR"), "x", "mean", p)
  ys <- lapply(stats::setNames(WW_EVENT_METRICS$key, WW_EVENT_METRICS$key), function(k) ww_eda_pair(dl, p, k, "BR")$y)
  h <- ww_eda_highlow(ww_eda_pair(dl, p, "energy", "BR")$x, ys, 1, 300, 0.25)
  expect_equal(names(which.max(abs(h$z))), "energy")
  expect_gt(h$diff[["energy"]], 0)
  expect_lt(h$p_family, 0.05)
  expect_equal(h$high_days + h$other_days, 300)
})

test_that("across markets: one dot per market, with correct correlations", {
  ep <- eda_panel(); p <- ep$panel
  means <- colMeans(p$values$valence)
  d <- list(day = rep(format(p$dates), 6), place = rep(p$codes, each = 300),
            values = list(x = rep(10 * means, each = 300)))
  m <- ww_eda_markets(ww_eda_daily(d, "x", "mean", p), p, "valence", 1, 300, p$codes)
  expect_equal(m$n, 6)
  expect_equal(m$r, 1, tolerance = 1e-9)
  expect_equal(m$spearman, 1)
  expect_equal(m$r, stats::cor(m$points$x, m$points$y))
  expect_equal(m$p, stats::cor.test(m$points$x, m$points$y)$p.value, tolerance = 1e-9)
  expect_error(ww_eda_markets(ww_eda_daily(d, "x", "mean", p), p, "valence", 1, 300, p$codes[1:3]), "at least 5")
})

test_that("the browser analyses agree with R (DLV-31)", {
  node <- Sys.which("node")
  skip_if(!nzchar(node), "Node.js is not installed")
  ep <- eda_panel(); p <- ep$panel
  enc <- ww_panel_encode(p); dec <- ww_panel_decode(jsonlite::fromJSON(ww_to_json(enc)))
  d <- list(day = rep(format(p$dates), 6), place = rep(p$codes, each = 300),
            values = list(x = round(rep(ep$signal, 6) + rep(1:6, each = 300) + stats::rnorm(1800, 0, 0.1), 3)))
  dl <- ww_eda_daily(d, "x", "mean", dec)
  pr <- ww_eda_pair(dl, dec, "energy", c("BR", "MX", "US"))
  x <- ww_eda_prep(pr$x, 10, 290, 7, "change"); y <- ww_eda_prep(pr$y, 10, 290, 7, "change")
  lc <- ww_eda_lagcor(x, y, 10, 290, 7)
  ys <- lapply(stats::setNames(WW_EVENT_METRICS$key, WW_EVENT_METRICS$key), function(k) ww_eda_pair(dl, dec, k, c("BR", "MX", "US"))$y)
  hl <- ww_eda_highlow(ww_eda_prep(pr$x, 10, 290, 0, "level"), ys, 10, 290, 0.25)
  mk <- ww_eda_markets(dl, dec, "valence", 10, 290, dec$codes)
  tmp <- tempfile(fileext = ".json")
  writeLines(ww_to_json(list(panel = jsonlite::fromJSON(ww_to_json(enc)), data = d)), tmp)
  js <- sprintf(paste0(
    "const W = require(%s), E = require(%s), fs = require('fs'); const d = JSON.parse(fs.readFileSync(%s));",
    "const P = W.decodePanel(d.panel); const dl = E.daily(d.data, 'x', 'mean', P); const ms = ['BR', 'MX', 'US'];",
    "const pr = E.pair(dl, P, 'energy', ms); const x = E.prep(pr.x, 10, 290, 7, 'change'), y = E.prep(pr.y, 10, 290, 7, 'change');",
    "const lc = E.lagcor(x, y, 10, 290, 7); const ys = {}; P.metrics.forEach(m => { ys[m.key] = E.pair(dl, P, m.key, ms).y; });",
    "const hl = E.highlow(E.prep(pr.x, 10, 290, 0, 'level'), ys, 10, 290, 0.25); const mk = E.markets(dl, P, 'valence', 10, 290, P.codes);",
    "process.stdout.write(JSON.stringify({lc: {r: lc.r, lag: lc.lag, p: lc.p, rho: lc.spearman, slope: lc.slope},",
    " hl: {diff: hl.diff, z: hl.z, p: hl.p, pf: hl.p_family}, mk: {r: mk.r, p: mk.p, rho: mk.spearman, prho: mk.p_spearman, slope: mk.slope}}));"),
    shQuote(normalizePath(ww_assets()$js[1])), shQuote(normalizePath(file.path(ww_asset_dir(), "js", "eda-engine.js"))), shQuote(tmp))
  j <- jsonlite::fromJSON(paste(system2(node, c("-e", shQuote(js)), stdout = TRUE), collapse = ""))
  expect_equal(j$lc$r, lc$r, tolerance = 1e-9)
  expect_equal(c(j$lc$lag, j$lc$p), c(lc$lag, lc$p))
  expect_equal(c(j$lc$rho, j$lc$slope), c(lc$spearman, lc$slope), tolerance = 1e-9)
  expect_equal(unlist(j$hl$diff)[names(hl$diff)], hl$diff, tolerance = 1e-9)
  expect_equal(unlist(j$hl$z)[names(hl$z)], hl$z, tolerance = 1e-9)
  expect_equal(c(unlist(j$hl$p)[names(hl$p)], j$hl$pf), c(hl$p, hl$p_family))
  expect_equal(c(j$mk$r, j$mk$p, j$mk$rho, j$mk$prho, j$mk$slope), c(mk$r, mk$p, mk$spearman, mk$p_spearman, mk$slope), tolerance = 1e-8)
})

test_that("the examples pass the checks like any upload", {
  b <- sample_bundle()
  dates <- b$events$panel$dates
  day <- ww_eda_validate(ww_eda_daylight_csv(dates), "daylight.csv", first = dates[1], last = max(dates))
  expect_true(day$ok)
  expect_length(day$summary$markets, length(WW_LATITUDES))
  expect_true(all(names(WW_LATITUDES) %in% WW_MARKETS$code))
  expect_true(all(abs(WW_LATITUDES) < 70))
  expect_equal(ww_daylight(0, 80), 12.1, tolerance = 0.1)                 # the equator: about 12 hours
  expect_gt(ww_daylight(60, 172), ww_daylight(60, 355) + 10)             # Helsinki: long June days, short December ones
})

test_that("Shiny checks every upload again, and refuses what the browser would refuse", {
  b <- sample_bundle()
  h <- ww_handlers(b)
  b64 <- function(x) jsonlite::base64_enc(if (is.raw(x)) x else charToRaw(x))
  good <- ww_reply(h, list(id = "a", kind = "eda-validate", name = "ok.csv", b64 = b64("date,v\n2024-12-01,1\n2024-12-02,2\n")))
  expect_true(good$ok); expect_true(good$data$ok)
  exe <- ww_reply(h, list(id = "b", kind = "eda-validate", name = "ok.csv", b64 = b64(as.raw(c(0x4d, 0x5a, 1, 2)))))
  expect_false(exe$data$ok)
  expect_equal(exe$data$checks[[length(exe$data$checks)]]$id, "signature")
  big <- ww_reply(h, list(id = "c", kind = "eda-validate", name = "big.csv", b64 = strrep("A", 7e6)))   # 5.25 MB of CSV
  expect_true(big$ok)
  expect_false(big$data$ok)
  expect_equal(big$data$checks[[length(big$data$checks)]]$id, "size")
  huge <- ww_reply(h, list(id = "c", kind = "eda-validate", name = "big.json", b64 = strrep("A", 4.1e7)))
  expect_false(huge$ok)
  expect_match(huge$error, "larger than the limit")
  json <- ww_reply_json(good)                                                  # the reply serialises
  expect_true(jsonlite::validate(json))
})

test_that("Shiny takes large files in pieces, and only whole ones", {
  b <- sample_bundle()
  h <- ww_handlers(b)
  f <- file.path(ww_extdata("examples"), "spotify_streaming_history.json")
  b64 <- gsub("[\r\n]", "", jsonlite::base64_enc(readBin(f, "raw", file.size(f))))   # as the browser sends it: one line
  CH <- WW_EDA_CHUNK
  parts <- substring(b64, seq(1, nchar(b64), by = CH), pmin(nchar(b64), seq(CH, nchar(b64) + CH - 1, by = CH)))
  parts <- if (length(parts) == 1L) c(substr(b64, 1, 4000), substring(b64, 4001)) else parts   # at least two pieces
  id <- "abcdefgh12345678"
  for (i in rev(seq_along(parts))) {                                               # in any order
    r <- ww_reply(h, list(id = "x", kind = "eda-chunk", upload = id, i = i, n = length(parts), b64 = parts[[i]]))
    expect_true(r$ok)
  }
  v <- ww_reply(h, list(id = "y", kind = "eda-validate", name = basename(f), upload = id))
  expect_true(v$ok)
  expect_true(v$data$ok)
  expect_equal(v$data$summary$format, "Spotify streaming history (account data)")
  again <- ww_reply(h, list(id = "z", kind = "eda-validate", name = basename(f), upload = id))   # used once, then gone
  expect_false(again$ok)
  expect_match(again$error, "expired")
  ww_reply(h, list(id = "x", kind = "eda-chunk", upload = "partial12345", i = 1, n = 2, b64 = "QUJD"))
  inc <- ww_reply(h, list(id = "y", kind = "eda-validate", name = "x.json", upload = "partial12345"))
  expect_match(inc$error, "incomplete")
  for (bad in list(list(upload = "../etc", i = 1, n = 1, b64 = "QQ=="), list(upload = "abcdefgh12345678", i = 3, n = 2, b64 = "QQ=="),
                   list(upload = "abcdefgh12345678", i = 1, n = 1, b64 = "<script>"), list(upload = "abcdefgh12345678", i = 1, n = 1e6, b64 = "QQ=="))) {
    expect_false(ww_reply(h, c(list(id = "x", kind = "eda-chunk"), bad))$ok)
  }
})

test_that("the templates shipped in inst/extdata/examples pass the checks", {
  for (f in list.files(ww_extdata("examples"), pattern = "\\.csv$", full.names = TRUE)) {
    r <- ww_eda_validate(readBin(f, "raw", file.size(f)), basename(f), today = as.Date("2025-11-15"))
    expect_true(r$ok, label = basename(f))
    expect_length(ids_of(r, "fail"), 0)
  }
})


# ---- JSON ----------------------------------------------------------------------------------------------

test_that("JSON records are flattened into columns, in a fixed order", {
  cs <- eda_corpus()
  n <- eda_validate_case(cs$json_nested)
  expect_true(n$ok)
  expect_equal(n$columns$time, "day")
  expect_equal(n$columns$numeric, c("stats.plays", "stats.mins", "stats.extra.deep"))
  expect_equal(n$data$values$stats.plays, c(3, 5, NA))
  expect_match(n$checks[[which(vapply(n$checks, `[[`, "", "id") == "structure")]]$detail, "lists left out: tags")
  # integer-like keys first (as JavaScript orders them), then the others by first appearance
  ik <- ww_eda_json_table(cs$json_int_keys[[1]], "json")
  expect_equal(ik$header, c("2", "10", "b", "date", "1", "a"))
  # a repeated key keeps its first place and its last value
  dk <- eda_validate_case(cs$json_dup_keys)
  expect_equal(dk$data$values$v, c(5, 7))
  # booleans are 1/0, null is missing, numbers read back exactly
  co <- eda_validate_case(cs$json_columns)
  expect_equal(co$data$values$ok, c(1, 0, 1))
  expect_equal(co$data$values$v, c(1, 2.5, NA))
  nu <- eda_validate_case(cs$json_numbers)
  expect_equal(nu$data$values$b, c(0.1, 0.30000000000000004))
  expect_equal(nu$data$values$e, c(12345678901234567890, 1))
  expect_equal(nu$data$values$f, c(-2.5e-7, 1))
  expect_true(is.na(nu$data$values$g[1]))                                # 1e400 is not a number we keep
  # a column mixing numbers, text, objects and lists
  mt <- ww_eda_json_table(cs$json_mixed_types[[1]], "json")
  expect_equal(mt$header, c("date", "v", "v.a", "w"))
  expect_equal(mt$lists, "v")
  # text that would be a spreadsheet formula is only text in JSON
  expect_true(eda_validate_case(cs$json_formula_text)$ok)
})

test_that("the shapes: records, an object holding them, columns, JSON Lines", {
  cs <- eda_corpus()
  expect_match(eda_validate_case(cs$json_items)$checks[[5]]$detail, 'in "items"')
  expect_match(eda_validate_case(cs$json_one_key)$checks[[5]]$detail, 'in "list"')
  expect_match(eda_validate_case(cs$json_columns)$checks[[5]]$detail, "as columns")
  expect_equal(eda_validate_case(cs$json_lines)$summary$rows, 2)
  expect_equal(eda_validate_case(cs$ndjson)$summary$rows, 2)
  mk <- eda_validate_case(cs$json_market)
  expect_equal(mk$columns$place, "conn_country")
  expect_equal(mk$summary$markets, c("BR", "JP"))
  expect_true("personal" %in% ids_of(mk, "warn"))
  expect_false(any(c("ip_addr", "username") %in% c(mk$columns$numeric, mk$columns$ignored)))
})

test_that("the Spotify templates are recognised, with minutes and without personal fields", {
  tp <- eda_json_templates()
  expect_setequal(names(tp), c("spotify_extended_history.json", "spotify_recently_played.json", "spotify_streaming_history.json"))
  fmt <- vapply(tp, function(t) eda_validate_case(t)$summary$format, "")
  expect_equal(unname(fmt[c("spotify_extended_history.json", "spotify_streaming_history.json", "spotify_recently_played.json")]),
               c("Spotify extended streaming history", "Spotify streaming history (account data)", "Spotify Web API: recently played"))
  ext <- eda_validate_case(tp$spotify_extended_history.json)
  expect_equal(ext$data$values$minutes_played, ext$data$values$ms_played / 60000)
  expect_equal(ext$summary$markets, c("BR", "PT"))
  expect_true(all(ext$data$values$skipped %in% c(0, 1)))
  expect_match(ext$checks[[which(vapply(ext$checks, `[[`, "", "id") == "personal")]]$detail, "username, ip_addr")
  rp <- eda_validate_case(tp$spotify_recently_played.json)
  expect_equal(rp$columns$time, "played_at")
  expect_true("track.popularity" %in% rp$columns$numeric)
})

test_that("JSON limits: size, records, fields, depth", {
  L <- WW_EDA_LIMITS
  expect_equal(ids_of(ww_eda_validate(as.raw(rep(0x20, L$json_bytes + 1)), "big.json"), "fail"), "size")
  expect_equal(ids_of(ww_eda_validate(as.raw(rep(0x20, L$bytes + 1)), "big.csv"), "fail"), "size")   # CSV keeps its own limit
  ok_json <- paste0("[", paste(rep('{"date":"2024-01-01","v":1}', 3), collapse = ","), "]")
  expect_true(ww_eda_validate(ok_json, "x.json")$ok)
  many <- paste0("[", paste(rep('{"date":"2024-01-01","v":1}', L$rows + 1), collapse = ","), "]")
  expect_match(ww_eda_validate(many, "many.json")$checks[[5]]$detail, "Too large")
  deep_ok <- paste0("[", strrep('{"a":', L$json_depth - 2), "1", strrep("}", L$json_depth - 2), "]")
  expect_false(identical(ids_of(ww_eda_validate(deep_ok, "d.json"), "fail"), "json"))
  # a CSV file named .json is not JSON
  expect_equal(ids_of(ww_eda_validate("date,v\n2024-01-01,1\n2024-01-02,2\n", "f.json"), "fail"), "json")
})

test_that("a perfect correlation across countries has p = 0 (not missing), in R and in the browser", {
  # each country's chart is constant and your variable equals it exactly: r = 1 (or 1 minus a rounding
  # error, depending on the machine), and p must be 0 either way, as cor.test() says
  dates <- seq(as.Date("2024-01-01"), by = "day", length.out = 60)
  codes <- c("BR", "DE", "FR", "JP", "MX", "US")
  lv <- c(0.31, 0.47, 0.52, 0.66, 0.7, 0.83)
  values <- lapply(stats::setNames(WW_EVENT_METRICS$key, WW_EVENT_METRICS$key), function(k) matrix(rep(lv, each = 60), 60, 6))
  p <- list(dates = dates, codes = codes, values = values, top1 = matrix(1L, 60, 6))
  d <- list(day = rep(format(dates), 6), place = rep(codes, each = 60), values = list(x = rep(lv, each = 60)))
  m <- ww_eda_markets(ww_eda_daily(d, "x", "mean", p), p, "valence", 1, 60, codes)
  expect_false(is.na(m$p))
  expect_lt(m$p, 1e-10)
  node <- Sys.which("node")
  skip_if(!nzchar(node), "Node.js is not installed")
  js <- sprintf(paste0("const E = require(%s); const nd = 60, lv = [0.31, 0.47, 0.52, 0.66, 0.7, 0.83];",
                       "const v = new Float64Array(nd * 6); for (let m = 0; m < 6; m++) for (let d = 0; d < nd; d++) v[m * nd + d] = lv[m];",
                       "const panel = {start: Date.UTC(2024, 0, 1), days: nd, codes: ['BR','DE','FR','JP','MX','US'], values: {valence: v}};",
                       "const daily = {}; panel.codes.forEach((c, m) => { daily[c] = Array.from({length: nd}, () => lv[m]); });",
                       "const r = E.markets(daily, panel, 'valence', 1, nd, panel.codes); process.stdout.write(JSON.stringify({p: r.p}));"),
                shQuote(normalizePath(file.path(ww_asset_dir(), "js", "eda-engine.js"))))
  j <- jsonlite::fromJSON(paste(system2(node, c("-e", shQuote(js)), stdout = TRUE), collapse = ""))
  expect_false(is.null(j$p))
  expect_lt(j$p, 1e-10)
})
