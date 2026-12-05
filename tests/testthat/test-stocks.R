# Stock markets: the index registry, parsing and fetching closes (offline, from files), the experiments
# (a planted link is found, noise is not, and the p-values are adjusted across indexes), the market
# shocks in the events catalogue, and the page.

# A country-day panel with moving charts (the synthetic sample's charts do not move: every song charts
# every day), and synthetic closes. Synthetic data only: nothing here is a real index.
stock_panel <- function(codes = c("US", "BR", "GB", "JP", "DE", "FR", "KR", "MX", "AU"), nd = 420, seed = 5) {
  set.seed(seed)
  dates <- seq(as.Date("2023-11-01"), by = "day", length.out = nd)
  walk <- function() pmin(pmax(0.55 + cumsum(stats::rnorm(nd, 0, 0.004)) + stats::rnorm(nd, 0, 0.01), 0.05), 0.95)
  values <- lapply(stats::setNames(WW_EVENT_METRICS$key, WW_EVENT_METRICS$key), function(k) {
    m <- vapply(codes, function(c) walk(), numeric(nd))
    if (k == "tempo") m * 200 else m
  })
  list(dates = dates, codes = codes, values = values, top1 = matrix(1L, nd, length(codes)))
}

# Synthetic closes for the panel's countries and dates. `link`: how strongly returns follow the
# country's day-to-day change in chart happiness.
fake_closes <- function(panel, codes, link = 0, seed = 1) {
  set.seed(seed)
  days <- panel$dates
  out <- lapply(codes, function(cc) {
    ci <- match(cc, panel$codes)
    dv <- c(0, diff(panel$values$valence[, ci])); dv[is.na(dv)] <- 0
    trading <- !format(days, "%u") %in% c("6", "7")
    ret <- link * dv / stats::sd(dv) * 0.01 + stats::rnorm(length(days), 0, 0.01)
    close <- 100 * exp(cumsum(ifelse(trading, ret, 0)))
    data.frame(date = days[trading], id = tolower(cc), close = close[trading])
  })
  do.call(rbind, out)
}

test_that("the registry lists the main indexes, one country each", {
  r <- ww_indexes()
  expect_true(nrow(r) >= 12)
  expect_false(anyDuplicated(r$id) > 0)
  expect_true(all(r$country %in% WW_MARKETS$code))
  expect_true(all(c("sp500", "ftse100", "dax", "nikkei225", "ibovespa") %in% r$id))
})

test_that("closes are read from Stooq's and FRED's CSV formats", {
  st <- ww_indexes_parse("Date,Open,High,Low,Close,Volume\n2024-01-02,1,2,0.5,4742.83,100\n2024-01-03,1,2,0.5,4704.81,100\n", "sp500")
  expect_equal(st$close, c(4742.83, 4704.81))
  expect_equal(format(st$date), c("2024-01-02", "2024-01-03"))
  fr <- ww_indexes_parse("observation_date,SP500\n2024-01-01,.\n2024-01-02,4742.83\n", "sp500")
  expect_equal(nrow(fr), 1)
  expect_error(ww_indexes_parse("No data", "x"), "no date column")
})

test_that("fetching reads every index, reports failures and writes the cache (offline)", {
  d <- tempfile("ww-idx-"); dir.create(d)
  cl <- fake_closes(stock_panel(), c("US", "GB"))
  for (id in unique(cl$id)) {
    x <- cl[cl$id == id, ]
    utils::write.csv(data.frame(Date = format(x$date), Open = x$close, High = x$close, Low = x$close, Close = x$close, Volume = 0),
                     file.path(d, paste0(c(us = "sp500", gb = "ftse100")[[id]], ".csv")), row.names = FALSE)
  }
  f <- tempfile(fileext = ".csv.gz")
  st <- suppressWarnings(ww_indexes_fetch(c("sp500", "ftse100", "dax"), url = paste0("file://", d), file = f, quiet = TRUE))
  expect_true(st$ok[st$id == "sp500"])
  expect_true(st$ok[st$id == "ftse100"])
  expect_false(st$ok[st$id == "dax"])                                      # no file: reported, skipped
  back <- ww_indexes_load(f)
  expect_setequal(unique(back$id), c("sp500", "ftse100"))
})

test_that("the experiments find a planted link, and not noise, after adjusting across indexes", {
  panel <- stock_panel()
  codes <- panel$codes
  reg <- data.frame(id = tolower(codes), name = paste("Index", codes), country = codes, currency = "X", source = "stooq",
                    symbol = "x", notes = "", stringsAsFactors = FALSE)
  noise <- ww_build_stocks(fake_closes(panel, codes, link = 0, seed = 2), panel, reg)
  expect_equal(nrow(noise$table), length(codes))
  expect_true(all(noise$table$q_v >= noise$table$p_v - 1e-12))            # adjusted p-values are never smaller
  expect_lt(mean(noise$table$q_v <= 0.05), 0.5)
  planted <- ww_build_stocks(fake_closes(panel, codes, link = 3, seed = 2), panel, reg)
  expect_true(all(planted$table$r0 > 0.5))
  expect_true(mean(planted$table$q_v <= 0.05) >= 0.8)
  expect_true(length(planted$across) >= 1)                                 # across countries: one dot per index
  expect_equal(planted$across[[1]]$n, length(codes))
  expect_true(all(c("level", "valence") %in% names(planted$series$us)))
  expect_null(ww_build_stocks(NULL, panel, reg))
})

test_that("market shocks are curated events, tested in the Events lab", {
  ev <- ww_read_events(ww_extdata("events"))
  sh <- ev[ev$category == "Economy & markets", ]
  expect_equal(nrow(sh), 4)
  expect_true(all(c("stock-crash-2024-08", "tariff-crash-2025-04", "deepseek-selloff-2025", "fed-selloff-2024-12") %in% sh$id))
  expect_true("Economy & markets" %in% WW_EVENT_CATEGORIES)
  expect_true("Economy & markets" %in% names(WW_EVENT_CATEGORY_COLOURS))
  # the sample's dates (Nov 2024 to Feb 2025) cover two of them: the experiment runs
  b <- sample_bundle()
  for (id in c("fed-selloff-2024-12", "deepseek-selloff-2025")) {
    e <- sh[sh$id == id, ]
    r <- ww_event_effect(b$events$panel, e$start, e$end, e$places)
    expect_true(ww_verdict(r$family$p) %in% c("clear", "weak", "none"), label = id)
  }
})

test_that("the page has the stock market chapter, and Shiny can fetch", {
  b <- sample_bundle()
  html <- as.character(ww_page(b, "html"))
  expect_match(html, 'id="stocks"', fixed = TRUE)
  js <- page_json(html)
  expect_equal(length(js$stocks$registry$id), nrow(ww_indexes()))
  expect_null(js$stocks$results)
  expect_true(is.function(ww_handlers(b)[["stocks-fetch"]]))
  expect_true("stocks.js" %in% basename(ww_assets()$js))
})
