# Media: covers and previews retrieved (from local copies of what Spotify's embed page, its oEmbed
# answer and the iTunes Search API return), made small, stored, served to the page; and the player.

fx <- function(...) testthat::test_path("fixtures", "media", ...)

# a fake web: each song's embed page, the oEmbed and iTunes answers, and the images they point at
fake_web <- function(pages) {
  root <- tempfile("ww-web-"); dir.create(file.path(root, "embed"), recursive = TRUE)
  for (sid in names(pages)) file.copy(fx(pages[[sid]]), file.path(root, "embed", sid))
  file.copy(fx("oembed.json"), file.path(root, "oembed"))
  file.copy(fx("itunes.json"), file.path(root, "itunes"))
  dir.create(file.path(root, "img")); dir.create(file.path(root, "itunes-img", "apt"), recursive = TRUE)
  for (id in c("ab67616d00001e0282ea2e9e1858aa012c57cd45", "ab67616d00001e0236032cb4acd9df050bc2e197")) file.copy(fx("cover300.jpg"), file.path(root, "img", id))
  file.copy(fx("itunes100.jpg"), file.path(root, "itunes-img", "apt", "256x256bb.jpg"))
  u <- paste0("file://", normalizePath(root))
  list(embed = paste0(u, "/embed/"), oembed = paste0(u, "/oembed"), itunes = paste0(u, "/itunes"),
       rewrite = c("https://image-cdn-ak.spotifycdn.com/image/" = paste0(u, "/img/"),
                   "https://is1-ssl.mzstatic.com/image/thumb/Music/" = paste0(u, "/itunes-img/")))
}

test_that("Spotify's embed page gives the cover and the preview", {
  e <- ww_media_from_embed(paste(readLines(fx("embed-with-everything.html"), warn = FALSE), collapse = ""))
  expect_match(e$preview, "^https://p\\.scdn\\.co/mp3-preview/0123456789abcdef")
  expect_equal(e$cover, "https://image-cdn-ak.spotifycdn.com/image/ab67616d00001e0282ea2e9e1858aa012c57cd45")   # the 300 px one
  none <- ww_media_from_embed("<html>nothing</html>")
  expect_equal(c(none$preview, none$cover), c("", ""))
  esc <- ww_media_from_embed('{"url":"https:\\u002F\\u002Fp.scdn.co\\u002Fmp3-preview\\u002Fabc"}')
  expect_equal(esc$preview, "https://p.scdn.co/mp3-preview/abc")
})

test_that("the iTunes fallback matches title and artist, and asks for 256 px", {
  it <- ww_media_from_itunes(paste(readLines(fx("itunes.json"), warn = FALSE), collapse = ""), "APT.", "ROS\u00c9, Bruno Mars")
  expect_equal(it$preview, "https://audio-ssl.itunes.apple.com/itunes-assets/AudioPreview/apt.m4a")   # not the other artist's
  expect_equal(it$cover, "https://is1-ssl.mzstatic.com/image/thumb/Music/apt/256x256bb.jpg")
  expect_equal(ww_media_from_itunes('{"resultCount":0,"results":[]}', "x", "y")$preview, "")
})

test_that("JPEG sizes are read from the file", {
  expect_equal(ww_jpeg_size(readBin(fx("cover300.jpg"), "raw", 1e5)), c(300, 300))
  expect_true(all(is.na(ww_jpeg_size(charToRaw("not a jpeg")))))
})

test_that("covers and previews are fetched, made small, stored and served", {
  sids <- c(a = "2plbrEY59IikOBgBGLjaoe", b = "5vNRhkKd0yEAg8suGBpjeY", c = "6dOtVTDdiauQNBQEDOtlAB")
  web <- fake_web(stats::setNames(c("embed-with-everything.html", "embed-without.html", "embed-without.html"), sids))
  file.remove(file.path(sub("^file://", "", web$embed), sids[["c"]]))        # one song the web does not know at all
  dir <- tempfile("ww-media-")
  m <- ww_media_fetch(unname(sids), c("Die With A Smile", "APT.", "Birds of a Feather"), c("Lady Gaga, Bruno Mars", "ROS\u00c9, Bruno Mars", "Billie Eilish"),
                      dir = dir, pause = 0, endpoints = web, quiet = TRUE)
  a <- m[m$sid == sids[["a"]], ]; b <- m[m$sid == sids[["b"]], ]
  expect_equal(a$cover_source, "spotify"); expect_equal(a$preview_source, "spotify")
  expect_equal(b$cover_source, "spotify-oembed"); expect_equal(b$preview_source, "itunes")   # oEmbed for the cover, iTunes for the preview
  expect_true(file.exists(file.path(dir, "covers", paste0(sids[["a"]], ".jpg"))))
  resizer <- requireNamespace("jpeg", quietly = TRUE) || requireNamespace("magick", quietly = TRUE) || any(nzchar(Sys.which(c("magick", "convert", "sips"))))
  if (resizer) expect_equal(a$size, 256L) else expect_equal(a$size, 300L)
  cc <- m[m$sid == sids[["c"]], ]                                            # no embed page: oEmbed still has a cover,
  expect_equal(c(cc$cover_source, cc$preview), c("spotify-oembed", ""))     # iTunes has no "Birds of a Feather"
  # a song nobody knows leaves no row
  web3 <- web; web3$embed <- "file:///nowhere/"; web3$oembed <- "file:///nowhere/oembed"; web3$itunes <- "file:///nowhere/itunes"
  m3 <- ww_media_fetch("0FIDCNYYjNvPVimz5icugS", "Timeless", "The Weeknd", dir = dir, pause = 0, endpoints = web3, quiet = TRUE)
  expect_false("0FIDCNYYjNvPVimz5icugS" %in% m3$sid)
  # stored songs are not fetched again
  web2 <- web; web2$embed <- "file:///nowhere/"
  m2 <- ww_media_fetch(unname(sids[c("a", "b")]), c("x", "y"), c("x", "y"), dir = dir, pause = 0, endpoints = web2, quiet = TRUE)
  expect_identical(m2$fetched[match(sids[c("a", "b")], m2$sid)], m$fetched[match(sids[c("a", "b")], m$sid)])
  # what the page gets
  withr::local_options(WorldWrapped.media = dir)
  sh <- ww_media_payload("shiny")
  expect_match(sh$covers[[sids[["a"]]]], paste0("^ww-media/covers/", sids[["a"]], "\\.jpg\\?v="))
  expect_match(sh$previews[[sids[["b"]]]], "itunes")
  ht <- ww_media_payload("html", embed = sids[["a"]])
  expect_match(ht$covers[[sids[["a"]]]], "^data:image/jpeg;base64,/9j/")      # embedded in the HTML file
  expect_match(ht$covers[[sids[["b"]]]], "^https://")                           # linked
})

test_that("the page wants every song it can show, best known first", {
  b <- sample_bundle()
  w <- ww_media_wanted(b)
  expect_setequal(w, b$data$all$tracks$sid)
  expect_equal(w[1], b$data$all$tracks$sid[1])
})

test_that("the page carries the media, the player and the sound switches", {
  b <- sample_bundle()
  dir <- tempfile("ww-media-"); dir.create(file.path(dir, "covers"), recursive = TRUE)
  sid <- b$data$all$tracks$sid[1]
  file.copy(fx("cover300.jpg"), file.path(dir, "covers", paste0(sid, ".jpg")))
  utils::write.csv(data.frame(sid = sid, cover = paste0(sid, ".jpg"), cover_url = "", cover_source = "spotify",
                              preview = "https://p.scdn.co/mp3-preview/x", preview_source = "spotify", size = 300, fetched = "2026-11-15"),
                   file.path(dir, "media.csv"), row.names = FALSE)
  withr::local_options(WorldWrapped.media = dir)
  js <- page_json(as.character(ww_page(b, "html")))
  expect_match(js$media$covers[[sid]], "^data:image/jpeg;base64,")
  expect_equal(js$media$previews[[sid]], "https://p.scdn.co/mp3-preview/x")
  html <- as.character(ww_page(b, "html"))
  expect_match(html, 'data-action="sound-toggle"', fixed = TRUE)
  expect_match(html, 'data-player-bar=""', fixed = TRUE)
  expect_match(html, sprintf('class="ww-slide"[^>]*data-sid="%s"', sid))   # the anthem card plays its song
  expect_match(html, sprintf('data-sid="%s"', sid))                          # covers drawn in R carry their song
  # Shiny: the visitor's own songs, looked up and stored (offline here: nothing to fetch, nothing breaks)
  h <- ww_handlers(b)
  r <- ww_reply(h, list(id = "m", kind = "media", ids = list(sid, "not-an-id"), names = list("x", "y"), artists = list("x", "y"), fetch = FALSE))
  expect_true(r$ok)
  expect_match(r$data$covers[[sid]], "^ww-media/covers/")
  expect_equal(r$data$missing, 0)
})
