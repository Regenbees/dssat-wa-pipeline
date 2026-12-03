# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-12-03
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/hpc_finalize_best.R   (scripts/ in the package)
# =============================================================================
# CALIBRATION -> FINAL RUN: turn the best calibration run of every province into the finalized table the final run reads.
# hpc_collect.R ranks a calibration and writes <results>/<Crop>_best_per_region.csv: per province the run_id that scored
# best on the validation (composite of d, r, MAE, nRMSE against the observed yields; provinces with no observations take
# their nearest province's winner). That table holds the run_id and the metrics, not the coefficients; this script adds
# the coefficients of each winning run from the calibration database and writes
#
#   calibration_db/<Crop>_<table>_best_per_region.csv     same layout 77_build_final_run.R reads (--table=<table>)
#
#   Rscript scripts/hpc_finalize_best.R <results folder> <crops> [--table=NAME] [--db=calibration_db/<Crop>_calibration_db.csv]
#
# --table defaults to the results folder's name without "results_" (results_calib_20261203 -> calib_20261203). An existing
# table is never overwritten. The --db default is the crop's calibration database; give it when the calibration used another.

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (length(pos) < 2) stop("usage: Rscript scripts/hpc_finalize_best.R <results folder> <crops> [--table=NAME] [--db=FILE]")
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
PKG <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."))
RES <- sub("/$", "", pos[1]); CROPS <- strsplit(pos[2], ",")[[1]]
TABLE <- getarg("table", sub("^results_?", "", basename(RES))); if (!nzchar(TABLE)) TABLE <- "calib"
MGMT <- c("fert_abs_kg", "density_pct", "rue_pct", "sow_offset", "harvest_dap", "fert_factor")   # as 77_build_final_run.R

status <- 0L
for (crop in CROPS) {
  win_f <- file.path(PKG, RES, sprintf("%s_best_per_region.csv", crop))
  db_f <- file.path(PKG, getarg("db", file.path("calibration_db", sprintf("%s_calibration_db.csv", crop))))
  out_f <- file.path(PKG, "calibration_db", sprintf("%s_%s_best_per_region.csv", crop, TABLE))
  if (!file.exists(win_f)) { message(sprintf("%-12s no %s: rank the calibration first (hpc_collect.R)", crop, file.path(RES, basename(win_f)))); status <- 1L; next }
  if (file.exists(out_f)) { message(sprintf("%-12s %s exists - not overwritten (choose another --table)", crop, basename(out_f))); status <- 1L; next }
  win <- utils::read.csv(win_f, stringsAsFactors = FALSE)
  db <- utils::read.csv(db_f, stringsAsFactors = FALSE)
  # the coefficients exactly as the run worker reads them: the columns between cultivar_name and fert_level, then management
  pars <- names(db)[(which(names(db) == "cultivar_name") + 1):(which(names(db) == "fert_level") - 1)]
  keep <- c(pars, setdiff(intersect(MGMT, names(db)), pars))
  if ("irr_mode" %in% names(db)) keep <- c(keep, "irr_mode")
  miss <- setdiff(win$run_id, db$run_id)
  if (length(miss)) { message(sprintf("%-12s %d winning run(s) are not in %s (e.g. %s) - wrong --db?", crop, length(miss), basename(db_f), miss[1])); status <- 1L; next }
  co <- db[match(win$run_id, db$run_id), keep, drop = FALSE]
  out <- data.frame(crop = crop, region = win$region, final_round = paste0("calibration ", basename(RES)),
                    final_run_id = win$run_id, d = win$d, r = win$r, MAE = win$MAE, nRMSE = win$nRMSE,
                    stringsAsFactors = FALSE)
  out <- cbind(out, co)
  out <- out[order(out$region), ]
  utils::write.csv(out, out_f, row.names = FALSE)
  filled <- if ("best_run_filled" %in% names(win)) sum(win$best_run_filled %in% TRUE) else 0
  message(sprintf("%-12s %d provinces, %d distinct runs (%d provinces without observations took their neighbour's) -> calibration_db/%s",
                  crop, nrow(out), length(unique(out$final_run_id)), filled, basename(out_f)))
}
cat(sprintf("table name for the final run: --table=%s\n", TABLE))
quit(status = status)
