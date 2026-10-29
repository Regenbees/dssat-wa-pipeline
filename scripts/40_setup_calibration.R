# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-07 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/40_setup_calibration.R
# =============================================================================
# Set up a calibration: generate coefficient combinations and one FileX folder
# per combination (sharing the crop's cultivar file + grid/weather/soil data).
#
#   Rscript scripts/40_setup_calibration.R <crop> <project_crop_dir> [out_dir] \
#           [method] [n] [year] [max_grids]
#
# Example:
#   Rscript scripts/40_setup_calibration.R Maize project/Maize \
#           project/Maize/calibration lhs 200 2000

args <- commandArgs(trailingOnly = TRUE)
crop     <- if (length(args) >= 1) args[1] else stop("crop required")
crop_dir <- if (length(args) >= 2) args[2] else stop("project crop dir required")
out_dir  <- if (length(args) >= 3) args[3] else file.path(crop_dir, "calibration")
method   <- if (length(args) >= 4) args[4] else "lhs"
n        <- if (length(args) >= 5) as.integer(args[5]) else 200L
year     <- if (length(args) >= 6) as.integer(args[6]) else 2000L
maxg     <- if (length(args) >= 7) as.integer(args[7]) else NA

this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))
source(file.path(root, "R", "pipeline.R")); load_autocal(file.path(root, "R"))

registry <- load_crops(file.path(root, "config", "crops.csv"))
meta <- crop_meta(registry, crop)
res <- setup_calibration(crop, meta, crop_dir, out_dir,
  opts = list(method = method, n = n, year = year,
              max_grids = if (is.na(maxg)) NULL else maxg))

cat("\nEach combo_XXXX/ folder is an independent FileX set (same cultivar file &\n")
cat("grid data). Run them (locally or one-per-HPC-job), collect Summary.OUT, and\n")
cat("rank by fit vs observed to pick the calibrated coefficients.\n")
cat("Combinations table:", file.path(out_dir, "combinations.csv"), "\n")
