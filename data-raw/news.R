# Builds inst/extdata/news/articles.csv.gz: the on-topic articles of the raw Guardian files in
# data-raw/news/guardian/ (one CSV per search keyword; full-text searches, so most rows only mention
# the keyword in passing). Run from the package root after changing the raw files or WW_NEWS_TOPICS:
#   Rscript data-raw/news.R
pkgload::load_all(".", helpers = FALSE, quiet = TRUE)
raw <- ww_read_news("data-raw/news/guardian")
rel <- ww_news_relevant(raw)
a <- ww_news_compact(rel, source = "guardian")
dir.create("inst/extdata/news", showWarnings = FALSE, recursive = TRUE)
con <- gzfile("inst/extdata/news/articles.csv.gz", "w", encoding = "UTF-8")
utils::write.csv(a, con, row.names = FALSE, fileEncoding = "UTF-8")
close(con)
message(sprintf("%d raw rows -> %d on-topic articles (%s to %s), %.1f MB", nrow(raw), nrow(a), min(a$date), max(a$date),
                file.size("inst/extdata/news/articles.csv.gz") / 1e6))
