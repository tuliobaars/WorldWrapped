# You: bring your own Spotify listening (the extended streaming history or the account data, as JSON
# files or the zip Spotify sends) and see it against the world's charts: your numbers and habits, your
# sound against your country's charts and the world's, the countries whose charts share your taste, the
# songs you found before they charted, your mood over time against the charts (day by day inside the
# charts' period; the charts' averages for the same months outside it), and the news of your listening
# period. Shell here; inst/app/www/js/you.js draws it. Your files are read in the browser and never
# sent anywhere: in Shiny the server only sends the song catalogue and, on request, the news of a
# date range. Function definitions only.

mod_you_ui <- function(id = "you", bundle) {
  mk <- bundle$markets[bundle$markets$code != WW_GLOBAL, ]
  mk <- mk[order(mk$name), ]
  htmltools::tags$section(
    id = id, class = "ww-section ww-you", `aria-labelledby` = paste0(id, "-title"),
    htmltools::tags$div(
      class = "ww-wrap",
      lm_head("Your Wrapped", htmltools::tagList("Your listening, ", lm_grad("against the world.")),
              paste0("Add your own Spotify history, the extended one or the basic one, and see your numbers, your habits and ",
                     "your sound next to the charts of your country and of the world, and next to the news of your listening years."),
              id = paste0(id, "-title")),
      if (is.null(bundle$catalogue)) htmltools::tags$p(class = "ww-empty", "This build has no song catalogue.") else htmltools::tagList(
        htmltools::tags$div(
          class = "ww-ex-grid ww-you-grid",
          lm_card(
            class = "ww-you-input", kicker = "Step 1", title = "Your Spotify data",
            htmltools::tags$label(
              class = "ww-drop", `data-you-drop` = "",
              htmltools::tags$input(type = "file", multiple = NA, accept = ".json,.zip,application/json,application/zip",
                                    `data-you-file` = "", class = "ww-visually-hidden"),
              ww_icon("download", 22),
              htmltools::tags$b("Drop your Spotify files here, or the zip"),
              htmltools::tags$span("Streaming_History_Audio_*.json (extended) or StreamingHistory_music_*.json (account data); several files at once")
            ),
            htmltools::tags$div(
              class = "ww-ex-examples",
              htmltools::tags$p(class = "ww-label", "Or try it"),
              lm_btn("A made-up listening history (2022\u20132025)", "ghost", "sm", action = "you-example")
            ),
            htmltools::tags$div(
              class = "ww-ex-option ww-you-home",
              htmltools::tags$span("Home country"),
              htmltools::tags$label(class = "ww-select",
                htmltools::tags$select(`data-you-home` = "", `aria-label` = "Home country",
                                       htmltools::tags$option(value = "", "From your files"),
                                       lapply(seq_len(nrow(mk)), function(i) htmltools::tags$option(value = mk$code[i], paste(mk$flag[i], mk$name[i])))))
            ),
            htmltools::tags$p(class = "ww-you-privacy", ww_icon("lock", 14), htmltools::tags$span(ww_inline(
              htmltools::tags$b("Read in your browser only. "), "Your files are never uploaded, here or in the Shiny app. ",
              "IP addresses, user names and user agents are not even read."))),
            htmltools::tags$label(class = "ww-you-media", `data-you-media-opt` = "",
                                  htmltools::tags$input(type = "checkbox", checked = NA, `data-you-media` = ""),
                                  htmltools::tags$span(ww_inline("Covers and previews for my top songs: their Spotify ids, titles and artists (only those) go to ",
                                                                 "this app\u2019s server, which looks them up and keeps the covers."))),
            htmltools::tags$details(
              class = "ww-ex-help",
              htmltools::tags$summary("How to get your Spotify data"),
              htmltools::tags$ol(
                htmltools::tags$li("On spotify.com, open your account, then Privacy settings (Security and privacy)."),
                htmltools::tags$li(ww_inline("Under ", htmltools::tags$b("Download your data"), ", tick ", htmltools::tags$b("Extended streaming history"),
                                             " (every stream of your life on Spotify, with the country, the device and skips; up to 30 days to arrive) ",
                                             "or ", htmltools::tags$b("Account data"), " (the last year; up to 5 days).")),
                htmltools::tags$li("Confirm by e-mail. Spotify sends a link to my_spotify_data.zip: drop the zip here, or the JSON files inside it.")
              )
            )
          ),
          lm_card(class = "ww-you-report", kicker = "Your files", title = htmltools::tags$span(`data-you-report-title` = "", "Waiting for your files"),
                  htmltools::tags$div(`data-you-report` = "",
                                      htmltools::tags$p(class = "ww-empty", "Drop your files or try the made-up history. Every file is checked like an Explore upload before it is read.")))
        ),
        htmltools::tags$div(class = "ww-you-out", `data-you-out` = "", `aria-live` = "polite", hidden = NA),
        htmltools::tags$details(
          class = "ww-method",
          htmltools::tags$summary("How your listening is compared"),
          htmltools::tags$div(
            class = "ww-method-grid",
            htmltools::tags$div(
              htmltools::tags$p(ww_inline(htmltools::tags$b("Your numbers. "), "A play counts from 30 seconds, as Spotify counts it. ",
                                          "Skips are Spotify\u2019s own flag, or a stream ended with the forward button when the file has no flag. ",
                                          "Hours and weekdays use the usual time of the country you listened from (summer time aside); ",
                                          "the account data has no country, so it is read in UTC unless you pick your home country.")),
              htmltools::tags$p(ww_inline(htmltools::tags$b("You and the charts. "), "Your songs are matched to the ", fmt_int(bundle$catalogue$n),
                                          " songs that charted in the charts\u2019 period: by Spotify id (extended history), else by title and main artist. ",
                                          "Your sound is the average happiness, energy and so on of the matched songs, weighted by your minutes.")),
              htmltools::tags$p(ww_inline(htmltools::tags$b("Outside the charts\u2019 dates. "), "When your listening falls before or after the charts (",
                                          fmt_date(as.Date(bundle$catalogue$start)), " onwards), the reference is the charts\u2019 average for the same month of the year, ",
                                          "in your country: your Decembers against the charts\u2019 Decembers."))
            ),
            htmltools::tags$div(
              htmltools::tags$p(ww_inline(htmltools::tags$b("You and the news. "), "The news desk\u2019s stories that fall inside your listening years are set against your own ",
                                          "days: your minutes and the happiness of what you played during each story, against the four weeks before, tested on your ",
                                          "own ordinary weeks like the Events lab tests the charts. In the Shiny app, \u201cFind the news of my years\u201d asks the ",
                                          "sources for the stories of your dates first.")),
              htmltools::tags$p(class = "ww-note", "An observation of one person is not a study: read the results as stories about you, not about the world.")
            )
          )
        )
      )
    )
  )
}

# Shiny: the catalogue (sent once, on the first file), and the news of a date range.
mod_you_handlers <- function(bundle) {
  memo <- NULL
  list(
    # covers and previews for a visitor's own top songs: looked up, added to the media folder, returned
    media = function(msg) {
      ids <- as.character(unlist(msg$ids %||% list()))
      keep <- grepl("^[0-9A-Za-z]{22}$", ids)
      nms <- as.character(unlist(msg$names %||% list()))[keep]; art <- as.character(unlist(msg$artists %||% list()))[keep]
      ids <- utils::head(ids[keep], 60)
      if (!length(ids)) return(list(covers = list(), previews = list(), missing = 0L))
      dir <- ww_media_dir()
      m <- ww_media(dir)
      todo <- which(!ids %in% m$sid)
      if (length(todo) && isTRUE(msg$fetch)) {
        todo <- utils::head(todo, 12)                     # a few at a time: the page asks again for the rest
        m <- tryCatch(ww_media_fetch(ids[todo], nms[todo] %||% "", art[todo] %||% "", dir = dir, pause = 0.1, quiet = TRUE),
                      error = function(e) m)
      }
      m <- m[m$sid %in% ids, ]
      has <- nzchar(m$cover) & file.exists(file.path(dir, "covers", m$cover))
      list(covers = stats::setNames(as.list(ifelse(has, paste0("ww-media/covers/", m$cover, "?v=", m$fetched), m$cover_url)), m$sid),
           previews = stats::setNames(as.list(m$preview), m$sid), missing = sum(!ids %in% m$sid))
    },
    catalogue = function(msg) {
      if (is.null(bundle$catalogue)) stop("this build has no song catalogue")
      if (is.null(memo)) memo <<- ww_to_json(bundle$catalogue)
      structure(memo, class = "json")
    },
    `news-interval` = function(msg) {
      from <- as.Date(as.character(msg$from %||% "")); to <- as.Date(as.character(msg$to %||% ""))
      if (is.na(from) || is.na(to) || to < from) stop("give a start and an end date")
      if (from < as.Date("2000-01-01") || to > Sys.Date() + 1) stop("the dates must fall between 2000 and today")
      src <- ww_news_sources()
      today <- Sys.Date()
      ids <- "guardian"
      if (to >= today - 90) ids <- c(ids, "gdelt")
      if (to >= today - 14) ids <- c(ids, src$id[src$connector == "rss"])
      span <- as.numeric(to - from)
      status <- ww_news_fetch(ids, from = from, to = to, sources = src, quiet = TRUE,
                              chunk = if (span > 120) "quarter" else NULL, pause = 1, max_requests = 250L)
      news <- ww_build_news(ww_news_load(), src, bundle$events)
      list(status = as.data.frame(status)[, c("id", "ok", "articles", "message")], news = ww_news_json(news))
    }
  )
}
