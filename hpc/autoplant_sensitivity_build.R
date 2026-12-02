# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/autoplant_sensitivity_build.R
# =============================================================================
# COEFFICIENT SENSITIVITY UNDER FIXED AND AUTOMATIC SOWING: do the genetic coefficients behave the same when sowing is
# automatic? The same --n-sets coefficient sets (Latin hypercube over the literature ranges, default 200) are run twice on
# all cells: mode "fixed" (calibrated sowing date) and mode "auto" (PLANT=F, window = calibrated date +/- 15 days; the
# soil condition is set by job_autoplant_sensitivity.sbatch). Every cell keeps its province's calibrated management
# (sowing offset, nitrogen, density) through CELL_MGMT_FILE, so only the coefficients and the sowing mode change.
#   Rscript scripts/autoplant_sensitivity_build.R <package root> [--crop=Maize] [--n-sets=200] [--seed=20261101]
# Needs calibration_db/autoplant/<Crop>_validation_db.csv and _validation_cells.csv (autoplant_validation_build.R).
# Writes calibration_db/autoplant/<Crop>_sens_db.csv and <Crop>_cell_mgmt.csv.
args <- commandArgs(trailingOnly = TRUE)
PKG <- if (length(args) && !startsWith(args[1], "--")) normalizePath(args[1]) else "."
opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
CROP <- opt("crop", "Maize"); NS <- as.integer(opt("n-sets", "200")); set.seed(as.integer(opt("seed", "20261101")))
od <- file.path(PKG, "calibration_db", "autoplant")
vdb <- utils::read.csv(file.path(od, sprintf("%s_validation_db.csv", CROP)), stringsAsFactors = FALSE)
vc <- utils::read.csv(file.path(od, sprintf("%s_validation_cells.csv", CROP)), stringsAsFactors = FALSE)

# calibrated management of every cell (from its province's best combination, or the nearest province's)
j <- match(vc$run_id, vdb$run_id)
g <- function(col, d = NA) if (col %in% names(vdb)) vdb[[col]][j] else rep(d, length(j))
cm <- data.frame(GridID = vc$GridID, sow_offset = g("sow_offset", 0), fert_abs_kg = g("fert_abs_kg"), fert_factor = g("fert_factor", 1),
                 density_pct = g("density_pct"), stringsAsFactors = FALSE)
utils::write.csv(cm, file.path(od, sprintf("%s_cell_mgmt.csv", CROP)), row.names = FALSE)

db0 <- utils::read.csv(file.path(PKG, "calibration_db", sprintf("%s_calibration_db.csv", CROP)), stringsAsFactors = FALSE)
pars <- names(db0)[(which(names(db0) == "cultivar_name") + 1):(which(names(db0) == "fert_level") - 1)]
iv <- utils::read.csv(file.path(PKG, "config", "revised_coefficient_intervals.csv"), stringsAsFactors = FALSE)
iv <- iv[iv$crop == CROP & iv$param %in% pars, ]; iv <- iv[match(pars, iv$param), ]
u <- sapply(seq_along(pars), function(k) (sample(0:(NS - 1)) + stats::runif(NS)) / NS)
X <- sweep(sweep(u, 2, iv$max - iv$min, `*`), 2, iv$min, `+`)
for (k in seq_along(pars)) X[, k] <- round(X[, k], if (iv$max[k] - iv$min[k] > 50) 0 else 1)
colnames(X) <- pars

mk <- function(mode) data.frame(run_id = sprintf("SEN_%s_%03d", toupper(substr(mode, 1, 1)), seq_len(NS)), crop = CROP,
  model = db0$model[1], yield_col = db0$yield_col[1], source = paste0("sens_", mode), cultivar_code = sprintf("SEN%03d", seq_len(NS)),
  cultivar_name = sprintf("set %03d", seq_len(NS)), X, fert_level = "cell", fert_factor = 1, fert_scale_pct = 0, sow_offset = 0,
  sow_label = mode, density_pct = NA, fert_abs_kg = NA, set_id = seq_len(NS), mode = mode,
  auto_plant = if (mode == "auto") "F" else "", check.names = FALSE, stringsAsFactors = FALSE)
db <- rbind(mk("fixed"), mk("auto"))
utils::write.csv(db, file.path(od, sprintf("%s_sens_db.csv", CROP)), row.names = FALSE)
cat(sprintf("%s: %d coefficient sets x 2 sowing modes = %d runs; cell management of %d cells written\n", CROP, NS, nrow(db), nrow(cm)))
cat("ranges:", paste(sprintf("%s %g-%g", pars, iv$min, iv$max), collapse = ", "), "\n")
