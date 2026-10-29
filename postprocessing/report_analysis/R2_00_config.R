# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_analysis/R2_00_config.R
# =============================================================================
# R2_00_config.R - paths and constants for the Report 2 scripts (R2_*.R): factual (MIROC historical + ssp245) against
# counterfactual (MIROC hist-nat) simulated yield. Builds on R1_00_config.R (grid lookup, shapefile, report folders).

.sd2 <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else getwd() })
source(file.path(.sd2, "R1_00_config.R"))
DB_DIR    <- file.path(PKG_ROOT, "transfer", "database")
OUT2      <- file.path(PKG_ROOT, "transfer", "results_report2")
R2_DIR    <- file.path(PKG_ROOT, "reports", "Report 2")
R2_TABLES <- file.path(R2_DIR, "tables")
R2_FIGS   <- file.path(R2_DIR, "figures")
for (d in c(OUT2, R2_TABLES, R2_FIGS, file.path(OUT2, "figures"))) dir.create(d, recursive = TRUE, showWarnings = FALSE)

SCEN <- c(factual = "historical", counter = "hist-nat")
CROPS <- c("Maize", "Rice", "Sorghum", "PearlMillet", "Cassava")
CROP_LAB <- c(Maize = "Maize", Rice = "Rice", Sorghum = "Sorghum", PearlMillet = "Pearl millet", Cassava = "Cassava")
# harvest years common to all crops (cassava 1961-2019, the others 1960-2018)
YEARS_ALL <- 1961:2018
P_EARLY   <- 1961:1989     # reference period
P_RECENT  <- 1990:2018     # recent period used for the factual-counterfactual contrast
# productive grids: ensemble-mean counterfactual yield of the recent period at or above this value (kg/ha)
MIN_YIELD <- c(Maize = 100, Rice = 100, Sorghum = 100, PearlMillet = 100, Cassava = 1000)
log2_msg <- function(...) cat(format(Sys.time(), "%H:%M:%S"), sprintf(...), "\n")
