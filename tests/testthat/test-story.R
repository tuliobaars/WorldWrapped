test_that("every card module builds, in deck order, with its own accent", {
  b <- sample_bundle()
  cards <- ww_story_cards(b$data$all)
  ids <- vapply(cards, `[[`, "", "id")
  expect_equal(ids[1], "intro")
  expect_equal(ids[length(ids)], "outro")
  expect_gte(length(cards), 12)
  expect_true(all(ids %in% names(WW_SLIDE_ACCENTS)))
  for (card in cards) {
    expect_true(nzchar(card$title))
    expect_match(card$accent, "^#[0-9a-fA-F]{6}$")
    expect_s3_class(card$tag, "shiny.tag.list")
  }
})

test_that("a card that fails is skipped with a warning, not fatal", {
  b <- sample_bundle()
  broken <- function(p) stop("boom")
  expect_warning(cards <- ww_story_cards(b$data$all, list(card_intro, broken, card_outro)), "boom")
  expect_equal(vapply(cards, `[[`, "", "id"), c("intro", "outro"))
})

test_that("cards that lack data return NULL instead of a half-empty slide", {
  b <- sample_bundle()
  p <- b$data$all
  p$facts$reign <- NULL
  expect_null(card_reign(p))
  p$momentum <- p$momentum[0, ]
  expect_null(card_climber(p))
})

test_that("song titles are escaped in the cards", {
  b <- sample_bundle()
  p <- b$data$all
  p$tracks$name[1] <- "<script>alert(1)</script>"
  html <- as.character(card_anthem(p)$tag)
  expect_false(grepl("<script>", html, fixed = TRUE))
  expect_match(html, "&lt;script&gt;", fixed = TRUE)
})

test_that("inline text keeps its spaces and escapes text", {
  x <- as.character(ww_inline("A ", htmltools::tags$span(23, " songs, ", htmltools::tags$b("x")), " <end>."))
  expect_equal(x, "A <span>23 songs, <b>x</b></span> &lt;end&gt;.")
})

test_that("the journey is written from the data", {
  b <- real_bundle()
  steps <- ww_journey_steps(b$data$all)
  expect_equal(steps[[1]]$layout, "regions")
  expect_match(steps[[1]]$title, "^72 countries")
  happy <- steps[[which(vapply(steps, function(s) identical(s$metric, "valence"), TRUE))]]
  cp <- b$data$all$profiles
  cp <- cp[cp$country != WW_GLOBAL, ]
  expect_match(happy$body, cp$name[which.max(cp$valence)], fixed = TRUE)
})
