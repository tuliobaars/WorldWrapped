# Explore: exploratory analysis with your own timestamped data. Upload or paste a file, read the checks
# (security, format, consistency: R/eda.R), then compare it with the charts three ways: over time,
# on your top days, and across countries. Shells here; the browser does the work (inst/app/www/js/eda-engine.js,
# inst/app/www/js/explore.js). In Shiny, every upload is checked again on the server before it is used.
# Function definitions only.

mod_explore_ui <- function(id = "explore", bundle) {
  L <- WW_EDA_LIMITS
  first <- if (!is.null(bundle$events)) bundle$events$panel$dates[1]
  last <- if (!is.null(bundle$events)) max(bundle$events$panel$dates)
  htmltools::tags$section(
    id = id, class = "ww-section ww-explore", `aria-labelledby` = paste0(id, "-title"),
    htmltools::tags$div(
      class = "ww-wrap",
      lm_head("Exploratory analysis", htmltools::tagList("Bring ", lm_grad("your own data.")),
              "Any timestamped numbers (temperatures, sales, searches, news, your own Spotify listening) checked line by line, then set against the charts: over time, on your top days, and country by country.",
              id = paste0(id, "-title")),
      if (is.null(bundle$events)) htmltools::tags$p(class = "ww-empty", "This build has no country-day panel.") else htmltools::tagList(
        htmltools::tags$div(
          class = "ww-ex-grid",
          lm_card(
            class = "ww-ex-input", kicker = "Step 1", title = "Your data",
            htmltools::tags$label(
              class = "ww-drop", `data-ex-drop` = "",
              htmltools::tags$input(type = "file", accept = ".csv,.tsv,.txt,.json,.jsonl,.ndjson,text/csv,text/tab-separated-values,text/plain,application/json",
                                    `data-ex-file` = "", class = "ww-visually-hidden"),
              ww_icon("download", 22),
              htmltools::tags$b("Drop a file here, or choose one"),
              htmltools::tags$span(sprintf("CSV, TSV or TXT up to %.0f MB; JSON (Spotify histories too) up to %.0f MB; UTF-8, %s rows",
                                           L$bytes / 1e6, L$json_bytes / 1e6, fmt_int(L$rows)))
            ),
            htmltools::tags$details(
              class = "ww-ex-paste",
              htmltools::tags$summary("Or paste the data"),
              htmltools::tags$textarea(`data-ex-text` = "", rows = "6", spellcheck = "false", `aria-label` = "Paste CSV or JSON data",
                                       placeholder = "date,temperature\n2024-07-01,24.5\n2024-07-02,26.1"),
              lm_btn("Check the pasted data", "ghost", "sm", action = "ex-paste")
            ),
            htmltools::tags$div(
              class = "ww-ex-examples",
              htmltools::tags$p(class = "ww-label", "Or try an example"),
              lm_btn("News coverage by day (news desk)", "ghost", "sm", action = "ex-example", `data-example` = "news"),
              lm_btn("Day length by country", "ghost", "sm", action = "ex-example", `data-example` = "daylight"),
              lm_btn("A Spotify listening history (JSON, made up)", "ghost", "sm", action = "ex-example", `data-example` = "spotify")
            ),
            htmltools::tags$div(
              class = "ww-ex-option",
              htmltools::tags$span("Dates like 03/04/2024 mean"),
              lm_seg("exdayfirst", c("3 April" = "day", "4 March" = "month"), "day", label = "Day or month first", size = "sm")
            ),
            htmltools::tags$details(
              class = "ww-ex-help",
              htmltools::tags$summary("What the file should look like"),
              htmltools::tags$ul(
                htmltools::tags$li(ww_inline(htmltools::tags$b("A time column"), " named date, day, time or timestamp (or the first column of dates): ",
                                             "2024-05-17, 2024-05-17T14:30+02:00, 2024/05/17, 17/05/2024 or Unix seconds. Times are combined per UTC day.")),
                htmltools::tags$li(ww_inline(htmltools::tags$b("Numbers"), " in one or more columns; decimals with a point (or a comma in semicolon files). ",
                                             "Empty, NA and - are missing values.")),
                htmltools::tags$li(ww_inline(htmltools::tags$b("Optionally places"), " in a column named country, conn_country, code or place: ",
                                             "ISO codes (BR, US) or country names. Without it, the data is worldwide.")),
                htmltools::tags$li(ww_inline(htmltools::tags$b("JSON"), " works too: an array of records, an object holding one (like the Web API\u2019s ",
                                             htmltools::tags$code("items"), "), columns of equal length, or JSON Lines. Nested fields become ",
                                             htmltools::tags$code("parent.child"), " columns; lists are left out; true/false count as 1/0.")),
                htmltools::tags$li(ww_inline(htmltools::tags$b("Your Spotify data"), ": the account-data export (",
                                             htmltools::tags$code("StreamingHistory_music_*.json"), "), the extended history (",
                                             htmltools::tags$code("Streaming_History_Audio_*.json"), ", with the country of every play) and Web API ",
                                             "responses (recently played, saved tracks). A minutes_played column is added; IP addresses, user names and ",
                                             "user agents are left out before anything reads the file.")),
                htmltools::tags$li(ww_inline(htmltools::tags$b("Refused: "), "programs, archives, documents and images; HTML or scripts; ",
                                             "code (system(), eval(), import os, shell commands, SQL); spreadsheet formulas (=, +, -, @ followed by text) in CSV; ",
                                             "long encoded blobs; files that are not UTF-8 text; JSON that is invalid, nested deeper than ",
                                             WW_EDA_LIMITS$json_depth, " levels, or uses reserved keys such as __proto__.")),
                htmltools::tags$li(ww_inline(htmltools::tags$b("Where it goes: "), "nowhere. The file is read in your browser",
                                             " and, in the Shiny app, checked again by the server for this session only. It is never stored or run."))
              )
            )
          ),
          lm_card(class = "ww-ex-report", kicker = "The checks", title = htmltools::tags$span(`data-ex-report-title` = "", "Waiting for data"),
                  htmltools::tags$div(`data-ex-report` = "",
                                      htmltools::tags$p(class = "ww-empty", "Drop a file, paste data or pick an example. Each file goes through security, format and consistency checks before anything else.")))
        ),
        htmltools::tags$div(class = "ww-ex-work", `data-ex-work` = "", hidden = NA,
          lm_card(class = "ww-ex-controls", kicker = "Step 2", title = "Compare with the charts",
                  htmltools::tags$div(`data-ex-controls` = "")),
          htmltools::tags$div(class = "ww-ex-result", `data-ex-result` = "", `aria-live` = "polite")
        ),
        htmltools::tags$details(
          class = "ww-method",
          htmltools::tags$summary("How the comparisons work"),
          htmltools::tags$div(
            class = "ww-method-grid",
            htmltools::tags$div(
              htmltools::tags$p(ww_inline(htmltools::tags$b("Over time. "), "Your daily series against the daily average of the chosen countries\u2019 charts, ",
                                          "at every lag you allow (your data leading or following the charts). The test shifts your series by whole weeks, ",
                                          "many times (so weekdays stay aligned and its own ups and downs are kept), and asks how often a shifted copy ",
                                          "correlates as strongly at its best lag. Trends make anything correlate: day-to-day changes or removing the weekly ",
                                          "pattern guard against that. A strongly seasonal series stays similar when shifted, which makes the test cautious.")),
              htmltools::tags$p(ww_inline(htmltools::tags$b("Top days. "), "The eight chart measures on the days your variable is in its top 10, 25 or 50%, ",
                                          "minus the other days; tested the same way, family-wise across the eight measures (as in the Events lab).")),
              htmltools::tags$p(ww_inline(htmltools::tags$b("Across countries. "), "Each country\u2019s average of your variable against its charts\u2019 average: ",
                                          "one dot per country, Pearson and Spearman correlations with t-tests. Countries differ in many ways at once; ",
                                          "a correlation across them is a lead to follow, not a cause."))
            ),
            htmltools::tags$div(
              htmltools::tags$p(htmltools::tags$b("The checks on every file")),
              htmltools::tags$ul(class = "ww-ex-checklist",
                                 htmltools::tags$li("Security: file type, file signature, binary content, encoding, JSON syntax and depth, size, markup, code, formulas, encoded payloads."),
                                 htmltools::tags$li("Format: structure (delimiter, header, same number of cells on every row, quotes; or the JSON records), personal data, the time column, the numbers."),
                                 htmltools::tags$li("Consistency: places, repeated days, overlap with the charts, future dates, missing values, variation.")),
              htmltools::tags$p(class = "ww-note", if (!is.null(first)) sprintf("The charts cover %s to %s.", fmt_date(first), fmt_date(last)))
            )
          )
        )
      )
    )
  )
}

# Shiny: the server checks every upload again (the browser check is a courtesy; this one decides).
# Large files arrive in pieces ("eda-chunk", about 1 MB of base64 each, so no single websocket
# message is huge), kept in memory for a few minutes at most, then joined and checked.
WW_EDA_CHUNK <- 1000000L

mod_explore_handlers <- function(bundle) {
  uploads <- new.env(parent = emptyenv())
  max_b64 <- ceiling(max(WW_EDA_LIMITS$bytes, WW_EDA_LIMITS$json_bytes) * 4 / 3) + 8
  tidy <- function() {
    now <- Sys.time()
    for (k in ls(uploads)) if (difftime(now, uploads[[k]]$at, units = "secs") > 600) rm(list = k, envir = uploads)
  }
  stored <- function() sum(vapply(ls(uploads), function(k) sum(nchar(unlist(uploads[[k]]$parts))), 0))
  list(
    `eda-chunk` = function(msg) {
      id <- as.character(msg$upload %||% "")
      if (!grepl("^[A-Za-z0-9]{8,40}$", id)) stop("bad upload id")
      i <- as.integer(msg$i %||% NA); n <- as.integer(msg$n %||% NA)
      b64 <- as.character(msg$b64 %||% "")
      if (is.na(i) || is.na(n) || n < 1L || i < 1L || i > n || n > ceiling(max_b64 / WW_EDA_CHUNK)) stop("bad chunk")
      if (nchar(b64) > WW_EDA_CHUNK || !grepl("^[A-Za-z0-9+/=]*$", b64)) stop("bad chunk")
      tidy()
      if (stored() + nchar(b64) > 8 * max_b64) stop("the server is busy with other uploads; try again in a minute")
      u <- uploads[[id]] %||% list(n = n, parts = vector("list", n), at = Sys.time())
      if (u$n != n) stop("bad chunk")
      u$parts[[i]] <- b64
      u$at <- Sys.time()
      uploads[[id]] <- u
      list(received = i)
    },
    `eda-validate` = function(msg) {
      id <- as.character(msg$upload %||% "")
      if (nzchar(id)) {
        u <- if (grepl("^[A-Za-z0-9]{8,40}$", id)) uploads[[id]]
        if (is.null(u)) stop("the upload expired; please try again")
        rm(list = id, envir = uploads)
        if (any(vapply(u$parts, is.null, TRUE))) stop("the upload is incomplete; please try again")
        b64 <- paste(unlist(u$parts), collapse = "")
      } else {
        b64 <- as.character(msg$b64 %||% "")
      }
      if (nchar(b64) > max_b64) stop("the file is larger than the limit")
      raw <- jsonlite::base64_dec(b64)
      panel <- bundle$events$panel
      ww_eda_validate(raw, as.character(msg$name %||% "data.csv"), first = panel$dates[1], last = max(panel$dates),
                      today = Sys.Date(), dayfirst = if (identical(msg$dayfirst, "month")) FALSE else NA)
    }
  )
}
