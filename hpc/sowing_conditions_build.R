# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/sowing_conditions_build.R
# =============================================================================
# SOWING-CONDITION TEST: does sowing happen, and when, under different soil conditions? PLANT=A (conditions only, NO
# forced sowing), all 2,359 cells, W5E5 1979-2017, one parameter set (the sowing decision does not depend on the cultivar).
# Runs = soil water threshold (% of available water) x depth checked (cm; 5 = surface layer) x window shift (days):
#   --ph2ol=5,10,20,40,60  --ph2od=5,10,30  --shifts=-30,0,30     soil temperature 10 to 40 C, upper soil water limit 100 %
#   Rscript scripts/sowing_conditions_build.R <package root> [--crop=Maize] [options above]
# Writes calibration_db/autoplant/<Crop>_sowtest_db.csv.
args <- commandArgs(trailingOnly = TRUE)
PKG <- if (length(args) && !startsWith(args[1], "--")) normalizePath(args[1]) else "."
opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
num <- function(x) as.numeric(strsplit(x, ",")[[1]])
CROP <- opt("crop", "Maize"); L <- num(opt("ph2ol", "5,10,20,40,60")); D <- num(opt("ph2od", "5,10,30")); SH <- num(opt("shifts", "-30,0,30"))

db0 <- utils::read.csv(file.path(PKG, "calibration_db", sprintf("%s_calibration_db.csv", CROP)), stringsAsFactors = FALSE)
pars <- names(db0)[(which(names(db0) == "cultivar_name") + 1):(which(names(db0) == "fert_level") - 1)]
fr <- file.path(PKG, "calibration_db", sprintf("%s_final_run_db.csv", CROP))
cv <- if (file.exists(fr)) apply(utils::read.csv(fr)[, pars], 2, stats::median) else unlist(db0[1, pars])   # median of the current best sets
g <- expand.grid(auto_ph2ol = L, auto_ph2od = D, win_shift = SH)
out <- data.frame(run_id = sprintf("SWT_%03d", seq_len(nrow(g))), crop = CROP, model = db0$model[1], yield_col = db0$yield_col[1],
                  source = "sowing_test", cultivar_code = "SWT001", cultivar_name = "median of best sets",
                  t(cv)[rep(1, nrow(g)), , drop = FALSE], fert_level = "abs", fert_factor = 1, fert_scale_pct = 0, sow_offset = 0,
                  sow_label = sprintf("PH2OL %g%% PH2OD %g cm window %+d d", g$auto_ph2ol, g$auto_ph2od, as.integer(g$win_shift)),
                  density_pct = 0, fert_abs_kg = 40, auto_plant = "A", auto_ph2ol = g$auto_ph2ol, auto_ph2ou = 100,
                  auto_ph2od = g$auto_ph2od, auto_pstmn = 10, auto_pstmx = 40, win_shift = g$win_shift,
                  check.names = FALSE, stringsAsFactors = FALSE)
od <- file.path(PKG, "calibration_db", "autoplant"); dir.create(od, recursive = TRUE, showWarnings = FALSE)
of <- file.path(od, sprintf("%s_sowtest_db.csv", CROP)); utils::write.csv(out, of, row.names = FALSE)
cat(sprintf("%d runs (%d thresholds x %d depths x %d shifts), parameter set: %s\nwritten: %s\n", nrow(out), length(L), length(D), length(SH),
            paste(sprintf("%s=%g", pars, cv), collapse = " "), of))
