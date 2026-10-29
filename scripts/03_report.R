# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/03_report.R
# =============================================================================
# Summarise a validation history: rank simulations by the objective and print
# the top performers, then write a ranked copy alongside the history.
#
#   Rscript scripts/03_report.R [config/config.yaml] [top_n]

args <- commandArgs(trailingOnly = TRUE)
config_path <- if (length(args) >= 1) args[1] else "config/config.yaml"
top_n <- if (length(args) >= 2) as.integer(args[2]) else 10L

this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))

source(file.path(root, "R", "pipeline.R"))
load_autocal(file.path(root, "R"))

cfg <- load_config(config_path)
if (!file.exists(cfg$history_csv))
  stop(sprintf("No history at %s. Run scripts/02_calibrate.R first.", cfg$history_csv))

h <- utils::read.csv(cfg$history_csv, stringsAsFactors = FALSE, check.names = FALSE)
if (!"objective" %in% names(h)) stop("History has no 'objective' column.")

higher_better <- isTRUE(HIGHER_IS_BETTER[[cfg$objective]])
ord <- order(h$objective, decreasing = higher_better, na.last = TRUE)
if (cfg$objective == "mbe") ord <- order(abs(h$objective), na.last = TRUE)
ranked <- h[ord, ]

ranked_path <- sub("\\.csv$", "_ranked.csv", cfg$history_csv)
utils::write.csv(ranked, ranked_path, row.names = FALSE)

cat(sprintf("\nTop %d parameter sets by %s (best first):\n\n", top_n, cfg$objective))
param_names <- vapply(cfg$parameters, function(p) p$name, character(1))
show_cols <- intersect(c("iteration", "label", param_names, "objective"), names(ranked))
print(utils::head(ranked[, show_cols], top_n), row.names = FALSE)

cat("\nRanked history written to:", ranked_path, "\n")
cat("Best parameters (JSON)  :", cfg$best_json, "\n")
