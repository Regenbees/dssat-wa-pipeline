# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/00_install_deps.R
# =============================================================================
# Install the R packages this pipeline needs. Run once (laptop or cluster login node).
#   Rscript scripts/00_install_deps.R                    # core + cluster + maps
#   Rscript scripts/00_install_deps.R --app              # also the map-based input editor (Shiny)
#   Rscript scripts/00_install_deps.R --lib=~/R/library  # install into a personal library (needed on a cluster)
# On the PIK cluster load the modules first (R, gcc, gdal, proj, sqlite3, geos: see slurm/config.env), because
# terra and sf are compiled against GDAL/PROJ/GEOS.
args <- commandArgs(trailingOnly = TRUE)
lib <- sub("^--lib=", "", grep("^--lib=", args, value = TRUE)[1])
if (is.na(lib)) lib <- .libPaths()[1] else { lib <- path.expand(lib); dir.create(lib, recursive = TRUE, showWarnings = FALSE); .libPaths(c(lib, .libPaths())) }
repos <- "https://cloud.r-project.org"
needed <- c(
  "data.table", "R.utils", "yaml", "jsonlite", "readxl", "writexl",   # core tables and files (R.utils lets data.table read .csv.gz)
  "terra", "sf", "foreign",                                            # rasters, shapefiles
  "ggplot2", "patchwork", "scales", "RColorBrewer", "ragg")            # figures and maps
if ("--app" %in% args) needed <- c(needed, "shiny", "shinyFiles", "DT", "leaflet", "leaflet.extras")
for (pkg in needed) {
  if (!requireNamespace(pkg, quietly = TRUE)) {
    message("Installing ", pkg, " ...")
    install.packages(pkg, repos = repos, lib = lib)
  } else {
    message(pkg, " already installed.")
  }
}
message("Done. Dependencies ready in ", lib)
