# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_analysis/R1_00_config.R
# =============================================================================
# R1_00_config.R - paths and constants shared by the Report 1 scripts (R1_*.R).
# Everything the Results of Report 1 needs is read from the scenario package; outputs go to
# transfer/results_report1. Override a path with an environment variable of the same name.

env <- function(k, d) { v <- Sys.getenv(k, ""); if (nzchar(v)) v else d }
PKG_ROOT   <- env("WA_PKG_ROOT", "C:/ClusterSync/wa_scenario_package")
HPC_ROOT   <- env("WA_HPC_ROOT", "C:/ClusterSync/hpc_pik")           # weather files and grid_main.csv
OUT        <- file.path(PKG_ROOT, "transfer", "results_report1")
FINAL_SIM  <- file.path(PKG_ROOT, "5_w5e5_final_run", "simulation")   # <Crop>/<Crop>_grid_year_sim_obs.csv (phenology)
OBS_FILE   <- file.path(PKG_ROOT, "6_inputs", "observations_dedup_detrended.csv")
SOW_FILE   <- file.path(PKG_ROOT, "6_inputs", "sowing_window_fao_2026.csv")
LOOKUP     <- file.path(PKG_ROOT, "transfer", "lookup", "grid_lookup.csv")
WEATHER    <- file.path(HPC_ROOT, "inputs", "weather", "W5E5")
GRID_MAIN  <- file.path(HPC_ROOT, "inputs", "project", "Maize", "grid_main.csv")
REPORT_TABLES  <- env("WA_REPORT_TABLES", "C:/ClusterSync/wa_scenario_package/reports/Report 1/tables")
REPORT_FIGURES <- env("WA_REPORT_FIGURES", "C:/ClusterSync/wa_scenario_package/reports/Report 1/figures")
SHP_COUNTRIES  <- file.path(PKG_ROOT, "6_inputs", "shp", "westafrica.shp")   # GADM level-2 polygons, dissolved to countries in R1_05

Y0 <- 1979L; Y1 <- 2017L
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
OBS_CROP <- c(Maize = "Maize", Rice = "Rice", Cassava = "Cassava", PearlMillet = "Millet", Sorghum = "Sorghum")
SEASON_DAYS <- c(Maize = 120, Rice = 120, Sorghum = 120, PearlMillet = 100, Cassava = 360)
HOT_C <- 35

log_msg <- function(...) cat(format(Sys.time(), "%H:%M:%S"), sprintf(...), "\n")
dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
