# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-28 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/44_build_sensitivity_test.R
# =============================================================================
# Build a one-factor-at-a-time SENSITIVITY TEST calibration_db per crop, for a
# fast smoke-scale run on just 5-10 grids (SENS_GRID_IDS): one baseline row +
# min/max rows for EVERY genetic coefficient AND every management parameter
# (density_pct, fert_abs_kg, rue_pct/harvest_dap, sow_offset). Results inform
# how many grid levels each parameter deserves in the final full-permutation
# design (2026-07-27 request: "increase intervals logically according to
# sensitivity on yields").
#
#   Rscript scripts/44_build_sensitivity_test.R

this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))
repo <- normalizePath(file.path(root, ".."))
OUT <- file.path(repo, "hpc_dkrz", "calibration_db")

REVISED <- read.csv(file.path(root, "config", "revised_coefficient_intervals.csv"), stringsAsFactors = FALSE)
rv <- function(crop, param) {
  r <- REVISED[REVISED$crop == crop & REVISED$param == param, ]
  c(min = r$min[1], max = r$max[1])
}

# baseline cultivar per crop (the DEF_CUL default template cultivar, script 32)
BASE <- list(
  Maize       = list(cultivar_code = "IB0035", cultivar_name = "McCurdy 84aa",
                     coefs = c(P1 = 259, P5 = 947.1, G2 = 924.3, G3 = 8.168),
                     rue = TRUE, harvest = FALSE),
  Rice        = list(cultivar_code = "IB0001", cultivar_name = "IR 8",
                     coefs = c(P1 = 880, P2R = 52, P5 = 550, G1 = 65, G2 = 0.028),
                     rue = FALSE, harvest = FALSE),
  Sorghum     = list(cultivar_code = "IB0001", cultivar_name = "RIO",
                     coefs = c(P1 = 430, P5 = 540, G1 = 0, G2 = 6),
                     rue = TRUE, harvest = FALSE),
  PearlMillet = list(cultivar_code = "990001", cultivar_name = "NORTH VARIETY",
                     coefs = c(P1 = 120, P5 = 360, G1 = 2, G4 = 0.5),
                     rue = TRUE, harvest = FALSE),
  Cassava     = list(cultivar_code = "UC0006", cultivar_name = "MCol-1684",
                     coefs = c(B01ND = 150, B12ND = 200, B23ND = 200, BR1FX = 2.2,
                              LAXS = 300, LLIFA = 800, NODWT = 1.9, NODLT = 2),
                     rue = FALSE, harvest = TRUE)
)
MODEL <- c(Maize = "MZCER048", Rice = "RICER048", Sorghum = "SGCER048",
          PearlMillet = "MLCER048", Cassava = "CSYCA048")
YIELD_COL <- c(Maize = "HWAM", Rice = "HWAM", Sorghum = "HWAM",
              PearlMillet = "HWAM", Cassava = "HWAHF")

for (crop in names(BASE)) {
  b <- BASE[[crop]]
  coefs <- b$coefs
  base_row <- c(list(crop = crop, model = MODEL[[crop]], yield_col = YIELD_COL[[crop]],
                     source = "existing_cultivar", cultivar_code = b$cultivar_code,
                     cultivar_name = b$cultivar_name), as.list(coefs),
               list(fert_level = "base", fert_factor = 1, fert_scale_pct = 0,
                    sow_offset = 0, sow_label = "nominal",
                    density_pct = NA, fert_abs_kg = NA, rue_pct = NA, harvest_dap = NA))

  rows <- list(baseline = base_row)
  tested <- character(0)

  # genetic coefficients: min/max from the revised interval grid
  for (p in names(coefs)) {
    rg <- rv(crop, p)
    for (tag in c("min", "max")) {
      r <- base_row
      r[[p]] <- unname(rg[[tag]])
      rows[[sprintf("%s_%s", p, tag)]] <- r
      tested <- c(tested, p)
    }
  }

  # management: density_pct, fert_abs_kg, rue_pct (3 CERES crops), harvest_dap (Cassava)
  mgmt <- list(
    density_pct = c(min = -50, max = 50),
    fert_abs_kg = c(min = 0, max = 140)
  )
  if (b$rue) mgmt$rue_pct <- c(min = -10, max = 10)
  if (b$harvest) mgmt$harvest_dap <- c(min = 300, max = 420)
  mgmt$sow_offset <- c(min = -30, max = 30)

  for (p in names(mgmt)) {
    for (tag in c("min", "max")) {
      r <- base_row
      r[[p]] <- unname(mgmt[[p]][[tag]])
      rows[[sprintf("%s_%s", p, tag)]] <- r
      tested <- c(tested, p)
    }
  }

  db <- do.call(rbind, lapply(rows, as.data.frame, stringsAsFactors = FALSE))
  db <- cbind(run_id = sprintf("Sens%s%02d", substr(crop, 1, 2), seq_len(nrow(db))),
             param_tested = c("baseline", names(rows)[-1]), db)
  rownames(db) <- NULL

  out_f <- file.path(OUT, sprintf("%s_sensitivity_test.csv", crop))
  write.csv(db, out_f, row.names = FALSE)
  cat(sprintf("%-12s %2d rows (%d params x 2 + 1 baseline) -> %s\n",
             crop, nrow(db), length(unique(tested)), out_f))
}
