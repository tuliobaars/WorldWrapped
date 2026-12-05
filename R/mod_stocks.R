# Stock markets: the experiments of R/stocks.R. Market shocks are tested in the Events lab (they are
# curated events); the index experiments need index data, fetched with ww_indexes_fetch() or "Fetch
# index data" in the Shiny app. Shell here; inst/app/www/js/stocks.js draws it. Function definitions only.

mod_stocks_ui <- function(id = "stocks", bundle) {
  reg <- ww_indexes()
  htmltools::tags$section(
    id = id, class = "ww-section ww-stocks", `aria-labelledby` = paste0(id, "-title"),
    htmltools::tags$div(
      class = "ww-wrap",
      lm_head("Stock markets", htmltools::tagList("Do the charts ", lm_grad("feel the markets?")),
              paste0("The main stock indexes of the countries with a chart, against what those charts sounded like: market crashes as ",
                     "events, daily returns against daily moods, the worst trading days, and country against country."),
              id = paste0(id, "-title")),
      htmltools::tags$div(
        class = "ww-stocks-grid",
        lm_card(class = "ww-stocks-shocks", kicker = "Experiment 1 \u00b7 Market shocks as events", title = "Crashes, tested like any event",
                htmltools::tags$div(`data-stocks-shocks` = "")),
        lm_card(class = "ww-stocks-indexes", kicker = "Experiments 2 to 4 \u00b7 The indexes", title = htmltools::tags$span(`data-stocks-title` = "", "Daily returns and daily moods"),
                htmltools::tags$div(`data-stocks-body` = ""))
      ),
      htmltools::tags$details(
        class = "ww-method",
        htmltools::tags$summary("How the stock market experiments work"),
        htmltools::tags$div(
          class = "ww-method-grid",
          htmltools::tags$div(
            htmltools::tags$p(ww_inline(htmltools::tags$b("1. Shocks. "), "Crashes are events in the Events lab (category Economy & markets): the ",
                                        "affected countries\u2019 charts during the crash, against the weeks before and against every other country, with the ",
                                        "lab\u2019s placebo test.")),
            htmltools::tags$p(ww_inline(htmltools::tags$b("2. Day by day. "), "Each index\u2019s daily return (log change of the close from one trading day to the ",
                                        "next) against its country\u2019s day-to-day change in chart happiness and energy, at lags of up to a week either way. ",
                                        "The test shifts the returns by whole weeks; the p-values are then adjusted across the indexes (Benjamini-Hochberg): ",
                                        "with fifteen indexes, one \u201csignificant\u201d result in twenty is expected by chance alone.")),
            htmltools::tags$p(ww_inline(htmltools::tags$b("3. Bad days. "), "The eight chart measures the day after the index\u2019s worst 5% of trading days, ",
                                        "against the other days, tested family-wise across the measures.")),
            htmltools::tags$p(ww_inline(htmltools::tags$b("4. Across countries. "), "Each index\u2019s return and volatility over the charts\u2019 period against its ",
                                        "charts\u2019 average happiness and energy: one dot per country, Pearson and Spearman."))
          ),
          htmltools::tags$div(
            htmltools::tags$p(htmltools::tags$b("The indexes")),
            htmltools::tags$p(class = "ww-note", ww_inline(
              paste(paste0(reg$name, " (", reg$country, ")"), collapse = ", "),
              ". Daily closes from Stooq (no key), fetched with ", htmltools::tags$code("WorldWrapped::ww_indexes_fetch()"),
              " or in the Shiny app; the registry is ", htmltools::tags$code("inst/extdata/stocks/indexes.csv"), ".")),
            htmltools::tags$p(class = "ww-note", "Markets and music both follow the calendar (holidays, summer, year-end): a correlation here is a lead, not a cause.")
          )
        )
      )
    )
  )
}

ww_stocks_json <- function(bundle) {
  reg <- ww_indexes()
  st <- bundle[["stocks"]]          # [[ ]]: no partial matching with stocks_key
  list(
    registry = reg[, c("id", "name", "country", "currency", "symbol")],
    results = if (is.null(st)) NULL else c(st[setdiff(names(st), "table")], list(table = ww_round(st$table, 4))),
    category = "Economy & markets"
  )
}

# Shiny: fetch the index data now and run the experiments.
mod_stocks_handlers <- function(bundle) {
  list(
    `stocks-fetch` = function(msg) {
      if (is.null(bundle$events)) stop("this build has no country-day panel")
      status <- ww_indexes_fetch(quiet = TRUE)
      b <- bundle
      b["stocks"] <- list(ww_build_stocks(ww_indexes_load(), bundle$events$panel))
      list(status = as.data.frame(status), stocks = ww_stocks_json(b))
    }
  )
}
