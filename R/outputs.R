# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/outputs.R
# =============================================================================
# Parse DSSAT output files.

DSSAT_MISSING <- c("-99", "-99.0", "-99.00", "-99.000", "", "*")

# Convert a character vector of DSSAT tokens to numeric, mapping missing to NA.
to_numeric <- function(x) {
  x[x %in% DSSAT_MISSING] <- NA
  suppressWarnings(as.numeric(x))
}

# Read Summary.OUT (one row per run/treatment) from a run directory.
read_summary <- function(work_dir) {
  path <- file.path(work_dir, "Summary.OUT")
  if (!file.exists(path)) {
    stop(sprintf(paste0("Summary.OUT not found in %s. Inspect ERROR.OUT / ",
                        "WARNING.OUT there to see why the run produced no output."),
                 work_dir))
  }
  df <- read_fw_table(path)
  if (nrow(df) == 0L)
    stop(sprintf("Summary.OUT in %s has no data rows.", work_dir))
  df
}

# Read a time-series output such as PlantGro.OUT (LAI, biomass over time).
read_timeseries <- function(work_dir, filename) {
  path <- file.path(work_dir, filename)
  if (!file.exists(path))
    stop(sprintf("%s not found in %s", filename, work_dir))
  read_fw_table(path)
}
