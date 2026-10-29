# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/crops.R
# =============================================================================
# Crop registry: maps a crop name to its DSSAT codes, run module, cultivar file
# and a template FileX used as the formatting basis when generating experiments.
#
# The template supplies the "hard" sections (GENERAL, INITIAL CONDITIONS,
# SIMULATION CONTROLS) with correct fixed-format layout for that crop; the
# grid database overrides the per-cell values (cultivar, soil, weather, ...).

load_crops <- function(path = "config/crops.csv") {
  reg <- utils::read.csv(path, stringsAsFactors = FALSE, check.names = FALSE)
  req <- c("crop", "cr", "ext", "run_module", "cultivar_file", "template")
  miss <- setdiff(req, names(reg))
  if (length(miss))
    stop(sprintf("crops registry missing columns: %s", paste(miss, collapse = ", ")))
  reg$crop_lc <- tolower(trimws(reg$crop))
  reg
}

crop_meta <- function(registry, crop_name) {
  row <- registry[registry$crop_lc == tolower(trimws(crop_name)), ]
  if (nrow(row) == 0L)
    stop(sprintf("Crop '%s' not in registry. Known crops: %s",
                 crop_name, paste(registry$crop, collapse = ", ")))
  as.list(row[1, ])
}
