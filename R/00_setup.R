# =============================================================
# 00_setup.R  -  Install the R packages used in this project
# AI-assisted (Claude), 2026-12-06
# Run this ONCE before the other scripts.
# =============================================================

packages <- c(
  "data.table",  # fast data handling for millions of ratings
  "DBI",         # common database interface
  "RSQLite",     # SQLite database (our SQL storage layer)
  "dplyr",       # data wrangling
  "tidyr",       # reshaping (e.g. splitting genres)
  "stringr",     # text cleaning
  "jsonlite",    # streaming the JSON review and metadata files
  "ggplot2",     # all plots
  "scales",      # nicer axis labels
  "tidytext"     # text mining on the review text
)

missing <- packages[!packages %in% rownames(installed.packages())]
if (length(missing) > 0) {
  install.packages(missing)
} else {
  message("All packages are already installed.")
}
