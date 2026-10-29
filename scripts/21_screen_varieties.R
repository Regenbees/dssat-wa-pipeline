# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/21_screen_varieties.R
# =============================================================================
# Variety screening: run every known variety of a crop across the grids and
# report the best-fitting variety per country (and grid/region/country metrics).
#
#   Rscript scripts/21_screen_varieties.R <crop> <year> <weather_dir> \
#           [obs_csv] [source] [max_grids] [out_dir]
#
# Example:
#   Rscript scripts/21_screen_varieties.R Maize 2000 ../Weather/W5E5 \
#       ../Obs_data/Combined_Country_harvst_spam_WA.csv all 60 results/screen

args <- commandArgs(trailingOnly = TRUE)
crop        <- if (length(args) >= 1) args[1] else stop("crop required")
year        <- if (length(args) >= 2) as.integer(args[2]) else stop("year required")
weather_dir <- if (length(args) >= 3) args[3] else "../Weather/W5E5"
obs_csv     <- if (length(args) >= 4) args[4] else "../Obs_data/Combined_Country_harvst_spam_WA.csv"
source_sel  <- if (length(args) >= 5 && args[5] != "all") strsplit(args[5], ",")[[1]] else NULL
max_grids   <- if (length(args) >= 6) as.integer(args[6]) else NA
out_dir     <- if (length(args) >= 7) args[7] else "results/screen"

this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))
source(file.path(root, "R", "pipeline.R")); load_autocal(file.path(root, "R"))
source(file.path(root, "R", "observations_prep.R"))
source(file.path(root, "R", "grid_database_build.R"))

registry  <- load_crops(file.path(root, "config", "crops.csv"))
meta      <- crop_meta(registry, crop)
cultivars <- load_cultivars(file.path(root, "data/coefficients/cultivars.csv"))

obs_df <- prepare_observations(obs_csv, crop, source = source_sel, agg = "mean")
res    <- grid_db_from_observations(obs_df, crop, meta, year = year)
db  <- res$db; obsA <- res$obs
if (!is.na(max_grids) && nrow(db) > max_grids) {
  keep <- seq_len(max_grids); db <- db[keep, ]; obsA <- obsA[keep, ]
}

work_root <- file.path(tempdir(), paste0("screen_", crop))
sc <- screen_varieties(crop, meta, db, obsA, cultivars,
                       weather_dir = weather_dir, work_root = work_root)

dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
utils::write.csv(sc$country_variety, file.path(out_dir, sprintf("%s_country_variety.csv", crop)), row.names = FALSE)
utils::write.csv(sc$best_by_country, file.path(out_dir, sprintf("%s_best_by_country.csv", crop)), row.names = FALSE)

cat(sprintf("\n=== %s: best variety per country (by RMSE vs observed) ===\n", crop))
print(sc$best_by_country, row.names = FALSE)

# multi-scale check for the best variety overall (lowest grid RMSE)
best_ing <- sc$country_variety$variety[which.min(sc$country_variety$rmse)]
sy <- sc$sim[sc$sim$variety == best_ing, c("GridID", "sim")]
cat(sprintf("\n=== grid / region / country metrics for '%s' ===\n", best_ing))
print(metrics_by_scale(sy, obsA), row.names = FALSE)
cat("\nWritten to:", out_dir, "\n")
