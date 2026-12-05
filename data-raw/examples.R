# Builds the JSON templates in inst/extdata/examples/: three synthetic listening histories in the
# shapes Spotify hands out (the values are made up; the field names and shapes are Spotify's).
#   spotify_streaming_history.json   account data export (StreamingHistory_music_0.json)
#   spotify_extended_history.json    extended streaming history (Streaming_History_Audio_*.json)
#   spotify_recently_played.json     Web API: GET /v1/me/player/recently-played
# Run from the package root: Rscript data-raw/examples.R
set.seed(2024)
out <- file.path("inst", "extdata", "examples")
songs <- data.frame(
  track = c("Espresso", "Birds of a Feather", "APT.", "Die With A Smile", "Timeless", "Luther", "DtMF", "Good Luck, Babe!"),
  artist = c("Sabrina Carpenter", "Billie Eilish", "ROS\u00c9", "Lady Gaga", "The Weeknd", "Kendrick Lamar", "Bad Bunny", "Chappell Roan"),
  album = c("Short n' Sweet", "HIT ME HARD AND SOFT", "rosie", "Die With A Smile", "Hurry Up Tomorrow", "GNX",
            "DeB\u00cd TiRAR M\u00c1S FOToS", "Good Luck, Babe!"),
  id = c("2qSkIjg1o9h3YT9RAgYN75", "6dOtVTDdiauQNBQEDOtlAB", "5vNRhkKd0yEAg8suGBpjeY", "2plbrEY59IikOBgBGLjaoe",
         "0FIDCNYYjNvPVimz5icugS", "2CGNAOSuO1MEFCbBRgUzjd", "3sK8wGT43QFpWrvNQsrQya", "0WbMK4wrZ1wFSty9F7FCgu"),
  ms = c(175459, 210373, 169917, 251667, 256000, 177598, 237240, 218423),
  stringsAsFactors = FALSE
)
days <- seq(as.Date("2024-09-01"), as.Date("2024-12-31"), by = "day")
plays <- do.call(rbind, lapply(days, function(d) {
  n <- rpois(1, if (format(d, "%u") %in% c("6", "7")) 14 else 9)
  if (!n) return(NULL)
  data.frame(day = d, secs = sort(sample(7 * 3600:(23 * 3600 + 59 * 60), n)), song = sample(nrow(songs), n, TRUE))
}))
plays$full <- stats::runif(nrow(plays)) > 0.25
plays$ms <- ifelse(plays$full, songs$ms[plays$song], round(stats::runif(nrow(plays), 4000, 60000)))
stamp <- function(d, s, fmt) format(as.POSIXct(as.numeric(as.POSIXct(format(d), tz = "UTC")) + s, origin = "1970-01-01", tz = "UTC"), fmt, tz = "UTC")
write_json <- function(x, file) {
  writeLines(jsonlite::toJSON(x, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null", digits = NA), file.path(out, file), useBytes = TRUE)
  message(sprintf("%s: %.0f kB", file, file.size(file.path(out, file)) / 1000))
}

# 1. account data: endTime is when the play ended (UTC, minutes)
hist <- lapply(seq_len(nrow(plays)), function(i) list(
  endTime = stamp(plays$day[i], plays$secs[i], "%Y-%m-%d %H:%M"), artistName = songs$artist[plays$song[i]],
  trackName = songs$track[plays$song[i]], msPlayed = plays$ms[i]))
write_json(hist, "spotify_streaming_history.json")

# 2. extended history: one market per play (a trip abroad in November), booleans and nulls, and the
#    personal fields Spotify includes (documentation addresses here), which the checks leave out
country <- ifelse(plays$day >= as.Date("2024-11-08") & plays$day <= as.Date("2024-11-20"), "PT", "BR")
ext <- lapply(seq_len(nrow(plays)), function(i) {
  s <- songs[plays$song[i], ]
  list(ts = stamp(plays$day[i], plays$secs[i], "%Y-%m-%dT%H:%M:%SZ"), username = "listener", platform = "android",
       ms_played = plays$ms[i], conn_country = country[i], ip_addr = sprintf("192.0.2.%d", 1 + i %% 200),
       master_metadata_track_name = s$track, master_metadata_album_artist_name = s$artist,
       master_metadata_album_album_name = s$album, spotify_track_uri = paste0("spotify:track:", s$id),
       episode_name = NULL, episode_show_name = NULL, spotify_episode_uri = NULL,
       reason_start = if (i %% 3 == 0) "clickrow" else "trackdone", reason_end = if (plays$full[i]) "trackdone" else "fwdbtn",
       shuffle = i %% 4 == 0, skipped = !plays$full[i], offline = FALSE, offline_timestamp = NULL, incognito_mode = FALSE)
})
write_json(ext, "spotify_extended_history.json")

# 3. Web API, recently played (at most 50 items; nested track and album objects, lists of artists)
last <- utils::tail(seq_len(nrow(plays)), 50)
items <- lapply(rev(last), function(i) {
  s <- songs[plays$song[i], ]
  list(track = list(
    album = list(album_type = "album", artists = list(list(name = s$artist, type = "artist")), name = s$album,
                 release_date = "2024-05-17", release_date_precision = "day", total_tracks = 12, type = "album",
                 images = list(list(height = 640, width = 640))),
    artists = list(list(name = s$artist, type = "artist")), disc_number = 1, duration_ms = s$ms, explicit = s$track %in% c("Luther", "DtMF"),
    id = s$id, is_local = FALSE, name = s$track, popularity = 80 + plays$song[i], track_number = 1, type = "track",
    uri = paste0("spotify:track:", s$id)),
    played_at = paste0(stamp(plays$day[i], plays$secs[i], "%Y-%m-%dT%H:%M:%S"), ".000Z"),
    context = if (i %% 2) list(type = "playlist", uri = "spotify:playlist:37i9dQZF1DXcBWIGoYBM5M") else NULL)
})
write_json(list(items = items, `next` = NULL, cursors = list(after = "1735600000000", before = "1735000000000"), limit = 50,
                href = "https://api.spotify.com/v1/me/player/recently-played?limit=50"), "spotify_recently_played.json")
