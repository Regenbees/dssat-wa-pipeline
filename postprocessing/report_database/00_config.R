# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_database/00_config.R
# =============================================================================
# 00_config.R - the only place with paths and labels. Sourced by the other scripts.
# Edit PKG if the package is moved; nothing else needs to change.

PKG <- "C:/ClusterSync/wa_scenario_package"          # the scenario package (sources)
OUT <- file.path(PKG, "transfer")                    # everything handed over is written here

CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")

# scenario folder in the package -> label written into the database and the raster folders
SCENARIOS <- c("historicalssp245" = "historical", "hist-nat" = "hist-nat")
GCM_PREFIX <- "miroc6_"                              # gcm label = prefix + realization, e.g. miroc6_r10i1p1f1
W5E5_LABEL <- "w5e5"                                 # scenario and gcm label of the W5E5 final run

# sources inside the package
SRC <- list(
  tables      = file.path(PKG, "2_scenario_tables"),                 # <scenario>/<realization>/<Crop>/<Crop>_simulated_grid_year.csv.gz
  rasters     = file.path(PKG, "1_scenario_rasters", "realizations"),# <scenario>/<realization>/<Crop>_yield_<y0>-<y1>.tif, _mean.tif, _nvalid_years.tif
  ensemble    = file.path(PKG, "1_scenario_rasters", "ensemble"),
  w5e5_tables = file.path(PKG, "5_w5e5_final_run", "rasters"),       # <Crop>/<Crop>_grid_year.csv and the GeoTIFFs
  lookup      = file.path(PKG, "6_inputs", "lookup", "grid_admin_lookup.csv"))

# target table: exactly these columns, in this order
DB_COLUMNS <- c("GridID", "Yield", "scenario", "gcm", "crop", "year")

log_msg <- function(...) cat(format(Sys.time(), "%H:%M:%S"), sprintf(...), "\n", sep = "  ")
