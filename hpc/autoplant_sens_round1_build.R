# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-01
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/autoplant_sens_round1_build.R
# =============================================================================
# SENSITIVITY TEST ON THE ROUND-1 ITERATIONS (all crops except cassava): the parameter sets of round 1 of the first
# calibration (calibration_db/<Crop>_calibration_db.csv) are run twice on all cells, W5E5 1979-2017:
#   mode "fixed"  sown on the run's date (sowing file date + the row's sow_offset), PLANT=R - as in round 1
#   mode "auto"   PLANT=F, window = that same date +/- --half days (default 10), soil water >= --threshold % (default 20) of
#                 available water over the top --depth cm (default 5), forced on the last day of the window
#   --mode=rows (default)  EVERY round-1 iteration with its own nitrogen, density and sowing offset (all of round 1)
#   --mode=sets            every UNIQUE coefficient set once, with each cell's calibrated nitrogen, density and sowing
#                          offset (CELL_MGMT_FILE; needs the crop's validation database) - about 30 x fewer runs
#   --sample=N             rows mode only: a random N of the round-1 iterations (0 = all)
# Rice: only the cells of NON-IRRIGATED provinces (practice rainfed or bund in the rice final run, else in
# Rice_practice_allocation.csv); written to <Crop>_sensr1_cells.txt for the job (SENS_GRID_IDS).
#   Rscript scripts/autoplant_sens_round1_build.R <package root> --crop=Sorghum [--mode=rows|sets] [--sample=0] [--depth=5] [--threshold=20] [--half=10]
# Writes calibration_db/autoplant/<Crop>_sensr1_db.csv (+ <Crop>_sensr1_cells.txt for rice, <Crop>_cell_mgmt.csv in sets mode)
args <- commandArgs(trailingOnly = TRUE)
PKG <- if (length(args) && !startsWith(args[1], "--")) normalizePath(args[1]) else "."
opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
CROP <- opt("crop", "Maize"); MODE <- opt("mode", "rows"); NSAMP <- as.integer(opt("sample", "0")); set.seed(20261101)
DEP <- as.numeric(opt("depth", "5")); THR <- as.numeric(opt("threshold", "20")); HALF <- as.numeric(opt("half", "10"))
if (CROP == "Cassava") stop("cassava is tested separately (autoplant_cassava_sowing_build.R): its model gives no yield under automatic planting")
if (!MODE %in% c("rows", "sets")) stop("--mode must be rows or sets")
od <- file.path(PKG, "calibration_db", "autoplant"); dir.create(od, recursive = TRUE, showWarnings = FALSE)
db0 <- utils::read.csv(file.path(PKG, "calibration_db", sprintf("%s_calibration_db.csv", CROP)), stringsAsFactors = FALSE)
pars <- names(db0)[(which(names(db0) == "cultivar_name") + 1):(which(names(db0) == "fert_level") - 1)]
drop <- c("status", "run_dir", "n_grids", "n_obs", "R2", "r", "d", "MAE", "RMSE", "nRMSE", "NSE", "PBIAS", "EDAP_mean", "ADAP_mean", "MDAP_mean", "EM2MAT_mean", "NDCH_mean")
db0 <- db0[, setdiff(names(db0), drop)]

if (MODE == "rows") {
  base <- if (NSAMP > 0 && NSAMP < nrow(db0)) db0[sort(sample(nrow(db0), NSAMP)), ] else db0
} else {
  base <- db0[!duplicated(db0[, pars]), ]
  base$fert_level <- "cell"; base$fert_factor <- 1; base$fert_scale_pct <- 0; base$sow_offset <- 0
  for (k in intersect(c("fert_abs_kg", "density_pct", "rue_pct", "harvest_dap"), names(base))) base[[k]] <- NA
  vdb <- file.path(od, sprintf("%s_validation_db.csv", CROP)); vcl <- file.path(od, sprintf("%s_validation_cells.csv", CROP))
  if (!file.exists(vdb) || !file.exists(vcl)) stop("sets mode needs ", vdb, " - run: Rscript scripts/autoplant_validation_build.R . --crop=", CROP)
  v <- utils::read.csv(vdb, stringsAsFactors = FALSE); vc <- utils::read.csv(vcl, stringsAsFactors = FALSE); j <- match(vc$run_id, v$run_id)
  g <- function(col, d = NA) if (col %in% names(v)) v[[col]][j] else rep(d, length(j))
  utils::write.csv(data.frame(GridID = vc$GridID, sow_offset = g("sow_offset", 0), fert_abs_kg = g("fert_abs_kg"), fert_factor = g("fert_factor", 1),
                              density_pct = g("density_pct")), file.path(od, sprintf("%s_cell_mgmt.csv", CROP)), row.names = FALSE)
}
base$set_id <- seq_len(nrow(base)); base$origin_run_id <- base$run_id
mk <- function(mode) { z <- base
  z$run_id <- sprintf("S1%s_%05d", if (mode == "fixed") "F" else "A", z$set_id); z$mode <- mode
  z$auto_plant <- if (mode == "auto") "F" else ""; z$auto_ph2ol <- THR; z$auto_ph2ou <- 100; z$auto_ph2od <- DEP
  z$auto_pstmn <- 10; z$auto_pstmx <- 40; z$auto_window_half <- HALF; z$win_shift <- 0; z }
db <- rbind(mk("fixed"), mk("auto"))
utils::write.csv(db, file.path(od, sprintf("%s_sensr1_db.csv", CROP)), row.names = FALSE)

# rice: cells of the non-irrigated provinces only
cf <- file.path(od, sprintf("%s_sensr1_cells.txt", CROP)); if (file.exists(cf)) file.remove(cf)
if (CROP == "Rice") {
  adm <- utils::read.csv(file.path(PKG, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE)
  fr <- file.path(PKG, "calibration_db", "Rice_final_run_db.csv"); al <- file.path(PKG, "calibration_db", "Rice_practice_allocation.csv")
  prac <- if (file.exists(fr) && "irr_mode" %in% names(utils::read.csv(fr, nrows = 1))) { f <- utils::read.csv(fr, stringsAsFactors = FALSE); src <- basename(fr)
            data.frame(region = f$region, practice = ifelse(is.na(f$irr_mode) | f$irr_mode == "", "rainfed", tolower(f$irr_mode))) }
          else { a <- utils::read.csv(al, stringsAsFactors = FALSE); src <- basename(al); data.frame(region = a$region, practice = tolower(a$practice)) }
  rf <- prac$region[prac$practice %in% c("rainfed", "bund")]
  cells <- adm$GridID[adm$region %in% rf]
  writeLines(paste(cells, collapse = ","), cf)
  cat(sprintf("rice: %d of %d provinces non-irrigated (rainfed or bund, from %s): %d cells\n", length(rf), nrow(prac), src, length(cells)))
}
cat(sprintf("%s [%s]: %d parameter sets x 2 sowing modes = %d runs; coefficients %s; auto = %g cm, >= %g %%, window +/- %g d\n",
            CROP, MODE, nrow(base), nrow(db), paste(pars, collapse = ","), DEP, THR, HALF))
