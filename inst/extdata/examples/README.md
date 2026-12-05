# Templates for the Explore chapter

Shapes of data the Explore chapter reads (values here are illustrative or made up):

- `template_worldwide.csv`: a date column and one or more number columns. Compared with the average of
  the markets you pick.
- `template_by_market.csv`: a date column, a `market` column (ISO codes such as BR or names such as
  Brazil) and number columns. Each market is compared with its own chart, and the "Across markets"
  analysis becomes available (it needs at least 5 markets).
- `spotify_streaming_history.json`: Spotify's account-data export (`StreamingHistory_music_*.json`:
  `endTime`, `artistName`, `trackName`, `msPlayed`).
- `spotify_extended_history.json`: Spotify's extended streaming history (`Streaming_History_Audio_*.json`:
  `ts`, `ms_played`, `conn_country`, booleans, nulls, and the personal fields the checks leave out).
- `spotify_recently_played.json`: the Web API's recently played tracks (`items[].played_at`, nested
  `track` and `album` objects, lists of artists).

The three JSON files are synthetic (made by `data-raw/examples.R`): the field names and shapes are
Spotify's, the plays are not anyone's.

Dates can also be `2024-07-01T14:30+02:00`, `2024/07/01`, `01/07/2024` or Unix seconds. Files must be
UTF-8: CSV, TSV or TXT up to 5 MB, JSON (also JSON Lines) up to 30 MB, and at most 200,000 rows. Files
with code, HTML, spreadsheet formulas (CSV), invalid or hostile JSON, or binary content are refused (see
`R/eda.R`).
