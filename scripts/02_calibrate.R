# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/02_calibrate.R
# =============================================================================
# Run the full automated loop: baseline + every sampled parameter set, logging a
# validation history and writing the best-scoring parameters.
#
#   Rscript scripts/02_calibrate.R [config/config.yaml]

args <- commandArgs(trailingOnly = TRUE)
config_path <- if (length(args) >= 1) args[1] else "config/config.yaml"

this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))

source(file.path(root, "R", "pipeline.R"))
load_autocal(file.path(root, "R"))

cfg <- load_config(config_path)

cat(sprintf("Method: %s | objective: %s\n", cfg$method, cfg$objective))
best <- run_pipeline(cfg, include_baseline = TRUE, verbose = TRUE)

cat("\n=== Calibration complete ===\n")
cat("History : ", cfg$history_csv, "\n")
cat("Best set: ", cfg$best_json, "\n")
