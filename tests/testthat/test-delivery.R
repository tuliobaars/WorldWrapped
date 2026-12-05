test_that("the front-end assets are host-safe (DLV-06)", {
  a <- ww_assets()
  chk <- ww_taiga()$taiga_check_assets(c(a$css, a$js))
  expect_true(all(chk$ok), info = paste(chk$file[!chk$ok], collapse = ", "))
})

test_that("both hosts get the same page; only the data transport differs", {
  b <- sample_bundle()
  shiny_html <- as.character(ww_page(b, "shiny"))
  html_html <- as.character(ww_page(b, "html"))
  expect_match(shiny_html, 'data-mode="shiny"', fixed = TRUE)
  expect_match(html_html, 'data-mode="html"', fixed = TRUE)
  expect_match(html_html, 'data-theme="dark"', fixed = TRUE)              # first paint has its theme (DLV-07)
  for (id in names(WW_SECTIONS)) expect_match(html_html, sprintf('id="%s"', id), fixed = TRUE)
  js <- page_json(shiny_html)
  jh <- page_json(html_html)
  expect_null(js$periods$all$markets)                                     # Shiny asks the server
  expect_setequal(names(jh$periods$all$markets), b$markets$code)          # HTML embeds every market
  expect_equal(js$periods$all$search, "server")
  expect_equal(jh$periods$all$search, "embedded")
  expect_equal(js$meta$mode, "shiny")
  expect_false(grepl('id="ww-panel"', shiny_html, fixed = TRUE))          # Shiny sends the panel on request
  expect_true(length(js$events$catalogue$id) > 0)
})

test_that("the Shiny page is rendered once and served from the cache", {
  b <- sample_bundle()
  b$sample <- FALSE; b$fingerprint <- "test"; b$built_at <- format(Sys.time())
  tmp <- tempfile("ww-cache-")
  withr::local_options(WorldWrapped.cache = tmp)
  t1 <- system.time(h1 <- ww_page_html(b, "shiny"))[["elapsed"]]
  expect_true(file.exists(file.path(tmp, "page-shiny.html")))
  t2 <- system.time(h2 <- ww_page_html(b, "shiny"))[["elapsed"]]
  expect_identical(h1, h2)
  expect_lt(t2, t1)
})

test_that("a market looks the same embedded and served (DLV-31)", {
  b <- sample_bundle()
  served <- ww_reply(ww_handlers(b), list(id = "r1", kind = "market", code = "BR", period = "all"))
  expect_true(served$ok)
  embedded <- ww_payload(b, "html")$periods$all$markets$BR
  expect_identical(ww_to_json(served$data), ww_to_json(embedded))
})

test_that("the HTML file embeds every song it can open", {
  b <- sample_bundle()
  p <- ww_payload(b, "html")$periods$all
  known <- p$tracks$id
  referenced <- c(unlist(lapply(p$markets, function(m) c(m$top$id, m$only_here$id))), p$momentum$id)
  expect_true(all(referenced %in% known))
  expect_true(all(nzchar(p$tracks$charts)))
})

test_that("the transport answers, and fails politely", {
  b <- sample_bundle()
  h <- ww_handlers(b)
  expect_false(ww_reply(h, list(id = "x", kind = "nope"))$ok)
  bad <- ww_reply(h, list(id = "y", kind = "market", code = "ZZ", period = "all"))
  expect_false(bad$ok)
  expect_match(bad$error, "unknown country")
  s <- ww_reply(h, list(id = "z", kind = "search", query = "smile", period = "all"))
  expect_true(s$ok)
  expect_equal(s$data$name, "Die With A Smile")
  r <- ww_reply(h, list(id = "w", kind = "record", track = s$data$id[1], period = "all"))
  expect_match(r$data$charts, "^[A-Z]+:[0-9]+:[0-9]+:[0-9]+")
})

test_that("the Shiny server replies over one custom message (DLV-11)", {
  b <- sample_bundle()
  sent <- list()
  server <- ww_server(b, send = function(session, reply) sent[[length(sent) + 1]] <<- reply)
  shiny::testServer(server, {
    session$setInputs(ww_msg = list(id = "r1", kind = "market", code = "US", period = "all"))
    session$setInputs(ww_msg = list(id = "r2", kind = "search", query = "apt", period = "all"))
  })
  expect_length(sent, 2)
  expect_equal(sent[[1]]$id, "r1")
  expect_equal(sent[[1]]$data$code, "US")
  expect_equal(sent[[2]]$data$name, "APT.")
})

test_that("the standalone HTML file is complete and offline", {
  b <- sample_bundle()
  out <- ww_export_html(b, tempfile(fileext = ".html"))
  html <- paste(readLines(out, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  expect_match(html, "^<!DOCTYPE html>")
  expect_match(html, '<style id="ww-css">', fixed = TRUE)
  for (i in seq_along(WW_SCRIPTS)) expect_match(html, sprintf('<script id="ww-js-%d">', i), fixed = TRUE)
  expect_match(html, '<script type="application/json" id="ww-panel">', fixed = TRUE)   # the events panel
  # no network on load (DLV-02): the only outside address is Spotify's player, which the preview
  # button builds when a visitor presses play
  ext <- regmatches(html, gregexpr('(src|href)="(https?:)?//[^"]*', html, perl = TRUE))[[1]]
  expect_true(all(grepl("^src=\"https://open\\.spotify\\.com/embed/track/", ext)))
  expect_false(grepl("@import|url\\(https?:", html, perl = TRUE))
  expect_match(html, 'rel="icon" href="data:image/svg+xml', fixed = TRUE)
  j <- page_json(html)
  expect_equal(j$meta$mode, "html")
  expect_true(isTRUE(j$meta$sample))
})
