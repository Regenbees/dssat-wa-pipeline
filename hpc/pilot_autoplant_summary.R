# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-30
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/pilot_autoplant_summary.R
# =============================================================================
# Summary of the automatic-planting pilot (job_pilot_autoplant.sbatch): for every variant, how the seasons were planted
# (by the soil condition, forced on the last day of the window, not planted), the planting day, failed seasons, and the
# accuracy against the reported yield (same observations and outlier rule as the calibration).
#   Rscript scripts/pilot_autoplant_summary.R <package root>
# Writes results_pilot_autoplant/PILOT_SUMMARY.txt, pilot_summary.csv, pilot_planting_by_country.csv.
args <- commandArgs(trailingOnly = TRUE)
PKG <- if (length(args)) normalizePath(args[1]) else "."
CROP <- "Maize"
source(file.path(PKG, "scripts", "hpc_common.R"))
ROOT <- file.path(PKG, "results_pilot_autoplant")
VARIANTS <- c(fixed_date = "", forced_only = "", auto_20pct_10cm = "", auto_10pct_5cm = "", auto_20pct_10cm_wb = "sowing_window_combined.csv")
win_of <- function(file) {
  z <- if (nzchar(file)) { w <- utils::read.csv(file.path(IN, "sowing", file), stringsAsFactors = FALSE); w[w$crop == CROP, ] } else wv
  z[, c("GridID", "first_doy", "last_doy")]
}
obs <- load_obs()
reg <- adm[, c("GridID", "country_shp", "region")]

rows <- list(); bycty <- list(); seasons <- list()
for (v in names(VARIANTS)) {
  dirs <- list.dirs(file.path(ROOT, v, CROP, "summary_out"), recursive = FALSE)
  if (!length(dirs)) { message("no output for ", v); next }
  s <- collect_rows(dirs, "HWAM")
  w <- win_of(VARIANTS[[v]])
  s <- merge(s, w, by = "GridID", all.x = TRUE)
  s <- merge(s, reg, by = "GridID", all.x = TRUE)
  # (fixed 2026-10-31: the fixed-date test was a single value inside ifelse(), which returned one class for all seasons)
  s$how <- if (v == "fixed_date") ifelse(is.finite(s$PDOY), "fixed_date", "not_planted") else
           ifelse(!is.finite(s$PDOY), "not_planted", ifelse(s$PDOY >= s$last_doy, "forced_last_day", "by_condition"))
  s$failed <- !is.finite(s$sim) | s$sim <= 0
  seasons[[v]] <- data.frame(variant = v, s[, c("GridID", "Year", "PDOY", "sim")])
  m <- merge(s[is.finite(s$sim), ], obs[, c("GridID", "Year", "yield")], by = c("GridID", "Year"))
  pooled <- metrics_of(m$sim, m$yield)
  dcell <- vapply(split(m, m$GridID), function(z) if (nrow(z) >= 8) metrics_of(z$sim, z$yield)[["d"]] else NA_real_, 0)
  dprov <- vapply(split(m, m$region), function(z) if (nrow(z) >= 8) metrics_of(z$sim, z$yield)[["d"]] else NA_real_, 0)
  n <- nrow(s)
  rows[[v]] <- data.frame(variant = v, seasons = n,
    pct_by_condition = 100 * mean(s$how == "by_condition"), pct_forced = 100 * mean(s$how == "forced_last_day"),
    pct_not_planted = 100 * mean(s$how == "not_planted"), pct_failed = 100 * mean(s$failed),
    mean_days_after_window_start = mean(s$PDOY - s$first_doy, na.rm = TRUE), mean_planting_doy = mean(s$PDOY, na.rm = TRUE),
    mean_sim_kg = mean(s$sim[!s$failed]), pairs = nrow(m), mean_sim_matched = mean(m$sim), mean_obs_matched = mean(m$yield),
    d_pooled = pooled[["d"]], r_pooled = pooled[["r"]], NSE_pooled = pooled[["NSE"]], nRMSE_pooled = pooled[["nRMSE"]],
    d_median_cell = stats::median(dcell, na.rm = TRUE), d_median_province = stats::median(dprov, na.rm = TRUE),
    stringsAsFactors = FALSE)
  bycty[[v]] <- do.call(rbind, lapply(split(s, s$country_shp), function(z) data.frame(variant = v, country = z$country_shp[1],
    seasons = nrow(z), pct_by_condition = round(100 * mean(z$how == "by_condition"), 1), pct_forced = round(100 * mean(z$how == "forced_last_day"), 1),
    pct_failed = round(100 * mean(z$failed), 1), mean_planting_doy = round(mean(z$PDOY, na.rm = TRUE)), mean_sim_kg = round(mean(z$sim[!z$failed])))))
}
res <- do.call(rbind, rows); cty <- do.call(rbind, bycty)
utils::write.csv(res, file.path(ROOT, "pilot_summary.csv"), row.names = FALSE)
utils::write.csv(cty, file.path(ROOT, "pilot_planting_by_country.csv"), row.names = FALSE)
gz <- gzfile(file.path(ROOT, "pilot_seasons.csv.gz"), "w"); utils::write.csv(do.call(rbind, seasons), gz, row.names = FALSE); close(gz)

out <- file.path(ROOT, "PILOT_SUMMARY.txt"); sink(out)
cat("Automatic-planting pilot, Maize, W5E5 1979-2017, best parameters of every province (Ponraj, ", format(Sys.Date()), ")\n\n", sep = "")
p <- res; num <- vapply(p, is.numeric, TRUE); p[num] <- lapply(p[num], function(x) round(x, 3))
print(p[, c("variant", "seasons", "pct_by_condition", "pct_forced", "pct_not_planted", "pct_failed", "mean_days_after_window_start", "mean_planting_doy")], row.names = FALSE)
cat("\n"); print(p[, c("variant", "pairs", "mean_sim_matched", "mean_obs_matched", "d_pooled", "r_pooled", "NSE_pooled", "nRMSE_pooled", "d_median_cell", "d_median_province")], row.names = FALSE)
cat("\nChecks:\n")
if ("forced_only" %in% res$variant) cat(sprintf("  forced_only: %.1f %% of seasons forced on the last day (must be 100 %%: forced planting works)\n", res$pct_forced[res$variant == "forced_only"]))
cat("  pct_not_planted must be 0 for every PLANT=F variant.\n")
cat("  A large pct_forced in auto_* means the window or the conditions are too strict.\n\nBy country: pilot_planting_by_country.csv\n")
sink(); cat(readLines(out), sep = "\n")
