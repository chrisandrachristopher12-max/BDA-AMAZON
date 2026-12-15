# =============================================================
# 01_ingest_sql.R  -  Ingestion, SQL storage and cleaning
# Project : Movie & TV Product Recommendation System using ALS
#           (Amazon Reviews 2023, Movies_and_TV category)
# AI-assisted (Claude), 2026-12-06
#
# What this script does
#   1. Streams the compressed review JSON file (semi-structured) in pages,
#      so the 2+ GB file never has to fit in memory
#   2. Stores every review's structured fields in SQLite  (SQL storage layer)
#      and keeps a 1% random sample of the review text   (unstructured data)
#   3. Streams the product metadata JSON and stores a flat products table
#   4. Cleans the ratings: invalid values, duplicates, 5-core filtering
#   5. Gives users and products integer ids (needed by Spark ALS) and
#      exports a small compressed file for Google Colab
#
# Do NOT unzip the .gz files - the script reads them directly.
# Run from the project root folder (the folder that holds README.md).
# Time on a normal laptop: roughly 30-60 minutes for the full file.
# =============================================================

suppressPackageStartupMessages({
  library(data.table)
  library(DBI)
  library(RSQLite)
  library(jsonlite)
})

# ---------- Settings ----------
DATA_DIR    <- Sys.getenv("AMZ_DATA_DIR", "data/raw")
REVIEW_FILE <- file.path(DATA_DIR, "Movies_and_TV.jsonl.gz")
META_FILE   <- file.path(DATA_DIR, "meta_Movies_and_TV.jsonl.gz")
DB_PATH     <- "data/amazon_movies.db"
COLAB_DIR   <- "outputs/for_colab"
TABLE_DIR   <- "outputs/tables"
PAGE_SIZE   <- 50000   # reviews read per page
TEXT_SAMPLE <- 0.01    # share of review texts kept for text mining (1%)
K_CORE      <- 5       # keep users and products with at least 5 ratings
set.seed(42)

dir.create(COLAB_DIR, recursive = TRUE, showWarnings = FALSE)
dir.create(TABLE_DIR, recursive = TRUE, showWarnings = FALSE)
t_start  <- Sys.time()
log_step <- function(...) message(format(Sys.time(), "%H:%M:%S"), "  ", ...)

# The browser sometimes hides ".gz" - accept the file with or without it
fix_path <- function(p) {
  if (file.exists(p)) return(p)
  alt <- sub("\\.gz$", "", p)
  if (file.exists(alt)) return(alt)
  stop("File not found: ", p, "\nPut it in ", normalizePath(DATA_DIR, mustWork = FALSE),
       " (keep it compressed) or change DATA_DIR at the top of this script.")
}
REVIEW_FILE <- fix_path(REVIEW_FILE)
META_FILE   <- fix_path(META_FILE)

if (file.exists(DB_PATH)) file.remove(DB_PATH)
con <- dbConnect(SQLite(), DB_PATH)
invisible(dbExecute(con, "PRAGMA journal_mode = OFF"))
invisible(dbExecute(con, "PRAGMA synchronous = OFF"))

# Safe helpers: some fields can be missing in a page
col_or_na <- function(df, name, type = NA_character_) {
  if (name %in% names(df)) df[[name]] else rep(type, nrow(df))
}
as_text <- function(x, n) {             # list/array column -> one string per row
  if (is.null(x)) return(rep(NA_character_, n))
  if (is.matrix(x)) x <- lapply(seq_len(nrow(x)), function(i) x[i, ])
  if (!is.list(x)) return(as.character(x))
  vapply(x, function(v) { v <- as.character(unlist(v)); v <- v[!is.na(v) & v != ""]
                          if (length(v) == 0) NA_character_ else paste(v, collapse = "|") },
         character(1))
}

# ---------- 1-2. Stream reviews into SQLite ----------
log_step("Reading reviews in pages of ", PAGE_SIZE, " (this is the slow step)...")
n_read <- 0
review_handler <- function(df) {
  n <- nrow(df)
  page <- data.table(
    user_id           = as.character(col_or_na(df, "user_id")),
    parent_asin       = as.character(col_or_na(df, "parent_asin")),
    rating            = suppressWarnings(as.numeric(col_or_na(df, "rating", NA_real_))),
    ts                = as.integer(suppressWarnings(as.numeric(col_or_na(df, "timestamp", NA_real_))) / 1000),
    helpful_vote      = suppressWarnings(as.integer(col_or_na(df, "helpful_vote", NA_integer_))),
    verified_purchase = as.integer(as.logical(col_or_na(df, "verified_purchase", NA))),
    text_len          = nchar(as.character(col_or_na(df, "text")), allowNA = TRUE))
  dbWriteTable(con, "reviews_raw", page, append = TRUE)

  keep <- runif(n) < TEXT_SAMPLE
  if (any(keep)) {
    txt <- data.table(parent_asin = page$parent_asin[keep], rating = page$rating[keep],
                      title = as.character(col_or_na(df, "title"))[keep],
                      text  = as.character(col_or_na(df, "text"))[keep])
    dbWriteTable(con, "review_text_sample", txt, append = TRUE)
  }
  n_read <<- n_read + n
  if (n_read %% (PAGE_SIZE * 20) == 0) log_step(format(n_read, big.mark = ","), " reviews read")
}
stream_in(gzfile(REVIEW_FILE), handler = review_handler, pagesize = PAGE_SIZE, verbose = FALSE)
log_step("Finished: ", format(n_read, big.mark = ","), " reviews stored in table reviews_raw")

# ---------- 3. Stream product metadata ----------
log_step("Reading product metadata...")
meta_handler <- function(df) {
  n <- nrow(df)
  details <- if ("details" %in% names(df) && is.data.frame(df$details)) df$details else NULL
  page <- data.table(
    parent_asin    = as.character(col_or_na(df, "parent_asin")),
    title          = as.character(col_or_na(df, "title")),
    main_category  = as.character(col_or_na(df, "main_category")),
    store          = as.character(col_or_na(df, "store")),
    format         = if (!is.null(details) && "Format" %in% names(details)) as.character(details$Format) else NA_character_,
    price          = suppressWarnings(as.numeric(gsub("[^0-9.]", "", as.character(col_or_na(df, "price"))))),
    average_rating = suppressWarnings(as.numeric(col_or_na(df, "average_rating", NA_real_))),
    rating_number  = suppressWarnings(as.integer(col_or_na(df, "rating_number", NA_integer_))),
    categories     = as_text(df$categories, n),
    description    = substr(gsub("\\|", " ", as_text(df$description, n)), 1, 2000))
  dbWriteTable(con, "products", page, append = TRUE)
}
stream_in(gzfile(META_FILE), handler = meta_handler, pagesize = 20000, verbose = FALSE)
n_products <- dbGetQuery(con, "SELECT COUNT(*) AS n FROM products")$n
log_step("Stored ", format(n_products, big.mark = ","), " products in table products")

log_step("Creating indexes...")
invisible(dbExecute(con, "CREATE INDEX idx_raw_user ON reviews_raw(user_id)"))
invisible(dbExecute(con, "CREATE INDEX idx_raw_item ON reviews_raw(parent_asin)"))
invisible(dbExecute(con, "CREATE INDEX idx_products ON products(parent_asin)"))

# ---------- 4. Clean the ratings ----------
log_step("Loading ratings from SQL for cleaning...")
r <- setDT(dbGetQuery(con, "SELECT user_id, parent_asin, rating, ts FROM reviews_raw"))
log_steps <- list()
add_log <- function(step, before, after) {
  log_steps[[length(log_steps) + 1]] <<- data.frame(step = step, rows_before = before,
                                                     rows_after = after, rows_removed = before - after)
}

n0 <- nrow(r)
r <- r[!is.na(user_id) & user_id != "" & !is.na(parent_asin) & parent_asin != "" & !is.na(ts)]
add_log("remove rows with missing ids or time", n0, nrow(r))

n0 <- nrow(r)
r <- r[rating %in% c(1, 2, 3, 4, 5)]
add_log("keep ratings 1 to 5", n0, nrow(r))

n0 <- nrow(r)
setorder(r, user_id, parent_asin, ts)
r <- unique(r, by = c("user_id", "parent_asin"))          # keep the earliest review
add_log("remove duplicate user-product reviews", n0, nrow(r))

# k-core: repeat until every user and every product has >= K_CORE ratings
n0 <- nrow(r); round_no <- 0
repeat {
  round_no <- round_no + 1
  before <- nrow(r)
  r[, n_user := .N, by = user_id]          # ratings per user
  r <- r[n_user >= K_CORE]
  r[, n_item := .N, by = parent_asin]      # ratings per product
  r <- r[n_item >= K_CORE]
  log_step(sprintf("  %d-core round %d: %s ratings left", K_CORE, round_no, format(nrow(r), big.mark = ",")))
  if (nrow(r) == before) break
}
add_log(paste0(K_CORE, "-core filter (", round_no, " rounds)"), n0, nrow(r))
r[, c("n_user", "n_item") := NULL]

cleaning_summary <- rbindlist(log_steps)
print(cleaning_summary)
fwrite(cleaning_summary, file.path(TABLE_DIR, "cleaning_summary.csv"))

# ---------- 5. Integer ids, clean tables, export for Colab ----------
user_map <- data.table(user_id = sort(unique(r$user_id)))[, uid := .I]
item_map <- data.table(parent_asin = sort(unique(r$parent_asin)))[, iid := .I]
r <- merge(r, user_map, by = "user_id")
r <- merge(r, item_map, by = "parent_asin")
ratings <- r[, .(uid, iid, rating, ts)]

log_step("Writing clean tables to SQL...")
dbWriteTable(con, "ratings", ratings, overwrite = TRUE)
dbWriteTable(con, "user_map", user_map, overwrite = TRUE)
dbWriteTable(con, "item_map", item_map, overwrite = TRUE)
invisible(dbExecute(con, "CREATE INDEX idx_ratings_uid ON ratings(uid)"))
invisible(dbExecute(con, "CREATE INDEX idx_ratings_iid ON ratings(iid)"))
invisible(dbExecute(con, "CREATE INDEX idx_itemmap ON item_map(parent_asin)"))

fwrite(ratings, file.path(COLAB_DIR, "ratings_5core.csv.gz"), compress = "gzip")
fwrite(item_map, file.path(COLAB_DIR, "item_map.csv"))

overview <- data.frame(
  stage = c("raw reviews", "after cleaning + 5-core"),
  ratings = c(n_read, nrow(ratings)),
  users = c(dbGetQuery(con, "SELECT COUNT(DISTINCT user_id) AS n FROM reviews_raw")$n, nrow(user_map)),
  products = c(dbGetQuery(con, "SELECT COUNT(DISTINCT parent_asin) AS n FROM reviews_raw")$n, nrow(item_map)))
overview$sparsity_pct <- round(100 * (1 - overview$ratings / (as.numeric(overview$users) * overview$products)), 5)
print(overview)
fwrite(overview, file.path(TABLE_DIR, "dataset_overview.csv"))

dbDisconnect(con)
log_step("Files for Google Colab are in ", COLAB_DIR, ": ratings_5core.csv.gz and item_map.csv")
log_step(sprintf("Done in %.1f minutes.", as.numeric(difftime(Sys.time(), t_start, units = "mins"))))
