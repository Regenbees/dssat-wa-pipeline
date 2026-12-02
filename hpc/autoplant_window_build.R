# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/autoplant_window_build.R
# =============================================================================
# WINDOW TUNING FOR AUTOMATIC SOWING. The genetic coefficients were found insensitive to the sowing mode
# (autoplant_sensitivity_compare.R, 2026-10-31), so every province keeps its calibrated best combination (coefficients,
# nitrogen, density, calibrated sowing offset) and only the automatic-sowing settings vary:
#   soil water check depth --depths (cm, default 5,10)  x  soil water threshold --thresholds (% of available water,
#   default 10,20,40)  x  window shift --shifts (days added to the window, default -20,-10,0,10,20).
#   x window half-width --halves (days each side of the calibrated date, default 10,20, i.e. windows of 20 and 40 days;
#   2026-11-01). Window = calibrated sowing date +/- half-width, moved by the shift; forced sowing on the last day (PLANT=F). Each run simulates its province's own cells (and the cells filled
#   from it), as in the validation run.
#   Rscript scripts/autoplant_window_build.R <package root> [--crop=Maize] [--depths=5,10] [--thresholds=10,20,40] [--halves=10,20] [--shifts=0] [--set=window_sym] [--center=calibrated|fao]
# Needs calibration_db/autoplant/<Crop>_validation_db.csv (autoplant_validation_build.R). Rice: non-irrigated provinces only.
# Writes calibration_db/autoplant/<Crop>_<set>_db.csv (set window = the first tuning: half-width 15, shifts -20..+20).
args <- commandArgs(trailingOnly = TRUE)
PKG <- if (length(args) && !startsWith(args[1], "--")) normalizePath(args[1]) else "."
opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
num <- function(x) as.numeric(strsplit(x, ",")[[1]])
CROP <- opt("crop", "Maize"); DEP <- num(opt("depths", "5,10")); THR <- num(opt("thresholds", "10,20,40")); SH <- num(opt("shifts", "0")); HV <- num(opt("halves", "10,20")); SET <- opt("set", "window_sym"); CTR <- opt("center", "calibrated")
if (!CTR %in% c("calibrated", "fao")) stop("--center must be calibrated or fao")
od <- file.path(PKG, "calibration_db", "autoplant")
v <- utils::read.csv(file.path(od, sprintf("%s_validation_db.csv", CROP)), stringsAsFactors = FALSE)
# Rice (2026-11-02): automatic sowing only for the NON-IRRIGATED provinces (practice rainfed or bund, from the irr_mode of the
# final run, else Rice_practice_allocation.csv); irrigated provinces keep their fixed transplanting date.
if (CROP == "Rice") {
  pr <- if ("irr_mode" %in% names(v)) ifelse(is.na(v$irr_mode) | v$irr_mode == "", "rainfed", tolower(v$irr_mode)) else {
    a <- utils::read.csv(file.path(PKG, "calibration_db", "Rice_practice_allocation.csv"), stringsAsFactors = FALSE)
    x <- tolower(a$practice[match(v$region, a$region)]); ifelse(is.na(x), "rainfed", x) }
  keep <- pr %in% c("rainfed", "bund")
  cat(sprintf("Rice: %d of %d provinces non-irrigated (rainfed or bund) - only these get automatic sowing\n", sum(keep), nrow(v)))
  v <- v[keep, ]
}
g <- expand.grid(k = seq_len(nrow(v)), depth = DEP, thr = THR, half = HV, shift = SH)
db <- v[g$k, ]
db$base_run <- v$run_id[g$k]
db$run_id <- sprintf("WIN_%03d_d%02d_t%02d_h%02d_%s%02d", g$k, as.integer(g$depth), as.integer(g$thr), as.integer(g$half), ifelse(g$shift < 0, "m", "p"), as.integer(abs(g$shift)))
db$sow_label <- sprintf("auto %g cm >= %g %%, window +/-%g d, shift %+d d", g$depth, g$thr, g$half, as.integer(g$shift))
db$auto_plant <- "F"; db$auto_ph2ol <- g$thr; db$auto_ph2ou <- 100; db$auto_ph2od <- g$depth; db$auto_pstmn <- 10; db$auto_pstmx <- 40
db$win_shift <- g$shift; db$auto_window_half <- g$half
db$auto_window_center <- CTR                      # 2026-11-05: fao = window around the FAO sowing date, calibrated = around the calibrated date
rownames(db) <- NULL
utils::write.csv(db, file.path(od, sprintf("%s_%s_db.csv", CROP, SET)), row.names = FALSE)
cat(sprintf("%s [%s, window around the %s date]: %d provinces x %d depths x %d thresholds x %d window widths x %d shifts = %d runs (province cells only)\n", CROP, SET, CTR, nrow(v), length(DEP), length(THR), length(HV), length(SH), nrow(db)))
