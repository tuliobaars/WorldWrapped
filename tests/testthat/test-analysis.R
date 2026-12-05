test_that("the bundle has one entry per period and ranks songs by chart points", {
  b <- sample_bundle()
  expect_true(isTRUE(b$sample))
  expect_true("all" %in% b$periods$id)
  expect_equal(names(b$data), b$periods$id)
  p <- b$data$all
  expect_equal(p$tracks$id, seq_len(nrow(p$tracks)))
  expect_false(is.unsorted(rev(p$tracks$points)))              # id 1 has the most points
  expect_false(WW_GLOBAL %in% p$track_charts$country[p$track_charts$country != WW_GLOBAL])
  expect_equal(p$overview$n_markets, 10)                        # the Global chart is not a market
  expect_true(p$overview$has_global)
  expect_equal(sum(unlist(p$overview$reach)), 1, tolerance = 1e-9)
})

test_that("chart points: 50 a day at #1 down to 1 at #50", {
  df <- ww_prepare(tibble::tibble(country = "US", snapshot_date = "2024-01-01", name = paste("S", 1:50),
                                  artists = "A", daily_rank = 1:50, popularity = 50, danceability = .5,
                                  energy = .5, valence = .5, tempo = 100))
  p <- ww_build_period(df, list(id = "all", label = "All", range = "", days = 1))
  expect_equal(p$tracks$points[p$tracks$name == "S 1"], 50)
  expect_equal(p$tracks$points[p$tracks$name == "S 50"], 1)
})

test_that("market payloads rank by points and only list local songs as 'only here'", {
  b <- sample_bundle()
  m <- ww_market_payload(b, "all", "BR")
  expect_false(isTRUE(m$empty))
  expect_false(is.unsorted(rev(m$top$points)))
  expect_true(all(m$only_here$markets == 1))
  expect_true(isTRUE(ww_market_payload(b, "all", "ZZ")$empty))
  expect_error(ww_market_payload(b, "1999", "BR"), "unknown period")
})

test_that("track search and records", {
  b <- sample_bundle()
  res <- ww_track_search(b, "all", "espresso")
  expect_equal(res$name, "Espresso")
  expect_equal(nrow(ww_track_search(b, "all", "  ")), 0)
  r <- ww_track_record(b, "all", res$id)
  expect_equal(r$track$name, "Espresso")
  expect_true(all(c("country", "best_rank", "entries") %in% names(r$charts)))
  expect_null(ww_track_record(b, "all", 99999))
})

test_that("the real data: 72 markets, the Global chart kept apart, facts that hold", {
  b <- real_bundle()
  p <- b$data$all
  expect_equal(p$overview$n_markets, 72)
  expect_false(WW_GLOBAL %in% p$profiles$country[p$profiles$region != "Global"])
  expect_equal(p$tracks$name[1], "Die With A Smile")
  f <- p$facts
  reign <- p$track_charts[p$track_charts$id == f$reign$id & p$track_charts$country == f$reign$country, ]
  expect_equal(reign$days_at_1, f$reign$days)
  expect_equal(max(p$track_charts$days_at_1[p$track_charts$country != WW_GLOBAL]), f$reign$days)
})
