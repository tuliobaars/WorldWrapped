# Data layer: read the chart file, clean it, and describe the countries.
# Function definitions only (safe for Shiny's R/ auto-loading).

# ---- reference tables (domain constants) ----------------------------------------------------

# ISO-2 code -> country name and region. Unknown codes fall back to the code and "Other".
WW_MARKETS <- data.frame(
  code = c(
    "AE", "AR", "AT", "AU", "BE", "BG", "BO", "BR", "BY", "CA", "CH", "CL", "CO", "CR", "CZ", "DE",
    "DK", "DO", "EC", "EE", "EG", "ES", "FI", "FR", "GB", "GR", "GT", "HK", "HN", "HU", "ID", "IE",
    "IL", "IN", "IS", "IT", "JP", "KR", "KZ", "LT", "LU", "LV", "MA", "MX", "MY", "NG", "NI", "NL",
    "NO", "NZ", "PA", "PE", "PH", "PK", "PL", "PT", "PY", "RO", "SA", "SE", "SG", "SK", "SV", "TH",
    "TR", "TW", "UA", "US", "UY", "VE", "VN", "ZA"
  ),
  name = c(
    "United Arab Emirates", "Argentina", "Austria", "Australia", "Belgium", "Bulgaria", "Bolivia",
    "Brazil", "Belarus", "Canada", "Switzerland", "Chile", "Colombia", "Costa Rica", "Czechia",
    "Germany", "Denmark", "Dominican Republic", "Ecuador", "Estonia", "Egypt", "Spain", "Finland",
    "France", "United Kingdom", "Greece", "Guatemala", "Hong Kong", "Honduras", "Hungary",
    "Indonesia", "Ireland", "Israel", "India", "Iceland", "Italy", "Japan", "South Korea",
    "Kazakhstan", "Lithuania", "Luxembourg", "Latvia", "Morocco", "Mexico", "Malaysia", "Nigeria",
    "Nicaragua", "Netherlands", "Norway", "New Zealand", "Panama", "Peru", "Philippines", "Pakistan",
    "Poland", "Portugal", "Paraguay", "Romania", "Saudi Arabia", "Sweden", "Singapore", "Slovakia",
    "El Salvador", "Thailand", "Turkey", "Taiwan", "Ukraine", "United States", "Uruguay",
    "Venezuela", "Vietnam", "South Africa"
  ),
  region = c(
    "Middle East & Africa", "Latin America", "Europe", "Asia-Pacific", "Europe", "Europe",
    "Latin America", "Latin America", "Europe", "North America", "Europe", "Latin America",
    "Latin America", "Latin America", "Europe", "Europe", "Europe", "Latin America", "Latin America",
    "Europe", "Middle East & Africa", "Europe", "Europe", "Europe", "Europe", "Europe",
    "Latin America", "Asia-Pacific", "Latin America", "Europe", "Asia-Pacific", "Europe",
    "Middle East & Africa", "Asia-Pacific", "Europe", "Europe", "Asia-Pacific", "Asia-Pacific",
    "Asia-Pacific", "Europe", "Europe", "Europe", "Middle East & Africa", "Latin America",
    "Asia-Pacific", "Middle East & Africa", "Latin America", "Europe", "Europe", "Asia-Pacific",
    "Latin America", "Latin America", "Asia-Pacific", "Asia-Pacific", "Europe", "Europe",
    "Latin America", "Europe", "Middle East & Africa", "Europe", "Asia-Pacific", "Europe",
    "Latin America", "Asia-Pacific", "Europe", "Asia-Pacific", "Europe", "North America",
    "Latin America", "Latin America", "Asia-Pacific", "Middle East & Africa"
  ),
  stringsAsFactors = FALSE
)

WW_REGIONS <- c("Europe", "Latin America", "North America", "Asia-Pacific", "Middle East & Africa", "Other")

# Spotify's worldwide Top 50 has an empty country code in the source; it gets this reserved code.
WW_GLOBAL <- "GLOBAL"

# Artist names that contain a comma, protected before collaborations are split on ", ".
WW_COMMA_ARTISTS <- c("Tyler, The Creator", "Earth, Wind & Fire", "Crosby, Stills, Nash & Young",
                      "Emerson, Lake & Palmer", "Blood, Sweat & Tears")

# Columns the app reads. Parquet is columnar, so only these are read from disk.
WW_COLUMNS <- c(
  "country", "date", "snapshot_date", "spotify_id", "name", "artists", "album_name", "album_cover_url",
  "album_release_date", "daily_rank", "popularity", "is_explicit", "duration_ms", "key", "mode",
  "danceability", "energy", "valence", "acousticness", "speechiness", "instrumentalness",
  "liveness", "tempo"
)

WW_FEATURES <- c("danceability", "energy", "valence", "acousticness", "speechiness", "instrumentalness", "liveness")

# Flag emoji from an ISO-2 code ("BR" -> flag). Anything else comes back unchanged.
country_flag <- function(code) {
  vapply(as.character(code), function(cc) {
    if (is.na(cc)) return("")
    if (identical(cc, WW_GLOBAL)) return("\U0001F310")
    if (!grepl("^[A-Z]{2}$", cc)) return(cc)
    intToUtf8(127397 + utf8ToInt(cc))
  }, character(1), USE.NAMES = FALSE)
}

market_info <- function(codes) {
  codes <- as.character(codes)
  i <- match(codes, WW_MARKETS$code)
  data.frame(
    code = codes,
    name = ifelse(codes == WW_GLOBAL, "Global Top 50", ifelse(is.na(i), codes, WW_MARKETS$name[i])),
    region = ifelse(codes == WW_GLOBAL, "Global", ifelse(is.na(i), "Other", WW_MARKETS$region[i])),
    flag = country_flag(codes),
    stringsAsFactors = FALSE
  )
}

# ---- reading ----------------------------------------------------------------------------------

#' Read a chart file
#'
#' Reads the daily charts (one row per market, day and rank) from a parquet file (with the 'arrow'
#' package), a CSV file or an RDS file, keeping the columns WorldWrapped uses.
#'
#' @param path Path of the chart file (`.parquet`, `.csv` or `.rds`).
#' @return A tibble of raw chart rows, to be cleaned by the bundle builder.
#' @examples
#' f <- tempfile(fileext = ".csv")
#' utils::write.csv(data.frame(name = "Song", artists = "Band", daily_rank = 1,
#'                             country = "BR", snapshot_date = "2024-01-01"), f, row.names = FALSE)
#' ww_read_charts(f)
#' @export
ww_read_charts <- function(path) {
  if (!file.exists(path)) stop("WorldWrapped: chart file not found: ", path, call. = FALSE)
  ext <- tolower(tools::file_ext(sub("\\.gz$", "", path)))
  if (ext == "parquet") {
    if (!requireNamespace("arrow", quietly = TRUE)) {
      stop("WorldWrapped: reading parquet needs the 'arrow' package (install.packages('arrow'))", call. = FALSE)
    }
    cols <- intersect(WW_COLUMNS, arrow::open_dataset(path)$schema$names)
    df <- arrow::read_parquet(path, col_select = dplyr::all_of(cols))
  } else if (ext == "csv") {
    df <- utils::read.csv(path, stringsAsFactors = FALSE, na.strings = "NA", encoding = "UTF-8")
  } else if (ext == "rds") {
    df <- readRDS(path)
  } else {
    stop("WorldWrapped: unsupported chart file type: ", ext, call. = FALSE)
  }
  tibble::as_tibble(df[, intersect(WW_COLUMNS, names(df)), drop = FALSE])
}

# Apply a string function to the distinct values only, then map back (charts repeat a few
# thousand strings millions of times, so this is many times faster than working row by row).
by_unique <- function(x, f) {
  u <- unique(x)
  f(u)[match(x, u)]
}

# Clean and type the raw chart rows. The result has one row per chart entry (country x day x rank).
ww_prepare <- function(raw) {
  df <- raw
  if (!"date" %in% names(df) && "snapshot_date" %in% names(df)) names(df)[names(df) == "snapshot_date"] <- "date"
  optional <- list(spotify_id = NA_character_, album_name = NA_character_, album_cover_url = NA_character_, album_release_date = NA_character_,
                   is_explicit = NA, duration_ms = NA_real_, key = NA_integer_, mode = NA_integer_,
                   instrumentalness = NA_real_, liveness = NA_real_, speechiness = NA_real_, acousticness = NA_real_)
  for (col in names(optional)) if (!col %in% names(df)) df[[col]] <- optional[[col]]

  clamp01 <- function(x) {
    x <- as.numeric(x)
    if (any(x < 0 | x > 1, na.rm = TRUE)) x <- pmin(pmax(x, 0), 1)
    x
  }
  to_date <- function(u) if (inherits(u, "Date")) u else as.Date(as.character(u))
  to_code <- function(u) {
    u <- toupper(trimws(as.character(u)))
    ifelse(is.na(u) | u == "", WW_GLOBAL, u)
  }
  to_flag <- function(u) if (is.logical(u)) u else toupper(trimws(as.character(u))) %in% c("TRUE", "T", "1", "YES")
  to_year <- function(u) {
    y <- suppressWarnings(as.integer(substr(as.character(u), 1, 4)))
    y[!is.na(y) & y < 1920] <- NA_integer_  # placeholder release dates (1900-01-01)
    y
  }

  df$date <- by_unique(df$date, to_date)
  df$country <- by_unique(df$country, to_code)
  df$name <- by_unique(df$name, trimws)
  df$artists <- by_unique(df$artists, trimws)
  df$is_explicit <- by_unique(df$is_explicit, to_flag)
  df$release_year <- by_unique(df$album_release_date, to_year)
  df$daily_rank <- as.integer(df$daily_rank)
  df$popularity <- as.numeric(df$popularity)
  df$duration_ms <- as.numeric(df$duration_ms)
  for (f in WW_FEATURES) df[[f]] <- clamp01(df[[f]])
  df$tempo <- as.numeric(df$tempo)
  df$tempo[!is.na(df$tempo) & df$tempo <= 0] <- NA_real_

  keep <- !is.na(df$date) & !is.na(df$name) & !is.na(df$daily_rank)
  if (!all(keep)) df <- df[keep, ]
  tibble::as_tibble(df)
}

# A small synthetic chart set for UI work when no data file is present (clearly labelled in the UI).
ww_sample_charts <- function(seed = 42) {
  set.seed(seed)
  countries <- c("", "US", "BR", "GB", "JP", "DE", "FR", "KR", "MX", "AU", "IN")
  tracks <- data.frame(
    name = c("Die With A Smile", "APT.", "Birds of a Feather", "Espresso", "DtMF", "Timeless", "Luther", "Gata Only"),
    spotify_id = c("2plbrEY59IikOBgBGLjaoe", "5vNRhkKd0yEAg8suGBpjeY", "6dOtVTDdiauQNBQEDOtlAB", "2qSkIjg1o9h3YT9RAgYN75",
                   "3sK8wGT43QFpWrvNQsrQya", "0FIDCNYYjNvPVimz5icugS", "2CGNAOSuO1MEFCbBRgUzjd", "6XjDF6nds4DE2BBbagZol6"),
    artists = c("Lady Gaga, Bruno Mars", "ROSE, Bruno Mars", "Billie Eilish", "Sabrina Carpenter", "Bad Bunny",
                "The Weeknd, Playboi Carti", "Kendrick Lamar, SZA", "FloyyMenor, Cris Mj"),
    album_name = c("Single", "rosie", "HIT ME HARD AND SOFT", "Short n Sweet", "DeBI TiRAR MaS FOToS",
                   "Hurry Up Tomorrow", "GNX", "El Comienzo"),
    album_release_date = c("2024-08-16", "2024-10-18", "2024-05-17", "2024-04-11", "2025-01-05", "2024-09-27", "2024-11-22", "2023-02-02"),
    is_explicit = c(FALSE, FALSE, FALSE, TRUE, TRUE, TRUE, TRUE, TRUE),
    duration_ms = round(stats::runif(8, 150000, 250000)), key = sample(0:11, 8, TRUE), mode = sample(0:1, 8, TRUE),
    danceability = stats::runif(8, 0.55, 0.90), energy = stats::runif(8, 0.50, 0.92), valence = stats::runif(8, 0.30, 0.85),
    acousticness = stats::runif(8, 0.05, 0.45), speechiness = stats::runif(8, 0.03, 0.25), instrumentalness = stats::runif(8, 0, 0.15),
    liveness = stats::runif(8, 0.05, 0.3), tempo = stats::runif(8, 95, 145), stringsAsFactors = FALSE
  )
  grid <- expand.grid(country = countries, date = seq(as.Date("2024-11-01"), as.Date("2025-02-28"), by = "day"),
                      track_idx = seq_len(nrow(tracks)), stringsAsFactors = FALSE)
  out <- cbind(grid, tracks[grid$track_idx, ]) |>
    dplyr::group_by(country, date) |>
    dplyr::mutate(daily_rank = sample(dplyr::n())) |>
    dplyr::ungroup() |>
    dplyr::mutate(popularity = sample(60:99, dplyr::n(), replace = TRUE)) |>
    dplyr::select(-track_idx)
  tibble::as_tibble(out)
}
