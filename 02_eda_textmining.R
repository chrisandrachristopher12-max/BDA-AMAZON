# =============================================================
# 02_eda_textmining.R  -  Exploratory data analysis + review text mining
# Project : Movie & TV Product Recommendation System using ALS
#           (Amazon Reviews 2023, Movies_and_TV category)
# AI-assisted (Claude), 2026-12-06
#
# Needs: data/amazon_movies.db from 01_ingest_sql.R
# Makes: 8 figures in outputs/figures and summary tables in outputs/tables
# Heavy counting is done in SQL, so R only receives small summary tables.
# Plot titles that state a finding are built from the numbers, so they
# stay correct for your data.
# =============================================================

suppressPackageStartupMessages({
  library(DBI)
  library(RSQLite)
  library(dplyr)
  library(tidyr)
  library(stringr)
  library(ggplot2)
  library(scales)
  library(tidytext)
})

DB_PATH <- "data/amazon_movies.db"
FIG_DIR <- "outputs/figures"
TAB_DIR <- "outputs/tables"
dir.create(FIG_DIR, recursive = TRUE, showWarnings = FALSE)
dir.create(TAB_DIR, recursive = TRUE, showWarnings = FALSE)
if (!file.exists(DB_PATH)) stop("Database not found. Run R/01_ingest_sql.R first.")

con <- dbConnect(SQLite(), DB_PATH)
on.exit(dbDisconnect(con), add = TRUE)

main_col <- "#2C7FB8"; light_col <- "#9ECAE1"
theme_set(theme_minimal(base_size = 12) +
            theme(plot.title = element_text(face = "bold"),
                  plot.subtitle = element_text(colour = "grey35"),
                  panel.grid.minor = element_blank()))
save_fig <- function(plot, name, w = 8, h = 5) {
  ggsave(file.path(FIG_DIR, name), plot, width = w, height = h, dpi = 300, bg = "white")
  message("Saved ", name)
}
pct <- function(x) paste0(round(100 * x, 1), "%")
short_lab <- function(x) {          # 1500000 -> "1.5M", 2500 -> "2.5K"
  ifelse(is.na(x), NA,
  ifelse(abs(x) >= 1e6, paste0(round(x / 1e6, 1), "M"),
  ifelse(abs(x) >= 1e3, paste0(round(x / 1e3, 1), "K"), as.character(x))))
}

# -------------------------------------------------------------
# Figure 1 - Rating distribution: all reviews vs cleaned 5-core data
# -------------------------------------------------------------
dist_raw   <- dbGetQuery(con, "SELECT rating, COUNT(*) AS n FROM reviews_raw GROUP BY rating")
dist_clean <- dbGetQuery(con, "SELECT rating, COUNT(*) AS n FROM ratings GROUP BY rating")
rating_dist <- bind_rows(mutate(dist_raw, data = "All reviews"),
                         mutate(dist_clean, data = "Cleaned 5-core data")) %>%
  filter(rating %in% 1:5) %>%
  group_by(data) %>% mutate(share = n / sum(n)) %>% ungroup()
five_share <- rating_dist$share[rating_dist$data == "Cleaned 5-core data" & rating_dist$rating == 5]

p1 <- ggplot(rating_dist, aes(factor(rating), share, fill = data)) +
  geom_col(position = position_dodge(0.8), width = 0.75) +
  geom_text(aes(label = pct(share)), position = position_dodge(0.8), vjust = -0.4, size = 3) +
  scale_fill_manual(values = c(light_col, main_col), name = NULL) +
  scale_y_continuous(labels = percent, expand = expansion(mult = c(0, 0.1))) +
  labs(title = paste0(pct(five_share), " of ratings in the cleaned data are 5 stars"),
       subtitle = "Share of ratings at each star value, before and after cleaning",
       x = "Rating (stars)", y = "Share of ratings") +
  theme(legend.position = "top")
save_fig(p1, "fig01_rating_distribution.png")

# -------------------------------------------------------------
# Figure 2 - Reviews per year
# -------------------------------------------------------------
per_year <- dbGetQuery(con, "
  SELECT CAST(strftime('%Y', ts, 'unixepoch') AS INTEGER) AS year, COUNT(*) AS n
  FROM reviews_raw WHERE ts IS NOT NULL GROUP BY year ORDER BY year")
peak <- per_year[which.max(per_year$n), ]

p2 <- ggplot(per_year, aes(year, n)) +
  geom_col(fill = main_col) +
  scale_y_continuous(labels = short_lab, expand = expansion(mult = c(0, 0.05))) +
  labs(title = paste0("Review volume peaked in ", peak$year),
       subtitle = "Number of Movies & TV reviews written per year (all reviews)",
       x = "Year", y = "Number of reviews")
save_fig(p2, "fig02_reviews_per_year.png")

# -------------------------------------------------------------
# Figure 3 - Customer activity: why 5-core filtering is needed
# -------------------------------------------------------------
user_counts <- dbGetQuery(con, "SELECT COUNT(*) AS n FROM reviews_raw GROUP BY user_id")
one_review  <- mean(user_counts$n == 1)
below_core  <- mean(user_counts$n < 5)

p3 <- ggplot(user_counts, aes(n)) +
  geom_histogram(bins = 50, fill = main_col, colour = "white", linewidth = 0.1) +
  geom_vline(xintercept = 5, linetype = "dashed") +
  annotate("text", x = 5, y = Inf, vjust = 1.5, hjust = -0.05, label = "5-core cut-off") +
  scale_x_log10(labels = label_comma()) +
  scale_y_continuous(labels = short_lab) +
  labs(title = paste0(pct(one_review), " of customers wrote only one review"),
       subtitle = paste0("Reviews per customer (log scale).\n", pct(below_core),
                         " of customers have fewer than 5 reviews and are removed by the 5-core filter."),
       x = "Reviews per customer (log scale)", y = "Number of customers")
save_fig(p3, "fig03_customer_activity.png")

# -------------------------------------------------------------
# Figure 4 - Long tail of product popularity (cleaned data)
# -------------------------------------------------------------
item_counts <- dbGetQuery(con, "
  SELECT iid, COUNT(*) AS n, AVG(rating) AS mean_rating FROM ratings GROUP BY iid") %>%
  arrange(desc(n)) %>%
  mutate(item_share = row_number() / n(), rating_share = cumsum(n) / sum(n))
top10_share <- item_counts$rating_share[ceiling(0.10 * nrow(item_counts))]

p4 <- ggplot(item_counts, aes(item_share, rating_share)) +
  geom_line(colour = main_col, linewidth = 1.1) +
  geom_abline(linetype = "dotted", colour = "grey50") +
  annotate("point", x = 0.10, y = top10_share, size = 2.5) +
  annotate("text", x = 0.12, y = top10_share - 0.05, hjust = 0,
           label = paste0("Top 10% of products get ", pct(top10_share), " of ratings")) +
  scale_x_continuous(labels = percent) +
  scale_y_continuous(labels = percent) +
  labs(title = paste0("The top 10% of products receive ", pct(top10_share), " of all ratings"),
       subtitle = "Cumulative share of ratings, products sorted from most to least rated (cleaned data)",
       x = "Share of products (most rated first)", y = "Share of all ratings")
save_fig(p4, "fig04_product_long_tail.png")

# -------------------------------------------------------------
# Figure 5 - Verified purchases vs other reviews
# -------------------------------------------------------------
verified <- dbGetQuery(con, "
  SELECT verified_purchase, rating, COUNT(*) AS n FROM reviews_raw
  WHERE verified_purchase IS NOT NULL AND rating BETWEEN 1 AND 5
  GROUP BY verified_purchase, rating") %>%
  mutate(group = ifelse(verified_purchase == 1, "Verified purchase", "Not verified")) %>%
  group_by(group) %>% mutate(share = n / sum(n)) %>% ungroup()
v_mean <- verified %>% group_by(group) %>% summarise(mean = sum(rating * n) / sum(n), n = sum(n))
write.csv(v_mean, file.path(TAB_DIR, "verified_purchase_summary.csv"), row.names = FALSE)

p5 <- ggplot(verified, aes(factor(rating), share, fill = group)) +
  geom_col(position = position_dodge(0.8), width = 0.75) +
  scale_fill_manual(values = c("Not verified" = light_col, "Verified purchase" = main_col), name = NULL) +
  scale_y_continuous(labels = percent, expand = expansion(mult = c(0, 0.05))) +
  labs(title = "Rating patterns of verified buyers and other reviewers",
       subtitle = sprintf("Mean rating: verified %.2f (%s reviews), not verified %.2f (%s reviews)",
                          v_mean$mean[v_mean$group == "Verified purchase"],
                          short_lab(v_mean$n[v_mean$group == "Verified purchase"]),
                          v_mean$mean[v_mean$group == "Not verified"],
                          short_lab(v_mean$n[v_mean$group == "Not verified"])),
       x = "Rating (stars)", y = "Share of reviews in group") +
  theme(legend.position = "top")
save_fig(p5, "fig05_verified_purchase.png")

# -------------------------------------------------------------
# Figure 6 - Product format and price (from the JSON metadata)
# -------------------------------------------------------------
prod <- dbGetQuery(con, "
  SELECT p.format, p.price, s.n, s.mean_rating
  FROM item_map m
  JOIN products p ON p.parent_asin = m.parent_asin
  JOIN (SELECT iid, COUNT(*) AS n, AVG(rating) AS mean_rating FROM ratings GROUP BY iid) s
    ON s.iid = m.iid")
price_bands <- prod %>%
  filter(!is.na(price), price > 0) %>%
  mutate(band = cut(price, breaks = c(0, 5, 10, 15, 20, 30, Inf),
                    labels = c("under $5", "$5-10", "$10-15", "$15-20", "$20-30", "over $30"))) %>%
  group_by(band) %>%
  summarise(products = n(), ratings = sum(n), mean_rating = sum(mean_rating * n) / sum(n), .groups = "drop")
write.csv(price_bands, file.path(TAB_DIR, "price_band_summary.csv"), row.names = FALSE)
price_known <- mean(!is.na(prod$price) & prod$price > 0)

p6 <- ggplot(price_bands, aes(band, mean_rating)) +
  geom_col(fill = main_col, width = 0.7) +
  geom_text(aes(label = sprintf("%.2f\n%s products", mean_rating, short_lab(products))),
            vjust = -0.3, size = 3, lineheight = 0.9) +
  coord_cartesian(ylim = c(1, 5.4)) +
  labs(title = "Average rating by product price",
       subtitle = paste0("Cleaned data; price is known for ", pct(price_known),
                         " of products (from the metadata JSON)"),
       x = "Price band (USD)", y = "Mean rating")
save_fig(p6, "fig06_price_vs_rating.png")

# -------------------------------------------------------------
# Figure 7 - User-item interaction heatmap (most active x most rated)
# -------------------------------------------------------------
top_u <- dbGetQuery(con, "SELECT uid FROM ratings GROUP BY uid ORDER BY COUNT(*) DESC LIMIT 40")$uid
top_i <- dbGetQuery(con, "SELECT iid FROM ratings GROUP BY iid ORDER BY COUNT(*) DESC LIMIT 40")$iid
heat  <- dbGetQuery(con, sprintf("SELECT uid, iid, rating FROM ratings WHERE uid IN (%s) AND iid IN (%s)",
                                 paste(top_u, collapse = ","), paste(top_i, collapse = ",")))
heat_fill <- nrow(heat) / (length(top_u) * length(top_i))

p7 <- ggplot(heat, aes(factor(iid, levels = top_i), factor(uid, levels = top_u), fill = rating)) +
  geom_tile(colour = "white", linewidth = 0.2) +
  scale_fill_gradient(low = "#DEEBF7", high = "#08306B", limits = c(1, 5), name = "Rating") +
  scale_y_discrete(limits = rev) +
  labs(title = paste0("The 40 most active customers rated ", pct(heat_fill), " of the 40 top products"),
       subtitle = "40 most active customers x 40 most rated products; blank = not rated",
       x = "Product (most rated on the left)", y = "Customer (most active at the top)") +
  theme(axis.text = element_blank(), panel.grid = element_blank())
save_fig(p7, "fig07_user_item_heatmap.png", w = 7, h = 6)

# -------------------------------------------------------------
# Figure 8 - Review text mining (unstructured data): TF-IDF of word pairs
#            in positive (4-5 stars) vs negative (1-2 stars) reviews
# -------------------------------------------------------------
reviews_txt <- dbGetQuery(con, "SELECT rating, title, text FROM review_text_sample") %>%
  filter(rating != 3) %>%
  mutate(sentiment = ifelse(rating >= 4, "Positive reviews (4-5 stars)", "Negative reviews (1-2 stars)"),
         text = paste(title, text),
         text = str_replace_all(text, "<[^>]+>", " "),                       # HTML tags like <br />
         text = str_replace_all(text, "&[a-zA-Z]+;|&#[0-9]+;", " "),         # HTML codes like &quot;
         text = str_replace_all(text, regex("\\b(one|two|three|four|five|[1-5])\\s+stars?\\b",
                                            ignore_case = TRUE), " "),          # auto titles "Five Stars"
         text = str_replace_all(text, regex("\\bstars?\\b", ignore_case = TRUE), " "))

bigrams <- reviews_txt %>%
  unnest_tokens(bigram, text, token = "ngrams", n = 2) %>%
  filter(!is.na(bigram)) %>%
  separate(bigram, c("w1", "w2"), sep = " ") %>%
  filter(!w1 %in% stop_words$word, !w2 %in% stop_words$word,
         !str_detect(w1, "[0-9]"), !str_detect(w2, "[0-9]"),
         w1 != w2) %>%                                   # drop repeats like "boring boring"
  unite(bigram, w1, w2, sep = " ")

tfidf <- bigrams %>%
  count(sentiment, bigram) %>%
  bind_tf_idf(bigram, sentiment, n) %>%
  group_by(sentiment) %>%
  slice_max(tf_idf, n = 12, with_ties = FALSE) %>%
  ungroup()
write.csv(tfidf, file.path(TAB_DIR, "review_bigram_tfidf.csv"), row.names = FALSE)

p8 <- ggplot(tfidf, aes(tf_idf, reorder_within(bigram, tf_idf, sentiment), fill = sentiment)) +
  geom_col(show.legend = FALSE) +
  facet_wrap(~ sentiment, scales = "free") +
  scale_y_reordered() +
  scale_fill_manual(values = c("#D6604D", main_col)) +
  labs(title = "What customers write in positive and negative reviews",
       subtitle = paste0("Top word pairs by TF-IDF in a ", short_lab(nrow(reviews_txt)),
                         "-review random sample (3-star reviews left out)"),
       x = "TF-IDF score", y = NULL)
save_fig(p8, "fig08_review_text_tfidf.png", w = 10, h = 5.5)

# -------------------------------------------------------------
# Key numbers for the report
# -------------------------------------------------------------
ov <- read.csv(file.path(TAB_DIR, "dataset_overview.csv"))
key <- data.frame(
  metric = c("Raw reviews", "Ratings after cleaning + 5-core", "Customers after 5-core",
             "Products after 5-core", "Share of 5-star ratings (clean)", "Customers with one review (raw)",
             "Top 10% of products - share of ratings", "Heatmap cells filled (top 40 x 40)",
             "Review texts used for text mining"),
  value = c(format(ov$ratings[1], big.mark = ","), format(ov$ratings[2], big.mark = ","),
            format(ov$users[2], big.mark = ","), format(ov$products[2], big.mark = ","),
            pct(five_share), pct(one_review), pct(top10_share), pct(heat_fill),
            format(nrow(reviews_txt), big.mark = ",")))
print(key, row.names = FALSE)
write.csv(key, file.path(TAB_DIR, "eda_key_numbers.csv"), row.names = FALSE)
message("EDA finished. Figures are in ", FIG_DIR)
