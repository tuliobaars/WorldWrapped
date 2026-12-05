test_that("preparation cleans codes, flags and dates", {
  raw <- tibble::tibble(
    country = c("", " br ", "US"), snapshot_date = c("2024-01-01", "2024-01-02", "2024-01-02"),
    name = c(" A ", "B", "C"), artists = c("X", "Y, Z", "Tyler, The Creator"), daily_rank = c(1L, 2L, 3L),
    popularity = 90, is_explicit = c("True", "False", "True"), album_release_date = c("1900-01-01", "2023-05-01", ""),
    danceability = c(0.5, 1.2, -0.1), energy = 0.5, valence = 0.5, tempo = c(120, 0, 99)
  )
  df <- ww_prepare(raw)
  expect_equal(df$country, c(WW_GLOBAL, "BR", "US"))      # Spotify's Global Top 50 has an empty code
  expect_s3_class(df$date, "Date")
  expect_equal(df$name[1], "A")
  expect_equal(df$is_explicit, c(TRUE, FALSE, TRUE))
  expect_true(is.na(df$release_year[1]))                   # 1900 is a placeholder date
  expect_equal(df$release_year[2], 2023L)
  expect_equal(df$danceability, c(0.5, 1, 0))               # audio scores are clamped to 0-1
  expect_true(is.na(df$tempo[2]))                           # tempo 0 means unknown
})

test_that("collaborations split, but names with a comma stay whole", {
  expect_equal(split_artists("Tyler, The Creator, Kali Uchis")[[1]], c("Tyler, The Creator", "Kali Uchis"))
  expect_equal(split_artists("A, B,C")[[1]], c("A", "B", "C"))
})

test_that("market info knows names and regions, and the Global chart", {
  mi <- market_info(c("BR", "GLOBAL", "XX"))
  expect_equal(mi$name, c("Brazil", "Global Top 50", "XX"))
  expect_equal(mi$region, c("Latin America", "Global", "Other"))
  expect_true(all(WW_MARKETS$region %in% WW_REGIONS))
  expect_false(anyDuplicated(WW_MARKETS$code) > 0)
})
