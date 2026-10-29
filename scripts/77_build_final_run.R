# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-20 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/77_build_final_run.R
# =============================================================================
# FINAL PRODUCTION RUN, STEP 1: build the run database (2026-10-08).
# One run per province, each with its FINALIZED genetic coefficients (the
# literature-constrained sets from 75_literature_refine.R, table "litfinal"),
# simulated on that province's own grid cells for every year. Re-simulating the
# chosen sets in one clean run gives one consistent Summary.OUT per province, the
# basis of the final rasters, the validation metrics and the report - and it
# doubles as a reproducibility check against the metrics the sets earned during
# calibration.
#
#   Rscript scripts/77_build_final_run.R <PKG_ROOT> [crops] [--table=litfinal]
#
# Reads : calibration_db/<Crop>_<table>_best_per_region.csv  (one row per province: coefficients + calibration-stage metrics)
#         calibration_db/<Crop>_calibration_db.csv           (model / yield column)
# Writes: calibration_db/<Crop>_final_run_db.csv            the runs (same layout as the refinement designs, so the
#                                                           same hpc_run_iterations.R code path is used)
#         calibration_db/<Crop>_finalrun_best_per_region.csv winner table of the NEW runs (read by hpc_rasterize_best.R with
#                                                           FINAL_TABLE=finalrun and by 77_final_validation.R); keeps origin_run_id
#                                                           and the calibration-stage metrics for the comparison
# Run outputs will land in results_finalrun/<Crop>/ (set RESULTS_DIR=results_finalrun when simulating).

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/77_build_final_run.R <PKG_ROOT> [crops] [--table=litfinal]")
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
PKG_ROOT <- normalizePath(pos[1])
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL
TABLE <- getarg("table", "litfinal")
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum"); if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)
MODEL <- c(Maize = "MZCER048", Rice = "RICER048", Sorghum = "SGCER048", PearlMillet = "MLCER048", Cassava = "CSYCA048")
YIELD_COL <- c(Maize = "HWAM", Rice = "HWAM", Sorghum = "HWAM", PearlMillet = "HWAM", Cassava = "HWAHF")
KNOWN_MGMT <- c("fert_abs_kg", "density_pct", "rue_pct", "sow_offset", "harvest_dap", "fert_factor")
META_COLS <- c("crop", "region", "final_round", "final_run_id", "origin_run_id", "round1_run_id", "round2_run_id", "d", "r", "MAE", "nRMSE", "summary_out_dir")
adm <- utils::read.csv(file.path(PKG_ROOT, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE)
region_grid_ids <- lapply(split(adm$GridID, adm$region), paste, collapse = ",")

for (crop in CROPS) {
  ff <- file.path(PKG_ROOT, "calibration_db", sprintf("%s_%s_best_per_region.csv", crop, TABLE))
  if (!file.exists(ff)) ff <- file.path(PKG_ROOT, "calibration_db", "lit", sprintf("%s_%s_best_per_region.csv", crop, TABLE))   # the literature loop writes its final tables here
  if (!file.exists(ff)) { message(sprintf("%-12s no %s - skipping", crop, basename(ff))); next }
  fin <- utils::read.csv(ff, stringsAsFactors = FALSE)
  params <- setdiff(names(fin), c(META_COLS, "irr_mode"))   # irr_mode (rice irrigation choice, 92_irrigation_recalibration.R) is a management column, not a coefficient
  fin <- fin[order(fin$region), ]
  miss <- setdiff(fin$region, names(region_grid_ids))
  if (length(miss)) { message(sprintf("%-12s %d province(s) have no grids in grid_admin_lookup and are skipped: %s", crop, length(miss), paste(head(miss, 5), collapse = ", "))); fin <- fin[!fin$region %in% miss, ] }
  n <- nrow(fin)
  df <- data.frame(source = "final_run", cultivar_code = sprintf("F%04d", seq_len(n)),
                   cultivar_name = sprintf("final %s", fin$region), stringsAsFactors = FALSE)
  df <- cbind(df, fin[, params, drop = FALSE])           # EXACT values - no rounding
  for (p in KNOWN_MGMT) if (!(p %in% names(df))) df[[p]] <- NA_real_
  if (anyNA(df$fert_factor)) { message(sprintf("  %s: fert_factor missing for %d province(s) - using 1 (base fertiliser)", crop, sum(is.na(df$fert_factor)))); df$fert_factor[is.na(df$fert_factor)] <- 1 }
  df$fert_level <- ifelse(df$fert_factor < 1, "minus", ifelse(df$fert_factor > 1, "plus", "base"))
  df$fert_scale_pct <- round((df$fert_factor - 1) * 100)
  df$sow_label <- ifelse(df$sow_offset == 0, "nominal", sprintf("nominal %+dd", round(df$sow_offset)))
  df$region <- fin$region
  df$target_grid_ids <- unname(unlist(region_grid_ids[fin$region]))
  rid <- sprintf("%s_F_%03d", substr(crop, 1, 2), seq_len(n))
  df <- cbind(data.frame(run_id = rid, crop = crop, model = MODEL[[crop]], yield_col = YIELD_COL[[crop]], stringsAsFactors = FALSE), df)
  if ("irr_mode" %in% names(fin)) df$irr_mode <- fin$irr_mode   # appended AFTER fert_level: the run script reads the columns before it as coefficients
  utils::write.csv(df, file.path(PKG_ROOT, "calibration_db", sprintf("%s_final_run_db.csv", crop)), row.names = FALSE)

  win <- data.frame(crop = crop, region = fin$region, final_round = fin$final_round, final_run_id = rid, origin_run_id = fin$final_run_id,
                    d = fin$d, r = fin$r, MAE = fin$MAE, nRMSE = fin$nRMSE, summary_out_dir = file.path("results_finalrun", crop, "summary_out"),
                    stringsAsFactors = FALSE)
  win <- cbind(win, fin[, params, drop = FALSE])
  if ("irr_mode" %in% names(fin)) win$irr_mode <- fin$irr_mode
  utils::write.csv(win, file.path(PKG_ROOT, "calibration_db", sprintf("%s_finalrun_best_per_region.csv", crop)), row.names = FALSE)
  ng <- vapply(strsplit(df$target_grid_ids, ","), length, 1L)
  if ("irr_mode" %in% names(df)) cat(sprintf("  %s: irrigation per province: %s
", crop, paste(names(table(df$irr_mode)), table(df$irr_mode), sep = "=", collapse = ", ")))
  cat(sprintf("%-12s %d provinces -> %d runs (%d grid cells in total, %d-%d per province) | coefficients: %s\n", crop, n, n, sum(ng), min(ng), max(ng), paste(intersect(params, names(fin)[colSums(!is.na(fin[, params, drop = FALSE])) > 0]), collapse = " ")))
}
cat("\nnext: simulate with RESULTS_DIR=results_finalrun (slurm/submit_final_run.sh does this)\n")
