# Movie & TV Product Recommendation System using ALS

**KD44103 Big Data Analytics – Group Assignment (Topic C: E-Commerce Recommendation System)**
Faculty of Computing and Informatics, Universiti Malaysia Sabah · Semester 1, 2026/2027

An end-to-end big data pipeline that recommends Movies & TV products (DVDs, Blu-rays and digital
videos) to Amazon customers. It streams 17.3 million JSON reviews into a SQL database, cleans and
explores them in R, and trains and compares five recommendation models in Apache Spark MLlib.

```
JSON files (.gz) ─► R: stream into SQLite (SQL) ─► R: clean + 5-core filter ─► R: EDA + text mining
                                                        │
                                                        ▼
                    R: result plots ◄─ Spark (Colab): parse metadata JSON, train and evaluate 5 models
```

## Results summary

| Model | RMSE | MAE | Precision@10 | Recall@10 | Coverage |
|---|---|---|---|---|---|
| Bias Baseline (mean + customer bias + product bias) | 1.0378 | 0.6909 | – | – | – |
| Popularity Baseline (most-rated products) | – | – | 0.47% | 2.58% | 0.01% |
| ALS Explicit (rank 10, regParam 0.5) | 1.1413 | 0.9349 | 0.00% | 0.00% | 0.27% |
| Hybrid (Baseline + ALS) | 1.0378 | 0.6906 | – | – | – |
| ALS Implicit (alpha 10) | – | – | 0.49% | 2.55% | 0.14% |

The simple Bias Baseline was hardest to beat for rating prediction. For top-10 recommendations,
ALS Implicit matched the Popularity Baseline on precision and recall while covering 14 times more
of the product catalogue.

## Data

Amazon Reviews 2023, **Movies_and_TV** category (McAuley Lab, UC San Diego):
<https://amazon-reviews-2023.github.io/>

| File | Rows | Data type | Used for |
|---|---|---|---|
| `Movies_and_TV.jsonl.gz` (2.23 GB) | 17,328,314 reviews | Semi-structured JSON + unstructured review text | Ratings, EDA, TF-IDF text mining |
| `meta_Movies_and_TV.jsonl.gz` (258 MB) | 748,224 products | Semi-structured (nested JSON) | Product titles, prices, formats, categories |
| `ratings` table / `ratings_5core.csv.gz` | 7,441,129 ratings | Structured | ALS training (made by script 01) |

**The data files are not included in this repository** because they are too large.
Download the `review` and `meta` files for Movies_and_TV from the website above
(or from Hugging Face: `McAuley-Lab/Amazon-Reviews-2023`, folders `raw/review_categories` and
`raw/meta_categories`). **Keep them compressed** – do not unzip the `.gz` files.

Citation: Hou, Y., Li, J., He, Z., Yan, A., Chen, X., & McAuley, J. (2024). Bridging language and items
for retrieval and recommendation. *arXiv:2403.03952*.

## Folder structure

```
BDA-AMAZON/
├── README.md
├── R/
│   ├── 00_setup.R             install R packages (run once)
│   ├── 01_ingest_sql.R        stream JSON into SQLite, clean, 5-core filter, export for Colab
│   ├── 02_eda_textmining.R    8 EDA figures + TF-IDF text mining on review text
│   └── 04_results_plots.R     3 result figures from the Spark output
├── notebook/
│   └── 03_spark_als.ipynb     Spark models and evaluation (run in Google Colab)
└── Output/
    ├── Figures/               our 11 result figures (PNG, 300 dpi)
    └── Tables/                our summary and result tables (CSV)
```

`Output/` holds the results from our own run. When you run the scripts yourself, they create a
new `outputs/` folder (with `figures/`, `tables/` and `for_colab/`) and a `data/` folder:
put the two downloaded `.jsonl.gz` files in `data/raw/` before running script 01.

## How to run

**You need:** R 4.x with RStudio, about 8 GB RAM and 5 GB free disk space, and a Google account for Colab.

| Step | Script | Where | Time |
|---|---|---|---|
| 1 | `R/00_setup.R` | RStudio | 2–5 min, once only |
| 2 | `R/01_ingest_sql.R` | RStudio | about 45 min |
| 3 | `R/02_eda_textmining.R` | RStudio | 5–15 min |
| 4 | `notebook/03_spark_als.ipynb` | Google Colab | about 60 min |
| 5 | `R/04_results_plots.R` | RStudio | 1 min |

1. **Put the data in place.** Create a folder `data/raw/` inside the project folder and copy
   `Movies_and_TV.jsonl.gz` and `meta_Movies_and_TV.jsonl.gz` into it.
2. **Set the working directory.** In RStudio: Session → Set Working Directory → Choose Directory →
   pick the project folder (the one with this README). Check with `getwd()`.
3. **Run the R scripts in order** by typing in the Console:
   ```r
   source("R/00_setup.R")
   source("R/01_ingest_sql.R")      # creates data/amazon_movies.db and outputs/for_colab/
   source("R/02_eda_textmining.R")  # creates figures 1-8
   ```
4. **Run the Spark notebook in Google Colab.**
   - In Google Drive, make a folder called `BDA_Amazon` directly in *My Drive*.
   - Upload 3 files into it: `outputs/for_colab/ratings_5core.csv.gz`, `outputs/for_colab/item_map.csv`
     and `data/raw/meta_Movies_and_TV.jsonl.gz`.
   - Open colab.research.google.com → Upload → `notebook/03_spark_als.ipynb`.
   - Click **Runtime → Run all** and allow Google Drive access.
     Tip: for a quick test, first set `SAMPLE_FRACTION = 0.05` in cell 3.
5. **Make the result figures.** Download the CSV files from `BDA_Amazon/outputs` in Google Drive into
   `outputs/tables/`, then run:
   ```r
   source("R/04_results_plots.R")   # creates figures 9-11
   ```

## What each step does

- **Ingestion and storage (script 01):** reads the 2.23 GB review file in pages of 50,000 JSON records,
  so it never has to fit in memory, and appends each page to the SQLite table `reviews_raw`.
  A random 1% of review texts is kept in `review_text_sample`, and the product metadata is
  flattened into a `products` table.
- **Cleaning (script 01):** checks for missing IDs and invalid ratings, removes 169,795 duplicate
  customer–product reviews (keeping the earliest), and applies 5-core filtering (7 rounds), which
  leaves 7,441,129 ratings from 657,203 customers on 197,943 products. Customers and products are
  given integer IDs (`uid`, `iid`) for Spark. Every step is logged in `outputs/tables/cleaning_summary.csv`.
- **EDA and text mining (script 02):** counting is done with SQL queries; R draws 8 figures and
  scores word pairs in positive and negative reviews with TF-IDF.
- **Modelling (notebook 03):** Spark reads the nested metadata JSON directly. 50% of customers are
  sampled (3,545,687 ratings) and split 70/10/20 into train, validation and test sets.
  Five models are compared: Bias Baseline, Popularity Baseline, ALS Explicit, Hybrid (Baseline + ALS)
  and ALS Implicit. ALS Explicit is tuned over rank {10, 30} × regParam {0.1, 0.5, 1.0}.
  Similar products are also found with cosine and Jaccard similarity (`similar_products.csv`).
- **Evaluation:** RMSE and MAE for rating prediction; Precision@10, Recall@10 and catalogue coverage
  for top-10 lists on 5,000 test customers (a test rating of 4 or 5 counts as relevant).

## Figures

All figures are in `Output/Figures/`.

| File | Report figure | Shows |
|---|---|---|
| `fig01_rating_distribution.png` | 4.1 | Star ratings before and after cleaning |
| `fig02_reviews_per_year.png` | 4.2 | Review volume over time |
| `fig03_customer_activity.png` | 4.3 | Reviews per customer and the 5-core cut-off |
| `fig04_product_long_tail.png` | 4.4 | Share of ratings going to the most popular products |
| `fig05_verified_purchase.png` | 4.5 | Ratings of verified buyers vs other reviewers |
| `fig06_price_vs_rating.png` | 4.6 | Mean rating by price band |
| `fig07_user_item_heatmap.png` | 4.7 | Customer–product interaction pattern (40 × 40) |
| `fig08_review_text_tfidf.png` | 4.8 | Word pairs typical of positive and negative reviews |
| `fig09_als_tuning.png` | 4.9 | ALS validation RMSE by rank and regParam |
| `fig11_prediction_accuracy.png` | 4.10 | Predicted vs actual ratings |
| `fig10_ranking_metrics.png` | 4.11 | Precision@10, recall@10 and coverage by model |

## Common problems

| Problem | Fix |
|---|---|
| `File not found` in script 01 | Check the working directory with `getwd()` and that both `.gz` files are in `data/raw/` |
| `Permission denied` when saving a CSV or PNG | Close the file in Excel or the photo viewer, then run again |
| Colab: `COLUMN_ALREADY_EXISTS` when reading the metadata | Already handled in cell 7 (`spark.sql.caseSensitive = true`) |
| Colab runs out of memory | Lower `SAMPLE_FRACTION` in cell 3, e.g. to 0.30 |
| Colab cannot find the input files | The folder must be `My Drive/BDA_Amazon`, with the 3 files directly inside it |

## Team

| Name | Matric No. |
|---|---|
| Nabila binti Gotimus | BI23110288 |
| Chrisandra Busak Christopher | BI23110160 |
| Julaika Ang | BI23110168 |
| Farhani binti Syamsuddin | BI23110050 |

Lecturer: Dr. Farasyazillah Yahya

## AI usage

The code in this repository was written with help from an AI assistant (Claude, Anthropic) and is
labelled `AI-assisted (Claude), 2026-12-06` at the top of each file. All members reviewed, ran and
can explain the code.
