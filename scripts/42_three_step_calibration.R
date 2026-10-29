# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-08 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/42_three_step_calibration.R
# =============================================================================
# Three-step calibration for one crop over ALL grids:
#   Step 1  recommended cultivar per country (each cultivar on its own country)
#   Step 2  every cultivar everywhere -> best cultivar per country
#   Step 3  coefficient combinations within the cultivar range -> ranked
# Writes recommendations.xlsx (a sheet per step) + step*.csv.
#
#   Rscript scripts/42_three_step_calibration.R <crop> <project_crop_dir> \
#           <obs_csv> <weather_dir> [n_combos] [year] [out_dir]

args <- commandArgs(trailingOnly = TRUE)
crop     <- if (length(args) >= 1) args[1] else stop("crop required")
crop_dir <- if (length(args) >= 2) args[2] else stop("project crop dir required")
obs_csv  <- if (length(args) >= 3) args[3] else stop("observations csv required")
wdir     <- if (length(args) >= 4) args[4] else "../Weather/W5E5"
ncomb    <- if (length(args) >= 5) as.integer(args[5]) else 200L
year     <- if (length(args) >= 6) as.integer(args[6]) else 2000L
out_dir  <- if (length(args) >= 7) args[7] else file.path(crop_dir, "calibration")

this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))
source(file.path(root, "R", "pipeline.R")); load_autocal(file.path(root, "R"))
source(file.path(root, "R", "observations_prep.R"))

registry <- load_crops(file.path(root, "config", "crops.csv"))
meta <- crop_meta(registry, crop)
cultivars_long <- utils::read.csv(file.path(root, "data/coefficients/cultivars.csv"),
                                  stringsAsFactors = FALSE)
od <- prepare_observations(obs_csv, crop, agg = "mean")
obs <- data.frame(GridID = od$GridID, yield_obs = od$yield_obs, country = od$country,
                  stringsAsFactors = FALSE)

res <- three_step_calibration(crop, meta, crop_dir, wdir, obs, cultivars_long, out_dir,
                              opts = list(n = ncomb, year = year))

cat("\n=== Step 1: recommended cultivar per country ===\n"); print(res$step1, row.names = FALSE)
cat("\n=== Step 2: best cultivar per country (everywhere) ===\n"); print(res$step2, row.names = FALSE)
cat("\n=== Step 3: top calibrated combinations ===\n"); print(utils::head(res$step3, 10), row.names = FALSE)
cat("\nReports:", file.path(out_dir, "recommendations.xlsx"), "\n")
