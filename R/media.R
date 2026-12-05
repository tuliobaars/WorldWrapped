# Media: album covers and 30-second previews, retrieved once and stored, since the charts do not change.
#
#   where    the media folder (ww_media_dir()): option WorldWrapped.media, env WORLDWRAPPED_MEDIA, else
#            data-raw/media in the source tree (next to the chart file), else the user data directory
#            (tools::R_user_dir("WorldWrapped", "data")). It holds covers/<spotify id>.jpg (256 x 256
#            when a resizer is available) and media.csv (one row per song: cover, preview, sources).
#   what     for each song (its Spotify id): Spotify's own embed page, which carries the cover and the
#            30-second preview address; else Spotify's oEmbed answer (cover only); for the preview,
#            else the iTunes Search API (matched by title and artist). Covers are downloaded and made
#            small; previews are kept as addresses (the audio streams from the provider when played).
#   which    ww_media_wanted(): every song the page can show (story cards, top songs of every period,
#            climbers, every country's top songs), most charted first. In the Shiny app, songs from a
#            visitor's own history are fetched on request and added to the same folder.
#   served   Shiny: covers from the folder (a resource path), previews by address. The HTML file
#            embeds the covers of the best-known songs (data URIs) and links the others.
# Function definitions only.

WW_MEDIA_ENDPOINTS <- list(
  embed = "https://open.spotify.com/embed/track/",
  oembed = "https://open.spotify.com/oembed",
  itunes = "https://itunes.apple.com/search",
  rewrite = character()          # image address prefixes to replace (tests, mirrors): c("https://..." = "file:///...")
)

ww_media_rewrite <- function(url, rewrite) {
  for (k in names(rewrite)) if (startsWith(url, k)) return(paste0(rewrite[[k]], substring(url, nchar(k) + 1L)))
  url
}

ww_media_dir <- function() {
  d <- ww_setting("WorldWrapped.media", "WORLDWRAPPED_MEDIA")
  if (nzchar(d)) return(d)
  if (dir.exists("data-raw") && file.exists("DESCRIPTION") &&
      identical(tryCatch(unname(read.dcf("DESCRIPTION", "Package")[1, 1]), error = function(e) ""), "WorldWrapped")) {
    return(file.path("data-raw", "media"))
  }
  file.path(tools::R_user_dir("WorldWrapped", "data"), "media")
}

ww_media_index_file <- function(dir = ww_media_dir()) file.path(dir, "media.csv")

ww_media_empty <- function() {
  data.frame(sid = character(), cover = character(), cover_url = character(), cover_source = character(),
             preview = character(), preview_source = character(), size = integer(), fetched = character(),
             stringsAsFactors = FALSE)
}

#' The stored album covers and previews
#'
#' @param dir The media folder (see [ww_media_fetch()]).
#' @return A data frame, one row per song: `sid` (Spotify id), `cover` (file name in `covers/`, or
#'   empty), `cover_url` (the original address), `preview` (the 30-second preview address, or empty),
#'   their sources, the cover's size in pixels and when it was fetched.
#' @examples
#' ww_media(tempfile())   # an empty folder: no media yet
#' @export
ww_media <- function(dir = ww_media_dir()) {
  f <- ww_media_index_file(dir)
  if (!file.exists(f)) return(ww_media_empty())
  m <- utils::read.csv(f, stringsAsFactors = FALSE, colClasses = "character", na.strings = character())
  for (k in setdiff(names(ww_media_empty()), names(m))) m[[k]] <- ""
  m$size <- suppressWarnings(as.integer(m$size))
  m <- m[grepl("^[0-9A-Za-z]{22}$", m$sid), names(ww_media_empty())]
  m[!duplicated(m$sid, fromLast = TRUE), ]
}

ww_media_save <- function(m, dir) {
  dir.create(dir, showWarnings = FALSE, recursive = TRUE)
  m <- m[order(m$sid), ]
  tmp <- tempfile(tmpdir = dir, fileext = ".csv")
  utils::write.csv(m, tmp, row.names = FALSE)
  file.rename(tmp, ww_media_index_file(dir))
}

# The songs the page can show, as Spotify ids, most charted first.
ww_media_wanted <- function(bundle, top = 150L) {
  ids <- character()
  add <- function(x) ids <<- c(ids, x[!is.na(x) & grepl("^[0-9A-Za-z]{22}$", x)])
  all <- bundle$data$all$tracks
  for (pid in names(bundle$data)) {
    p <- bundle$data[[pid]]
    tr <- p$tracks
    add(tr$sid[seq_len(min(top, nrow(tr)))])
    add(tr$sid[match(p$momentum$id, tr$id)])
    add(tr$sid[match(unlist(lapply(p$facts, function(f) if (is.numeric(f$id)) f$id)), tr$id)])
    tc <- p$track_charts
    if (!is.null(tc) && nrow(tc)) {                      # every country's top 15 songs
      tc <- tc[order(tc$country, -tc$points), ]
      tc <- tc[stats::ave(tc$points, tc$country, FUN = seq_along) <= 15, ]
      add(tr$sid[match(tc$id, tr$id)])
    }
  }
  ids <- unique(ids)
  pts <- all$points[match(ids, all$sid)]
  ids[order(-ifelse(is.na(pts), 0, pts))]
}

# ---- retrieving ---------------------------------------------------------------------------------------

ww_media_bytes <- function(url, timeout = 20) {
  if (startsWith(url, "file://")) {
    f <- sub("[?].*$", "", sub("^file://", "", url))
    if (!file.exists(f)) stop("not found: ", url, call. = FALSE)
    return(readBin(f, "raw", file.size(f)))
  }
  if (!requireNamespace("curl", quietly = TRUE)) stop("fetching media needs the 'curl' package", call. = FALSE)
  h <- curl::new_handle(timeout = timeout, connecttimeout = 10, followlocation = TRUE,
                        useragent = paste0("WorldWrapped/", WW_VERSION, " (media; R)"))
  r <- curl::curl_fetch_memory(url, handle = h)
  if (r$status_code == 429) stop("rate limited (HTTP 429)", call. = FALSE)
  if (r$status_code >= 400) stop(sprintf("HTTP %d", r$status_code), call. = FALSE)
  r$content
}

# What Spotify's embed page says about a track: its cover (300 x 300) and its preview address.
ww_media_from_embed <- function(html) {
  html <- gsub("\\u002F", "/", html, fixed = TRUE)
  pv <- regmatches(html, regexpr("https://p\\.scdn\\.co/mp3-preview/[0-9A-Za-z]+(\\?[^\"'\\\\\\s<>]*)?", html, perl = TRUE))
  cv <- regmatches(html, regexpr("https://(i\\.scdn\\.co|image-cdn-[a-z0-9]+\\.spotifycdn\\.com)/image/ab67616d00001e02[0-9a-f]+", html, perl = TRUE))
  if (!length(cv)) cv <- regmatches(html, regexpr("https://(i\\.scdn\\.co|image-cdn-[a-z0-9]+\\.spotifycdn\\.com)/image/ab67616d[0-9a-f]+", html, perl = TRUE))
  list(preview = if (length(pv)) pv else "", cover = if (length(cv)) cv else "")
}

# The iTunes Search API's best match for a title and an artist: a preview and a 256 x 256 cover.
ww_media_from_itunes <- function(json, name, artists) {
  j <- jsonlite::fromJSON(json, simplifyVector = TRUE)
  r <- j$results
  if (is.null(r) || !NROW(r)) return(list(preview = "", cover = ""))
  want_t <- ww_you_norm(name); want_a <- ww_you_norm(strsplit(artists, ", ", fixed = TRUE)[[1]][1])
  ok <- ww_you_norm(r$trackName %||% "") == want_t & grepl(want_a, ww_you_norm(r$artistName %||% ""), fixed = TRUE)
  if (!any(ok)) return(list(preview = "", cover = ""))
  k <- which(ok)[1]
  art <- r$artworkUrl100[k] %||% ""
  list(preview = r$previewUrl[k] %||% "", cover = if (nzchar(art %||% "")) sub("100x100bb", "256x256bb", art, fixed = TRUE) else "")
}

# JPEG size from its bytes (the SOF marker), or NA.
ww_jpeg_size <- function(raw) {
  n <- length(raw); i <- 3L
  if (n < 4 || raw[1] != as.raw(0xFF) || raw[2] != as.raw(0xD8)) return(c(NA_integer_, NA_integer_))
  b <- as.integer(raw)
  while (i + 8 <= n) {
    if (b[i] != 0xFF) { i <- i + 1L; next }
    m <- b[i + 1]
    if (m %in% c(0xC0:0xC3, 0xC5:0xC7, 0xC9:0xCB, 0xCD:0xCF)) return(c(b[i + 7] * 256 + b[i + 8], b[i + 5] * 256 + b[i + 6]))
    len <- b[i + 2] * 256 + b[i + 3]
    i <- i + 2L + len
  }
  c(NA_integer_, NA_integer_)
}

# Make a cover small: the 'jpeg' or 'magick' package if installed, else the ImageMagick or macOS sips
# command; without any of them the original (300 x 300 from Spotify) is kept.
ww_media_resize <- function(src, dest, size = 256L) {
  ok <- FALSE
  if (!ok && requireNamespace("jpeg", quietly = TRUE)) {
    ok <- isTRUE(tryCatch({
      img <- jpeg::readJPEG(src)
      h <- dim(img)[1]; w <- dim(img)[2]
      if (length(dim(img)) == 2) img <- array(img, c(h, w, 1))
      yi <- (seq_len(size) - 0.5) * h / size + 0.5; xi <- (seq_len(size) - 0.5) * w / size + 0.5
      y0 <- pmin(pmax(floor(yi), 1), h); y1 <- pmin(y0 + 1, h); fy <- pmin(pmax(yi - y0, 0), 1)
      x0 <- pmin(pmax(floor(xi), 1), w); x1 <- pmin(x0 + 1, w); fx <- pmin(pmax(xi - x0, 0), 1)
      out <- array(0, c(size, size, dim(img)[3]))
      for (ch in seq_len(dim(img)[3])) {
        m <- img[, , ch]
        top <- m[y0, x0] * outer(1 - fy, 1 - fx) + m[y0, x1] * outer(1 - fy, fx)
        bot <- m[y1, x0] * outer(fy, 1 - fx) + m[y1, x1] * outer(fy, fx)
        out[, , ch] <- top + bot
      }
      jpeg::writeJPEG(out, dest, quality = 0.82)
      TRUE
    }, error = function(e) FALSE))
  }
  if (!ok && requireNamespace("magick", quietly = TRUE)) {
    ok <- isTRUE(tryCatch({
      im <- magick::image_scale(magick::image_read(src), sprintf("%dx%d!", size, size))
      magick::image_write(im, dest, format = "jpeg", quality = 82)
      TRUE
    }, error = function(e) FALSE))
  }
  if (!ok) {
    cli <- Sys.which(c("magick", "convert", "sips"))
    cli <- cli[nzchar(cli)]
    if (length(cli)) {
      tool <- names(cli)[1]
      args <- if (tool == "sips") c("-s", "format", "jpeg", "-z", size, size, shQuote(src), "--out", shQuote(dest))
              else c(shQuote(src), "-resize", sprintf("%dx%d!", size, size), "-quality", "82", "-strip", shQuote(dest))
      ok <- identical(suppressWarnings(system2(cli[[1]], args, stdout = FALSE, stderr = FALSE)), 0L) && file.exists(dest)
    }
  }
  if (!ok) ok <- file.copy(src, dest, overwrite = TRUE)
  ok
}

#' Retrieve album covers and previews, and store them
#'
#' For each song (its Spotify id), reads Spotify's embed page for the cover and the 30-second preview
#' address; when the page does not have them, Spotify's oEmbed answer for the cover and the iTunes
#' Search API (matched by title and artist) for the preview. Covers are downloaded, made 256 x 256
#' when a resizer is available (the 'jpeg' or 'magick' package, or the ImageMagick or macOS `sips`
#' command) and kept in `covers/`; previews are kept as addresses. Songs already stored are skipped, so
#' the function can be stopped and run again. Needs the 'curl' package and a network connection.
#'
#' @param ids Spotify ids of the songs; by default every song the page can show
#'   (`ww_media_wanted(ww_load_bundle())`).
#' @param names,artists Titles and artists of the songs (for the iTunes fallback), the same length
#'   as `ids`; looked up in the bundle when missing.
#' @param dir The media folder.
#' @param size Cover size in pixels.
#' @param refresh Fetch again songs that are already stored?
#' @param pause Seconds between two songs.
#' @param endpoints The addresses used (tests point them at local files).
#' @param quiet Suppress progress messages?
#' @return The media table ([ww_media()]), invisibly.
#' @examples
#' \dontrun{
#' ww_media_fetch()        # every song the page shows (a few thousand: about half an hour, once)
#' }
#' @export
ww_media_fetch <- function(ids = NULL, names = NULL, artists = NULL, dir = ww_media_dir(), size = 256L, refresh = FALSE,
                           pause = 0.15, endpoints = WW_MEDIA_ENDPOINTS, quiet = FALSE) {
  bundle <- NULL
  if (is.null(ids) || is.null(names)) bundle <- ww_load_bundle(progress = !quiet)
  if (is.null(ids)) ids <- ww_media_wanted(bundle)
  ids <- unique(ids[grepl("^[0-9A-Za-z]{22}$", ids)])
  if (is.null(names)) {
    tr <- bundle$data$all$tracks
    i <- match(ids, tr$sid)
    names <- ifelse(is.na(i), "", tr$name[i]); artists <- ifelse(is.na(i), "", tr$artists[i])
  }
  m <- ww_media(dir)
  todo <- if (refresh) seq_along(ids) else which(!ids %in% m$sid[nzchar(m$cover) | nzchar(m$preview)])
  dir.create(file.path(dir, "covers"), showWarnings = FALSE, recursive = TRUE)
  if (!quiet) message(sprintf("WorldWrapped media: %d of %d songs to fetch into %s", length(todo), length(ids), dir))
  failures <- 0L
  for (k in seq_along(todo)) {
    j <- todo[k]; sid <- ids[j]
    got <- tryCatch({
      e <- tryCatch(ww_media_from_embed(rawToChar(ww_media_bytes(paste0(endpoints$embed, sid)))),
                    error = function(err) list(preview = "", cover = "", error = conditionMessage(err)))
      cover_url <- e$cover; cover_src <- if (nzchar(cover_url)) "spotify" else ""
      preview <- e$preview; preview_src <- if (nzchar(preview)) "spotify" else ""
      if (!nzchar(cover_url)) {
        oe <- tryCatch(jsonlite::fromJSON(rawToChar(ww_media_bytes(ww_news_url(endpoints$oembed, list(url = paste0("https://open.spotify.com/track/", sid)))))),
                       error = function(err) NULL)
        if (!is.null(oe$thumbnail_url)) { cover_url <- oe$thumbnail_url; cover_src <- "spotify-oembed" }
      }
      if ((!nzchar(preview) || !nzchar(cover_url)) && nzchar(names[j] %||% "")) {
        it <- tryCatch(ww_media_from_itunes(rawToChar(ww_media_bytes(ww_news_url(endpoints$itunes, list(
          term = paste(names[j], strsplit(artists[j], ", ", fixed = TRUE)[[1]][1]), entity = "song", limit = 5)))), names[j], artists[j]),
          error = function(err) list(preview = "", cover = ""))
        if (!nzchar(preview) && nzchar(it$preview)) { preview <- it$preview; preview_src <- "itunes" }
        if (!nzchar(cover_url) && nzchar(it$cover)) { cover_url <- it$cover; cover_src <- "itunes" }
      }
      file <- ""; px <- NA_integer_
      if (nzchar(cover_url)) {
        tmp <- tempfile(fileext = ".jpg")
        writeBin(ww_media_bytes(ww_media_rewrite(cover_url, endpoints$rewrite %||% character())), tmp)
        dest <- file.path(dir, "covers", paste0(sid, ".jpg"))
        if (ww_media_resize(tmp, dest, size)) { file <- paste0(sid, ".jpg"); px <- ww_jpeg_size(readBin(dest, "raw", file.size(dest)))[1] }
        unlink(tmp)
      }
      data.frame(sid = sid, cover = file, cover_url = cover_url, cover_source = cover_src, preview = preview,
                 preview_source = preview_src, size = px, fetched = format(Sys.time(), "%Y-%m-%d"), stringsAsFactors = FALSE)
    }, error = function(err) { failures <<- failures + 1L; NULL })
    if (!is.null(got) && (nzchar(got$cover) || nzchar(got$preview))) m <- rbind(m[m$sid != sid, ], got)
    if (k %% 25 == 0 || k == length(todo)) {
      ww_media_save(m, dir)
      if (!quiet) message(sprintf("WorldWrapped media: %d of %d (%d covers, %d previews)", k, length(todo),
                                  sum(nzchar(m$cover)), sum(nzchar(m$preview))))
    }
    if (failures >= 10 && failures == k) { if (!quiet) message("WorldWrapped media: ten failures in a row, stopping (offline?)"); break }
    if (pause > 0 && k < length(todo)) Sys.sleep(pause)
  }
  ww_media_save(m, dir)
  invisible(m)
}

# ---- serving ------------------------------------------------------------------------------------------

# What the front end gets: for each stored song, its cover (an address or, in the HTML file, the image
# itself for the best-known songs) and its preview address.
ww_media_payload <- function(mode = c("shiny", "html"), dir = ww_media_dir(), embed = NULL) {
  mode <- match.arg(mode)
  m <- ww_media(dir)
  if (!nrow(m)) return(list(covers = list(), previews = list(), n = 0L))
  has <- nzchar(m$cover) & file.exists(file.path(dir, "covers", m$cover))
  covers <- if (mode == "shiny") {
    stats::setNames(as.list(ifelse(has, paste0("ww-media/covers/", m$cover, "?v=", m$fetched), m$cover_url)), m$sid)
  } else {
    emb <- has & m$sid %in% (embed %||% character())
    src <- ifelse(nzchar(m$cover_url), m$cover_url, "")
    src[emb] <- vapply(file.path(dir, "covers", m$cover[emb]), function(f) {
      paste0("data:image/jpeg;base64,", ww_b64(readBin(f, "raw", file.size(f))))
    }, "")
    stats::setNames(as.list(src), m$sid)
  }
  covers <- covers[nzchar(unlist(covers))]
  previews <- m$preview[nzchar(m$preview)]
  list(covers = covers, previews = stats::setNames(as.list(previews), m$sid[nzchar(m$preview)]), n = nrow(m))
}

ww_media_key <- function(dir = ww_media_dir()) ww_fingerprint(ww_media_index_file(dir))
