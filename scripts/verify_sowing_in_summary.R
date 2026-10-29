# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-09-28 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/verify_sowing_in_summary.R
# =============================================================================
# REAL end-to-end check for the updated FAO sowing calendar (2026-09-28
# request): after a real DSSAT iteration has actually run, this reads that
# iteration's ARCHIVED Summary.OUT (results/<Crop>/summary_out/<run_id>/,
# kept specifically for this kind of post-hoc inspection - see the header
# comment in hpc/hpc_run_iterations.R) and compares DSSAT's own reported
# PDAT (the planting date it actually simulated) against what the calendar
# SHOULD have produced for that grid: sowing_window_fao_2026.csv's
# sowing_doy plus that run's own sow_offset. Uses the exact same
# read_summary()/collect_rows() machinery hpc_common.R itself uses, so this
# isn't a second, possibly-inconsistent parser.
#
#   Rscript scripts/verify_sowing_in_summary.R <PKG_ROOT> <Crop> <run_id>

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 3) stop("usage: Rscript scripts/verify_sowing_in_summary.R <PKG_ROOT> <Crop> <run_id>")
PKG  <- normalizePath(args[1])
CROP <- args[2]
RUN_ID <- args[3]

source(file.path(PKG, "scripts", "hpc_common.R"))

sdir <- file.path(PKG, RESULTS_DIR, CROP, "summary_out", RUN_ID)
if (!dir.exists(sdir)) stop("no archived Summary.OUT at ", sdir,
                           " - did the run for this run_id actually complete?")

x <- read_summary(sdir)
tn <- names(x)[startsWith(names(x), "TNAM")][1]
result <- data.frame(GridID = trimws(x[[tn]]), PDAT = as.integer(x$PDAT))
result$actual_doy <- as.integer(substr(sprintf("%07d", result$PDAT), 5, 7))

# this run's own sow_offset, from the calibration_db row it was built from -
# needed because the ACTUAL expected PDATE is sowing_doy + sow_offset, not
# sowing_doy alone (36_build_calibration_db.R's sweep, applied in
# hpc_common.R's prepare_row()).
db_f <- file.path(PKG, "calibration_db", sprintf("%s_calibration_db.csv", CROP))
db <- utils::read.csv(db_f, stringsAsFactors = FALSE)
row <- db[db$run_id == RUN_ID, ]
if (!nrow(row)) stop("run_id ", RUN_ID, " not found in ", db_f)
sow_offset <- row$sow_offset[1]

cal_f <- file.path(PKG, "inputs", "sowing", sowing_file)
cal <- utils::read.csv(cal_f, stringsAsFactors = FALSE)
cal_c <- cal[cal$crop == CROP, c("GridID", "sowing_doy")]
result <- merge(result, cal_c, by = "GridID", all.x = TRUE)
result$expected_doy <- pmax(1L, pmin(365L, as.integer(result$sowing_doy + sow_offset)))
result$match <- result$actual_doy == result$expected_doy

cat(sprintf("%s / %s (sow_offset=%+d, sowing file=%s):\n", CROP, RUN_ID, sow_offset, sowing_file))
cat(sprintf("  %d/%d grid(s) match (actual DSSAT PDAT day-of-year == calendar's expected day-of-year)\n",
            sum(result$match, na.rm = TRUE), nrow(result)))
mismatch <- result[!result$match & is.finite(result$expected_doy), ]
if (nrow(mismatch)) {
  cat("  mismatches (first 10):\n")
  print(head(mismatch[, c("GridID", "actual_doy", "expected_doy", "sowing_doy")], 10), row.names = FALSE)
} else {
  cat("  no mismatches - the new sowing calendar is confirmed live in this run's actual DSSAT output.\n")
}
