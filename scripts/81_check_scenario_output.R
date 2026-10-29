# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-11 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/81_check_scenario_output.R
# =============================================================================
# CHECK THE SCENARIO ENSEMBLE OUTPUT (2026-10-11): one line per (scenario, realization, crop) file.
# Confirms the years really are the weather years (the two-digit-year reading), that every grid cell
# of the provinces came back, and shows the mean yield per decade so scenario differences are visible.
#
#   Rscript scripts/81_check_scenario_output.R <PKG_ROOT> [results_root=results_scen] [crops]
#
# Writes <results_root>/scenario_output_check.csv (one row per file).

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 1) stop("usage: Rscript scripts/81_check_scenario_output.R <PKG_ROOT> [results_root=results_scen] [crops]")
ROOT <- file.path(normalizePath(args[1]), if (length(args) >= 2) args[2] else "results_scen")
ONLY <- if (length(args) >= 3 && nzchar(args[3])) strsplit(args[3], ",")[[1]] else NULL
fs <- list.files(ROOT, pattern = "_simulated_grid_year[.]csv[.]gz$", recursive = TRUE, full.names = TRUE)
if (!length(fs)) stop("no *_simulated_grid_year.csv.gz found under ", ROOT)
rows <- list()
for (f in fs) {
  p <- strsplit(substr(f, nchar(ROOT) + 2L, nchar(f)), "/", fixed = TRUE)[[1]]   # scenario/realization/crop/file
  scen <- p[1]; real <- p[2]; crop <- p[3]
  if (!is.null(ONLY) && !crop %in% ONLY) next
  d <- utils::read.csv(gzfile(f), stringsAsFactors = FALSE)
  ok <- is.finite(d$sim) & d$sim > 0
  dec <- if (any(ok)) tapply(d$sim[ok], 10 * (d$Year[ok] %/% 10), mean) else numeric(0)
  rows[[length(rows) + 1L]] <- data.frame(scenario = scen, realization = real, crop = crop, rows = nrow(d), grids = length(unique(d$GridID)),
    provinces = length(unique(d$region)), year_min = min(d$Year), year_max = max(d$Year), years = length(unique(d$Year)),
    share_valid = round(mean(ok), 3), mean_yield = round(mean(d$sim[ok])),
    decade_means = paste(sprintf("%ds:%d", as.integer(names(dec)), round(dec)), collapse = " "), stringsAsFactors = FALSE)
}
r <- do.call(rbind, rows); utils::write.csv(r, file.path(ROOT, "scenario_output_check.csv"), row.names = FALSE)
print(r[, c("scenario", "realization", "crop", "grids", "provinces", "year_min", "year_max", "years", "share_valid", "mean_yield")], row.names = FALSE)
cat("\nfiles:", nrow(r), "| distinct year ranges:", paste(unique(paste(r$year_min, r$year_max, sep = "-")), collapse = ", "),
    "| grid counts:", paste(sort(unique(r$grids)), collapse = ", "), "\n")
for (i in seq_len(min(nrow(r), 4))) cat(sprintf("  %s/%s/%s decade means (kg/ha): %s\n", r$scenario[i], r$realization[i], r$crop[i], r$decade_means[i]))
