# The news desk: the source registry, the parsers (RSS 2.0, Atom, RDF, The Guardian, GDELT, NewsAPI),
# dates, topics, fetching (from file:// fixtures, offline), the stories and their indicators, and the
# page and Shiny plumbing.

fixture <- function(...) testthat::test_path("fixtures", "news", ...)
read_fixture <- function(f) paste(readLines(fixture(f), warn = FALSE, encoding = "UTF-8"), collapse = "\n")

test_that("the source registry is complete and does not rate anyone", {
  s <- ww_news_sources()
  expect_true(nrow(s) >= 15)
  expect_false(anyDuplicated(s$id) > 0)
  expect_true(all(s$connector %in% c("guardian_api", "rss", "gdelt", "newsapi")))
  expect_true(all(s$ownership %in% WW_NEWS_OWNERSHIP))
  expect_true(all(grepl("^https://", s$feed)))
  expect_true(all(!nzchar(s$lean)))                                    # lean is left to the user, with a source
  expect_true(all(nzchar(s$country[!s$connector %in% c("gdelt", "newsapi")])))
  expect_true(all(c("guardian", "bbc", "aljazeera", "billboard", "gdelt") %in% s$id))
})

test_that("dates are read from every format the sources use", {
  d <- ww_news_day(c("2025-06-10T14:03:00Z", "2025-06-10T23:30:00-05:00", "Tue, 10 Jun 2025 23:30:00 -0500",
                     "Tue, 10 Jun 2025 14:03:00 GMT", "10 Jun 2025 01:00 +0200", "20250610T140300Z", "2025-06-10",
                     "2025-06-10 08:00", "not a date", "Wed, 31 Feb 2025 10:00:00 GMT"))
  expect_equal(format(d[1:8]), c("2025-06-10", "2025-06-11", "2025-06-11", "2025-06-10", "2025-06-09", "2025-06-10",
                                 "2025-06-10", "2025-06-10"))
  expect_true(is.na(d[9]))
})

test_that("feeds are parsed: RSS 2.0, Atom and RDF", {
  src <- list(id = "ex", domain = "news.example.org", country = "US", language = "en")
  r <- ww_news_from_feed(read_fixture("rss2.xml"), src)
  expect_equal(nrow(r), 4)
  expect_equal(r$date[1], "2025-01-22")                                 # 23:30 at -05:00 is the next day in UTC
  expect_equal(r$lead[1], "A strong earthquake hit Japan on Tuesday.")  # markup stripped
  expect_equal(r$tags[1], "Japan; Asia")
  expect_equal(r$lead[2], "Forecasters expect an active year & more storms.")
  a <- ww_news_from_feed(read_fixture("atom.xml"), modifyList(src, list(domain = "music.example.com")))
  expect_equal(a$url, c("https://music.example.com/madonna-rio", "https://music.example.com/opinion/oscars"))
  expect_equal(a$date, c("2024-05-02", "2024-03-11"))
  expect_equal(a$tags[1], "Brazil")
  rdf <- ww_news_from_feed(read_fixture("rdf.xml"), modifyList(src, list(domain = "dw.example", country = "DE")))
  expect_equal(rdf$date, "2024-07-18")
  expect_equal(rdf$tags, "Spain")
  expect_equal(rdf$outlet_country, "DE")
})

test_that("feeds cannot reach the network or expand external entities", {
  xxe <- paste0('<?xml version="1.0"?><!DOCTYPE rss [<!ENTITY x SYSTEM "file:///etc/passwd">]>',
                '<rss><channel><item><title>&x;storm</title><link>https://e.x/a</link><pubDate>2025-01-01</pubDate></item></channel></rss>')
  r <- tryCatch(ww_news_from_feed(xxe, list(id = "x", domain = "e.x", country = "", language = "")), error = function(e) NULL)
  if (!is.null(r) && nrow(r)) expect_false(grepl("root:", r$title))
  succeed()
})

test_that("APIs are parsed: The Guardian, GDELT and NewsAPI", {
  g <- ww_news_from_guardian(read_fixture("guardian.json"))
  expect_equal(nrow(g), 2)
  expect_equal(g$section[1], "Music")
  expect_equal(g$tags[1], "Amy Winehouse; UK news")
  expect_equal(g$outlet[1], "theguardian.com")
  gd <- ww_news_from_gdelt(read_fixture("gdelt.json"))
  expect_equal(gd$outlet, c("example-news.com", "noticias.example.br", "example-news.com"))
  expect_equal(gd$outlet_country, c("US", "BR", "US"))
  expect_equal(gd$language, c("en", "pt", "en"))
  expect_equal(gd$date[1], "2025-07-30")
  na <- ww_news_from_newsapi(read_fixture("newsapi.json"))
  expect_equal(na$outlet, "wire.example.net")
  expect_error(ww_news_from_newsapi('{"status":"error","message":"apiKey missing"}'), "apiKey")
})

test_that("articles are matched to topics with the desk's rules", {
  r <- ww_news_from_feed(read_fixture("rss2.xml"), list(id = "ex", domain = "news.example.org", country = "US", language = "en"))
  tp <- ww_news_classify(r)
  expect_equal(tp, c("earthquake", "hurricane;storm", "", ""))          # "heart attack" is not an attack
  g <- ww_news_from_guardian(read_fixture("guardian.json"))
  expect_equal(ww_news_classify(g, keyword = "Amy Winehouse"), c("Amy Winehouse", ""))
  expect_equal(ww_news_framing(data.frame(
    url = c("https://x/live/1", "https://x/commentisfree/2", "https://x/3", "https://x/4"),
    title = c("Storm - live", "A view", "Hurricane explained", "Storm hits"),
    section = c("World news", "Opinion", "World news", "World news"), tags = "")),
    c("Live", "Opinion", "Analysis", "Report"))
})

test_that("fetching reads every connector and appends to the cache (offline, from files)", {
  s <- ww_news_sources()
  s <- s[s$id %in% c("bbc", "dw", "guardian", "gdelt", "newsapi"), ]
  s$feed[s$id == "bbc"] <- paste0("file://", normalizePath(fixture("rss2.xml")))
  s$feed[s$id == "dw"] <- paste0("file://", normalizePath(fixture("rdf.xml")))
  s$feed[s$id == "guardian"] <- paste0("file://", normalizePath(fixture("guardian.json")))
  s$feed[s$id == "gdelt"] <- paste0("file://", normalizePath(fixture("gdelt.json")))
  f <- tempfile(fileext = ".csv.gz")
  withr::local_envvar(NEWSAPI_KEY = "")
  st <- ww_news_fetch(c("bbc", "dw", "guardian", "gdelt", "newsapi"), from = as.Date("2024-01-01"), to = as.Date("2025-12-31"),
                      sources = s, file = f, pause = 0, quiet = TRUE)
  expect_equal(st$id, s$id)
  expect_equal(st$ok, c(TRUE, TRUE, TRUE, TRUE, FALSE))                  # NewsAPI without a key is reported, not fatal
  expect_match(st$message[st$id == "newsapi"], "NEWSAPI_KEY")
  new <- attr(st, "articles")
  expect_true(all(nzchar(new$topics)))
  expect_true(all(c("earthquake", "hurricane", "heat wave", "Amy Winehouse", "tsunami") %in% unlist(strsplit(new$topics, ";"))))
  expect_false(anyDuplicated(new$url) > 0)                               # the Guardian fixture answers every topic: kept once
  back <- ww_news_load(f)
  expect_equal(sort(back$url), sort(new$url))
  # fetching again adds nothing new
  st2 <- ww_news_fetch(c("bbc"), sources = s, file = f, pause = 0, quiet = TRUE)
  expect_equal(nrow(ww_news_load(f)), nrow(back))
  # a source that fails is reported and skipped
  s$feed[s$id == "bbc"] <- "file:///nonexistent/feed.xml"
  st3 <- suppressWarnings(ww_news_fetch("bbc", sources = s, file = f, pause = 0, quiet = TRUE))
  expect_false(st3$ok)
})

test_that("the desk: stories, indicators and blind spots", {
  b <- sample_bundle()
  nw <- b$news
  expect_false(is.null(nw))
  expect_true(length(nw$stories) >= 1)
  s <- nw$stories[[1]]
  expect_true(all(c("id", "title", "articles", "outlets", "by_ownership", "by_frame", "by_country", "flags", "verdict",
                    "timeline", "headlines") %in% names(s)))
  expect_equal(sum(as.integer(sub(".*:", "", strsplit(s$by_ownership, "|", fixed = TRUE)[[1]]))), s$articles)
  expect_equal(length(s$timeline$counts), s$days + 28)
  expect_match(s$flags, "one-outlet")                                     # the sample has one outlet
  # the sample's storm spike (20-22 Jan 2025, Japan) is both a story and an Events lab event, tested
  st <- Filter(function(x) x$topic == "storm", nw$stories)
  expect_length(st, 1)
  expect_equal(st[[1]]$start, "2025-01-20")
  expect_equal(st[[1]]$places, "JP")
  expect_true(st[[1]]$event %in% b$events$catalogue$id)
  expect_true(st[[1]]$verdict %in% c("clear", "weak", "none"))
  expect_match(st[[1]]$flags, "from-abroad")                             # told from Britain about Japan
  expect_equal(nw$sources$status[nw$sources$id == "guardian"], "in this build")
})

test_that("multi-outlet stories: ownership, countries and local coverage", {
  days <- seq(as.Date("2025-01-01"), as.Date("2025-03-31"), by = "day")
  mk <- function(outlet, cc, n, day) data.frame(date = format(rep(day, n)), source = "x", outlet = outlet, outlet_country = cc,
                                                language = "en", topics = "earthquake", title = paste("Earthquake in Tokyo", seq_len(n), outlet),
                                                lead = "", url = paste0("https://", outlet, "/", format(day), "/", seq_len(n)),
                                                section = "World", tags = "Japan", stringsAsFactors = FALSE)
  a <- rbind(mk("bbc.co.uk", "GB", 4, as.Date("2025-02-10")), mk("nhk.example.jp", "JP", 3, as.Date("2025-02-10")),
             mk("aljazeera.com", "QA", 2, as.Date("2025-02-10")), mk("bbc.co.uk", "GB", 1, as.Date("2025-01-05")))
  nw <- ww_build_news(a, ww_news_sources(), events = NULL)
  expect_length(nw$stories, 1)
  s <- nw$stories[[1]]
  expect_equal(s$outlets, 3)
  expect_equal(s$by_ownership, "Public broadcaster:4|Unknown:3|State-funded:2")
  expect_equal(s$by_country, "GB:4|JP:3|QA:2")
  expect_equal(s$local, round(3 / 9, 3))
  expect_false(grepl("one-outlet|from-abroad", s$flags))
  expect_equal(s$verdict, "")                                             # no charts given
  expect_equal(nrow(nw$outlets), 3)
})

test_that("the page has the news desk, and Shiny can fetch", {
  b <- sample_bundle()
  html <- as.character(ww_page(b, "html"))
  expect_match(html, 'id="news"', fixed = TRUE)
  expect_match(html, 'data-section="news"', fixed = TRUE)
  js <- page_json(html)
  expect_equal(length(js$news$stories), length(b$news$stories))
  expect_true(all(c("ownership", "frames", "countries") %in% names(js$news$colours)))
  expect_true("news.js" %in% basename(ww_assets()$js))
  h <- ww_handlers(b)
  expect_true(is.function(h[["news-fetch"]]))
  bad <- ww_reply(h, list(id = "r1", kind = "news-fetch", ids = list("nope")))
  expect_false(bad$ok)
  expect_match(bad$error, "at least one source")
})

test_that("the desk's colours are readable on both canvases", {
  for (col in c(unlist(WW_NEWS_COLOURS$ownership), unlist(WW_NEWS_COLOURS$frames), WW_NEWS_COLOURS$countries)) {
    expect_gte(tl_contrast(col, "#000000"), 3, label = col)
    expect_gte(tl_contrast(col, "#f8f7f3"), 3, label = col)
  }
})
