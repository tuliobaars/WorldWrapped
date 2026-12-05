test_that("news: an article counts only when its topic is in the title, lead or tags", {
  news <- data.frame(
    date = as.Date("2024-06-01") + 0:5, keyword = c("oscar", "oscar", "attack", "attack", "heat wave", "UN"),
    tags = c("Film; Oscars", "Formula One", "World news", "Football", "Climate", "World news"),
    title = c("Oscars night", "Oscar Piastri wins in Monaco", "Three killed in knife attack", "Attacking midfielder signs",
              "Heatwave grips Spain", "Un nouveau film"),
    lead = "", url = paste0("u", 1:6), section = c("Film", "Sport", "World news", "Football", "Environment", "Film"),
    stringsAsFactors = FALSE)
  rel <- ww_news_relevant(news)
  expect_setequal(rel$url, c("u1", "u3", "u5"))   # Piastri, football and French "Un" are not the topics
})

test_that("news: a burst of coverage becomes an event, tagged with its places", {
  rel <- ww_news_relevant(ww_read_news(sample_event_dirs()$news))
  ev <- ww_news_events(rel, as.Date("2024-12-01"), as.Date("2025-02-28"))
  expect_length(ev, 1)
  expect_equal(ev[[1]]$start, as.Date("2025-01-20"))
  expect_equal(ev[[1]]$end, as.Date("2025-01-22"))
  expect_equal(ev[[1]]$places, "JP")
  expect_equal(ev[[1]]$category, "Disaster & weather")
  expect_match(ev[[1]]$name, "^Storms: Storm batters Japan")
})

test_that("places: ALL, market codes and region tokens", {
  codes <- c("BR", "DE", "FR", "JP", "US")
  expect_equal(ww_event_markets("ALL", codes), codes)
  expect_equal(ww_event_markets("", codes), codes)
  expect_equal(ww_event_markets("us, br", codes), c("BR", "US"))
  expect_equal(ww_event_markets("region:Europe JP", codes), c("DE", "FR", "JP"))
  expect_length(ww_event_markets("XX", codes), 0)
})

test_that("the panel: one value per market and day, new entries after a warm-up", {
  b <- sample_bundle()
  p <- b$events$panel
  expect_equal(length(p$dates), as.integer(diff(range(p$dates))) + 1L)
  expect_false(WW_GLOBAL %in% p$codes)
  expect_equal(dim(p$values$valence), c(length(p$dates), length(p$codes)))
  expect_true(all(is.na(p$values$debuts[1:14, ])))                    # warm-up: new vs old is unknown
  expect_true(all(p$top1[!is.na(p$top1)] %in% b$data$all$tracks$id))
  enc <- jsonlite::fromJSON(ww_to_json(ww_panel_encode(p)))
  dec <- ww_panel_decode(enc)
  expect_lt(max(abs(dec$values$energy - p$values$energy), na.rm = TRUE), 1e-4)
  expect_lt(max(abs(dec$values$tempo - p$values$tempo), na.rm = TRUE), 0.005)
  expect_identical(is.na(dec$values$debuts), is.na(p$values$debuts))
  expect_identical(dec$top1, p$top1)
})

# A synthetic panel with a known effect planted in one market.
planted_panel <- function(effect = 0.1, market = "BR", seed = 1) {
  set.seed(seed)
  dates <- seq(as.Date("2024-01-01"), by = "day", length.out = 400)
  codes <- c("BR", "DE", "FR", "JP", "MX", "US")
  mk <- function() matrix(0.5 + stats::rnorm(400 * 6, 0, 0.01), 400, 6)
  values <- lapply(stats::setNames(WW_EVENT_METRICS$key, WW_EVENT_METRICS$key), function(k) mk())
  hit <- which(dates >= as.Date("2024-08-01") & dates <= as.Date("2024-08-07"))
  values$energy[hit, match(market, codes)] <- values$energy[hit, match(market, codes)] + effect
  list(dates = dates, codes = codes, values = values, top1 = matrix(1L, 400, 6))
}

test_that("the experiment finds a planted effect, and nothing where there is none", {
  p <- planted_panel(0.1)
  r <- ww_event_effect(p, "2024-08-01", "2024-08-07", "BR")
  expect_equal(r$treated, "BR")
  expect_length(r$control, 5)
  expect_equal(r$metrics$energy$effect, 0.1, tolerance = 0.01)
  expect_equal(ww_event_headline(r)$metric, "energy")
  expect_equal(ww_event_headline(r)$verdict, "clear")
  expect_equal(r$family$p, 1 / (1 + r$family$n))                       # no placebo window comes close
  expect_equal(r$metrics$energy$per_market[1], r$metrics$energy$treated_during - r$metrics$energy$treated_before)

  quiet <- ww_event_effect(p, "2024-10-01", "2024-10-07", "BR")
  expect_equal(ww_event_headline(quiet)$verdict, "none")

  ww <- ww_event_effect(p, "2024-08-01", "2024-08-07", "ALL")       # worldwide: no other markets
  expect_length(ww$control, 0)
  expect_true(is.na(ww$metrics$energy$control_before))
})

test_that("placebo windows share the event's weekday and never touch it", {
  p <- planted_panel(0)
  r <- ww_event_effect(p, "2024-08-01", "2024-08-07", "BR", baseline = 28)
  expect_equal(r$metrics$energy$n_placebo, length(r$metrics$energy$placebo))
  s <- as.integer(as.Date("2024-08-01") - p$dates[1]) + 1L
  starts <- seq(s %% 7, 400, by = 7)
  starts <- starts[starts - 28 >= 1 & starts + 6 <= 400 & abs(starts - s) >= 7 + 28]
  expect_equal(r$metrics$energy$n_placebo, length(starts))
  expect_true(all((starts - s) %% 7 == 0))
})

test_that("the experiment refuses impossible events", {
  p <- planted_panel()
  expect_error(ww_event_effect(p, "2024-01-05", "2024-01-06", "BR"), "baseline")
  expect_error(ww_event_effect(p, "2024-08-07", "2024-08-01", "BR"), "start date")
  expect_error(ww_event_effect(p, "2024-08-01", "2024-08-07", "XX"), "no country")
})

test_that("the browser engine gives the same answers as R (DLV-31)", {
  node <- Sys.which("node")
  skip_if(!nzchar(node), "Node.js is not installed")
  b <- sample_bundle()
  enc_json <- ww_to_json(ww_panel_encode(b$events$panel))
  dec <- ww_panel_decode(jsonlite::fromJSON(enc_json))
  cases <- list(c("2024-12-24", "2024-12-26", "ALL"), c("2025-01-10", "2025-01-16", "BR"),
                c("2025-02-01", "2025-02-07", "region:Europe"), c("2025-01-05", "2025-01-20", "US JP"))
  regions <- as.list(stats::setNames(market_info(dec$codes)$region, dec$codes))
  tmp <- tempfile(fileext = ".json")
  writeLines(ww_to_json(list(panel = jsonlite::fromJSON(enc_json), cases = cases, regions = regions)), tmp)
  js <- sprintf(paste0(
    "const E = require(%s); const fs = require('fs'); const d = JSON.parse(fs.readFileSync(%s));",
    "const P = E.decodePanel(d.panel);",
    "const out = d.cases.map(c => { const r = E.effect(P, c[0], c[1], c[2], {regionOf: d.regions});",
    "  return {treated: r.treated, family: r.family, m: Object.fromEntries(Object.entries(r.metrics).map(([k, x]) =>",
    "  [k, [x.effect, x.z, x.p, x.placebo_sd, x.treated_before, x.treated_during]])), pm: r.metrics.energy.per_market}; });",
    "process.stdout.write(JSON.stringify(out));"),
    shQuote(normalizePath(ww_assets()$js[1])), shQuote(tmp))
  out <- system2(node, c("-e", shQuote(js)), stdout = TRUE)
  j <- jsonlite::fromJSON(paste(out, collapse = ""), simplifyVector = FALSE)
  num <- function(x) vapply(x, function(v) if (is.null(v)) NA_real_ else as.numeric(v), 0)
  for (i in seq_along(cases)) {
    r <- ww_event_effect(dec, cases[[i]][1], cases[[i]][2], cases[[i]][3])
    expect_identical(unlist(j[[i]]$treated), r$treated)
    for (k in names(r$metrics)) {
      m <- r$metrics[[k]]
      expect_equal(num(j[[i]]$m[[k]]), c(m$effect, m$z, m$p, m$placebo_sd, m$treated_before, m$treated_during),
                   tolerance = 1e-9, label = paste(cases[[i]][3], k))
    }
    expect_equal(num(list(j[[i]]$family$p, j[[i]]$family$max_z)), c(r$family$p, r$family$max_z), tolerance = 1e-9)
    expect_equal(num(j[[i]]$pm), r$metrics$energy$per_market, tolerance = 1e-9)
  }
})

test_that("the songs that rose are the ones that gained chart points", {
  b <- sample_bundle()
  s <- ww_event_songs(b$events$chart_days, b$events$panel, "2025-01-10", "2025-01-16", "BR")
  expect_true(nrow(s) <= 6)
  expect_false(is.unsorted(rev(s$gain)))
  expect_true(all(s$gain > 0))
  expect_equal(s$gain, s$during - s$before)
})

test_that("the catalogue: curated and news events, each tested", {
  b <- sample_bundle()
  cat <- b$events$catalogue
  expect_setequal(cat$source, c("Curated", "The Guardian"))
  expect_false("too-early" %in% cat$id)                              # no room for its baseline
  expect_true(all(cat$id %in% names(b$events$results)))
  expect_true(all(vapply(b$events$results, `[[`, "", "verdict") %in% c("clear", "weak", "none")))
  ej <- ww_events_json(b)
  expect_true(all(unlist(lapply(ej$songs, `[[`, "id")) %in% ej$tracks$id))
  expect_true(all(c("key", "label", "up", "down") %in% names(ej$metrics)))
})

test_that("the curated events file is well formed", {
  f <- ww_extdata("events", "curated_events.csv")
  ev <- utils::read.csv(f, stringsAsFactors = FALSE, colClasses = "character")
  expect_false(anyDuplicated(ev$id) > 0)
  expect_true(all(!is.na(as.Date(ev$start))) && all(!is.na(as.Date(ev$end))))
  expect_true(all(as.Date(ev$end) >= as.Date(ev$start)))
  expect_true(all(ev$category %in% WW_EVENT_CATEGORIES))
  tok <- unlist(strsplit(toupper(ev$places), " "))
  ok <- tok == "ALL" | tok %in% WW_MARKETS$code | sub("^REGION:", "", tok) %in% toupper(gsub(" ", "_", WW_REGIONS))
  expect_true(all(ok), info = paste(tok[!ok], collapse = " "))
})

test_that("Shiny serves the panel and the songs of any event", {
  b <- sample_bundle()
  h <- ww_handlers(b)
  pan <- ww_reply(h, list(id = "p", kind = "panel"))
  expect_true(pan$ok)
  reply <- jsonlite::fromJSON(ww_reply_json(pan))
  expect_equal(reply$data$codes, b$events$panel$codes)                # verbatim JSON inside the reply
  s <- ww_reply(h, list(id = "s", kind = "songs", start = "2025-01-10", end = "2025-01-16", places = "BR", baseline = 28))
  expect_true(s$ok)
  expect_true(all(c("id", "gain", "name", "artists") %in% names(s$data)))
})

test_that("the real data: Christmas clearly changed the world's charts", {
  b <- real_bundle()
  r <- b$events$results[["christmas-2024"]]
  expect_equal(r$verdict, "clear")
  expect_gte(sum(b$events$catalogue$source == "Curated"), 60)
  expect_gte(sum(b$events$catalogue$source == "The Guardian"), 10)
})
