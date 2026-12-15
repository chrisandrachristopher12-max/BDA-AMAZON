# =============================================================
# 04_results_plots.R  -  Plots of the Spark ALS results
# Project : Movie & TV Product Recommendation System using ALS
#           (Amazon Reviews 2023, Movies_and_TV category)
# AI-assisted (Claude), 2026-12-06
#
# Needs: the CSV files saved by notebooks/03_spark_als.ipynb
#        (download them from Google Drive: BDA_Amazon/outputs)
#        and put them in outputs/tables/
# Makes: fig09 - fig11 in outputs/figures
# Titles are written from the results, so they stay correct for your run.
# =============================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(tidyr)
  library(ggplot2)
  library(scales)
})

TAB_DIR <- "outputs/tables"
FIG_DIR <- "outputs/figures"
dir.create(FIG_DIR, recursive = TRUE, showWarnings = FALSE)

needed <- c("als_tuning_results.csv", "model_comparison.csv", "test_predictions_sample.csv")
missing <- needed[!file.exists(file.path(TAB_DIR, needed))]
if (length(missing) > 0) {
  stop("Missing: ", paste(missing, collapse = ", "),
       "\nDownload them from Google Drive (BDA_Amazon/outputs) into ", TAB_DIR)
}

tuning  <- read.csv(file.path(TAB_DIR, "als_tuning_results.csv"))
compare <- read.csv(file.path(TAB_DIR, "model_comparison.csv"), check.names = FALSE)
preds   <- read.csv(file.path(TAB_DIR, "test_predictions_sample.csv"))

main_col <- "#2C7FB8"
theme_set(theme_minimal(base_size = 12) +
            theme(plot.title = element_text(face = "bold"),
                  plot.subtitle = element_text(colour = "grey35"),
                  panel.grid.minor = element_blank()))
save_fig <- function(plot, name, w = 8, h = 5) {
  ggsave(file.path(FIG_DIR, name), plot, width = w, height = h, dpi = 300, bg = "white")
  message("Saved ", name)
}

# -------------------------------------------------------------
# Figure 9 - ALS tuning: validation RMSE for each rank and regParam
# -------------------------------------------------------------
best <- tuning[which.min(tuning$val_rmse), ]
p9 <- ggplot(tuning, aes(factor(rank), val_rmse, colour = factor(regParam), group = factor(regParam))) +
  geom_line(linewidth = 1) +
  geom_point(size = 3) +
  geom_text(aes(label = sprintf("%.4f", val_rmse)), vjust = -1, size = 3.2, show.legend = FALSE) +
  scale_colour_manual(values = c("#9ECAE1", "#08519C", "#FD8D3C", "#31A354")[seq_along(unique(tuning$regParam))],
                      name = "regParam") +
  scale_y_continuous(expand = expansion(mult = c(0.1, 0.2))) +
  labs(title = sprintf("Best ALS setting: rank = %d, regParam = %s", best$rank, best$regParam),
       subtitle = "Validation RMSE for each hyperparameter combination (lower is better)",
       x = "Rank (number of latent factors)", y = "Validation RMSE")
save_fig(p9, "fig09_als_tuning.png")

# -------------------------------------------------------------
# Figure 10 - Top-K quality: precision@K, recall@K, coverage
# -------------------------------------------------------------
k_col <- grep("^precision_at_", names(compare), value = TRUE)
K <- sub("precision_at_", "", k_col)
rank_long <- compare %>%
  filter(!is.na(.data[[k_col]])) %>%
  select(model, all_of(c(k_col, paste0("recall_at_", K), "coverage"))) %>%
  pivot_longer(-model, names_to = "metric", values_to = "value") %>%
  mutate(metric = recode(metric,
                         !!k_col := paste0("Precision@", K),
                         !!paste0("recall_at_", K) := paste0("Recall@", K),
                         coverage = "Catalogue coverage"),
         metric = factor(metric, levels = c(paste0("Precision@", K), paste0("Recall@", K), "Catalogue coverage")),
         model = sub(" \\(", "\n(", model))

top_prec <- compare$model[which.max(compare[[k_col]])]
p10 <- ggplot(rank_long, aes(value, model, fill = model)) +
  geom_col(show.legend = FALSE) +
  geom_text(aes(label = percent(value, accuracy = 0.1)), hjust = -0.1, size = 3.2) +
  facet_wrap(~ metric, scales = "free_x") +
  scale_x_continuous(labels = percent, expand = expansion(mult = c(0, 0.35))) +
  scale_fill_manual(values = c("#9ECAE1", "#08519C", "#FD8D3C", "#31A354")) +
  labs(title = paste0(sub(" \\(.*", "", top_prec), " gives the most accurate top-", K, " lists"),
       subtitle = paste0("Ranking quality on held-out test ratings; a test rating of 4 or more counts as relevant.\n",
                         "Coverage = share of the product catalogue that appears in any recommendation list."),
       x = NULL, y = NULL) +
  theme(panel.spacing.x = unit(1.5, "lines"))
save_fig(p10, "fig10_ranking_metrics.png", w = 10, h = 4.8)

# -------------------------------------------------------------
# Figure 11 - Rating prediction accuracy: ALS vs bias baseline
# -------------------------------------------------------------
rmse_tbl  <- compare %>% filter(!is.na(rmse)) %>% arrange(rmse)
best_rmse <- rmse_tbl[1, ]
bias_rmse <- rmse_tbl$rmse[grepl("Bias", rmse_tbl$model)][1]
better <- paste0(sub(" \\(.*|:.*", "", best_rmse$model), " gives the most accurate rating predictions")
rmse_text <- paste(sprintf("%s %.4f", sub(" \\(.*", "", rmse_tbl$model), rmse_tbl$rmse), collapse = "; ")

pred_long <- preds %>%
  select(rating, `ALS explicit` = als_pred, `Bias baseline` = bias_pred,
         any_of(c(`Hybrid: baseline + ALS` = "hybrid_pred"))) %>%
  pivot_longer(-rating, names_to = "model", values_to = "prediction")

p11 <- ggplot(pred_long, aes(factor(rating), prediction, fill = model)) +
  geom_boxplot(outlier.shape = NA, width = 0.7, position = position_dodge(0.85)) +
  geom_line(data = data.frame(rating = sort(unique(preds$rating))),
            aes(factor(rating), rating, group = 1), inherit.aes = FALSE,
            linetype = "dashed", colour = "grey40") +
  scale_fill_manual(values = c("Bias baseline" = "#C6DBEF", "ALS explicit" = "#6BAED6",
                               "Hybrid: baseline + ALS" = "#08519C"), name = NULL) +
  coord_cartesian(ylim = range(preds$rating)) +
  labs(title = better,
       subtitle = paste0("Predicted vs actual test ratings (sample). Dashed line = perfect prediction.\nTest RMSE: ",
                         rmse_text, "."),
       x = "Actual rating", y = "Predicted rating") +
  theme(legend.position = "top")
save_fig(p11, "fig11_prediction_accuracy.png", w = 9, h = 5.5)

print(compare, row.names = FALSE)
message("Result plots finished.")
