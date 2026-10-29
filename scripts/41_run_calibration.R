# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-07 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/41_run_calibration.R
# =============================================================================
# Run every combination folder of a calibration and rank them against observed
# yields -> recommendations.csv/.xlsx (best coefficient set first).
#
#   Rscript scripts/41_run_calibration.R <crop> <calibration_dir> <obs_csv> <weather_dir>
#
# Example:
#   Rscript scripts/41_run_calibration.R Maize project/Maize/calibration \
#       ../Obs_data/Combined_Country_harvst_spam_WA.csv ../Weather/W5E5

args <- commandArgs(trailingOnly = TRUE)
crop        <- if (length(args) >= 1) args[1] else stop("crop required")
calib_dir   <- if (length(args) >= 2) args[2] else stop("calibration dir required")
obs_csv     <- if (length(args) >= 3) args[3] else stop("observations csv required")
weather_dir <- if (length(args) >= 4) args[4] else "../Weather/W5E5"

this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))
source(file.path(root, "R", "pipeline.R")); load_autocal(file.path(root, "R"))
source(file.path(root, "R", "observations_prep.R"))

registry <- load_crops(file.path(root, "config", "crops.csv"))
meta <- crop_meta(registry, crop)

od <- prepare_observations(obs_csv, crop, agg = "mean")
obs <- data.frame(GridID = od$GridID, yield_obs = od$yield_obs, stringsAsFactors = FALSE)

rank <- run_calibration(calib_dir, meta, weather_dir, obs)
cat("\n=== Best combinations (lowest RMSE vs observed) ===\n")
show <- intersect(c("combo_id", "ingeno", "rmse"), names(rank))
print(utils::head(rank[, show], 10), row.names = FALSE)
cat("\nFull ranking + coefficients: ", file.path(calib_dir, "recommendations.csv"), "\n")
