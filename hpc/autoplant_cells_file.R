# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-02
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/autoplant_cells_file.R
# =============================================================================
# Writes the per-cell automatic-sowing settings that the scenario runs read (AUTO_CELL_FILE, see apply_auto_cells in
# hpc_common.R), from the choice per grid cell of the window tuning (results_autoplant/<set>/<Crop>/cell/CELL_AUTOSOW_<Crop>.csv).
#   --choice=adapt (default): the setting with the highest mean simulated yield of each cell (adaptation run)
#   --choice=calib:           the setting with the highest R2 against reported yield (calibration choice)
# Rice: CELL_AUTOSOW covers only the non-irrigated cells; irrigated cells keep their fixed transplanting date.
#   Rscript scripts/autoplant_cells_file.R <package root> [--crops=Maize,Rice,Sorghum,PearlMillet] [--choice=adapt] [--set=window_sym50]
# Default set window_fao (2026-11-05): window around the FAO sowing date, +/- 10, 20 or 25 days. Before: window_sym50 (2026-11-04): tuning with every season started 50 days before its window (SPINUP_DAYS=50); the
# scenario runs must use the same start (submit_all_autosow.sh and submit_adapt_autosow.sh export SPINUP_DAYS=50).
# Writes calibration_db/autoplant/<Crop>_autosow_<choice>_cells.csv (GridID, ph2od, ph2ol, window_half, win_shift).
args <- commandArgs(trailingOnly = TRUE)
PKG <- if (length(args) && !startsWith(args[1], "--")) normalizePath(args[1]) else "."
opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
CROPS <- strsplit(opt("crops", "Maize,Rice,Sorghum,PearlMillet"), ",")[[1]]; CH <- opt("choice", "adapt"); SET <- opt("set", "window_fao")
if (!CH %in% c("adapt", "calib")) stop("--choice must be adapt or calib")
od <- file.path(PKG, "calibration_db", "autoplant"); dir.create(od, recursive = TRUE, showWarnings = FALSE)
for (cr in CROPS) {
  f <- file.path(PKG, "results_autoplant", SET, cr, "cell", sprintf("CELL_AUTOSOW_%s.csv", cr))
  if (!file.exists(f)) { message(cr, ": ", f, " not found - skipped (run the window tuning first)"); next }
  x <- utils::read.csv(f, stringsAsFactors = FALSE)
  g <- function(k) x[[paste0(CH, "_", k)]]
  out <- data.frame(GridID = x$GridID, ph2od = g("depth_cm"), ph2ol = g("soil_water_pct"),
                    window_half = if (paste0(CH, "_window_half_days") %in% names(x)) g("window_half_days") else 15,
                    win_shift = g("window_shift_days"),
                    center = if ("window_center" %in% names(x)) x$window_center else "calibrated")   # 2026-11-05: fao or calibrated window centre
  out <- out[stats::complete.cases(out), ]
  of <- file.path(od, sprintf("%s_autosow_%s_cells.csv", cr, CH)); utils::write.csv(out, of, row.names = FALSE)
  tb <- table(sprintf("%g cm >= %g %%, +/-%g d", out$ph2od, out$ph2ol, out$window_half))
  cat(sprintf("%-11s %4d cells (set %s) -> %s\n            most common settings: %s\n", cr, nrow(out), SET, basename(of),
              paste(sprintf("%s (%d)", names(sort(tb, decreasing = TRUE))[1:min(3, length(tb))], sort(tb, decreasing = TRUE)[1:min(3, length(tb))]), collapse = "; ")))
}
