# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-27 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/43_smoke_test_new_params.R
# =============================================================================
# Smoke test for the 3 new sensitivity parameters (2026-07-22 request):
#   density_pct   sowing density,  -50..+50 by 10  (% change to plant population)
#   fert_abs_kg   fertiliser,       0..140  by 20  (ABSOLUTE kg/ha, not a % of ISIMIP N)
#   rue_pct       radiation use efficiency, -10..+10 by 1 (% change to PARSR -
#                 CERES has no coefficient literally named RUE; PARSR,
#                 "conversion of solar radiation to PAR", is the closest
#                 available lever. Rice has NO equivalent coefficient in its
#                 .SPE at all; Cassava is a different model family with no
#                 single named RUE-style coefficient either - per direct
#                 decision, RUE is applied to Maize/Sorghum/PearlMillet only)
#
# This is NOT the production calibration_db - crossing all 3 new dimensions
# at their existing resolution against the current ~50k-row database would
# multiply run counts by up to 11 x 8 x 21 = 1,848x. Instead: 6 rows,
# one-factor-at-a-time from a single fixed baseline cultivar (Maize's
# existing PC0001), testing the MIN and MAX of each parameter's range - the
# comparison that most directly proves each mechanism actually changes
# DSSAT's behaviour. Fertiliser/sowing-date dimensions are held at their
# ordinary baseline (fert_level=base/factor=1, sow_offset=0) throughout, so
# only the one new parameter under test varies row to row.
#
#   Rscript scripts/43_smoke_test_new_params.R [dest_csv]

args <- commandArgs(trailingOnly = TRUE)
dest <- if (length(args) >= 1) args[1] else
  file.path(Sys.getenv("WA_PROJECT_DIR", ".."), "hpc_dkrz/calibration_db/Maize_smoketest_newparams.csv")

base <- data.frame(
  crop = "Maize", model = "MZCER048", yield_col = "HWAM",
  source = "existing_cultivar", cultivar_code = "PC0001", cultivar_name = "2500-2600 GDD",
  P1 = 160, P5 = 780, G2 = 750, G3 = 8.5,
  fert_level = "base", fert_factor = 1, fert_scale_pct = 0,
  sow_offset = 0, sow_label = "nominal",
  stringsAsFactors = FALSE)

rows <- list(
  cbind(base, density_pct = -50, fert_abs_kg = NA, rue_pct = NA),
  cbind(base, density_pct =  50, fert_abs_kg = NA, rue_pct = NA),
  cbind(base, density_pct = NA,  fert_abs_kg = 0,   rue_pct = NA),
  cbind(base, density_pct = NA,  fert_abs_kg = 140, rue_pct = NA),
  cbind(base, density_pct = NA,  fert_abs_kg = NA,  rue_pct = -10),
  cbind(base, density_pct = NA,  fert_abs_kg = NA,  rue_pct =  10)
)
db <- do.call(rbind, rows)
db <- cbind(run_id = sprintf("SmkMz%02d", seq_len(nrow(db))), db)
label <- c("density_pct=-50 (min)", "density_pct=+50 (max)",
           "fert_abs_kg=0 (min)", "fert_abs_kg=140 (max)",
           "rue_pct=-10 (min, Maize only)", "rue_pct=+10 (max, Maize only)")

dir.create(dirname(dest), recursive = TRUE, showWarnings = FALSE)
utils::write.csv(db, dest, row.names = FALSE)
cat("=== smoke-test calibration_db (one-factor-at-a-time) ===\n")
print(data.frame(run_id = db$run_id, testing = label), row.names = FALSE)
cat("\n->", dest, "\n")
cat("\nrun with:\n")
cat(sprintf("  Rscript scripts/hpc_run_iterations.R Maize --db=%s --rows=1:%d --cores=%d\n",
            dest, nrow(db), nrow(db)))
