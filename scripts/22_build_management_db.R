# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-07 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/22_build_management_db.R
# =============================================================================
# Generate fillable per-grid management databases from the shapefile grid names
# and the ISIMIP sowing-date calendar. First step needs only the shapefile;
# sowing dates are pre-filled from ISIMIP where available, everything else -99.
#
#   Rscript scripts/22_build_management_db.R [grid.dbf] [isimip_sowing.csv] [out_dir] [crops]
#
# Example:
#   Rscript scripts/22_build_management_db.R ../shp/westafrica_grid.dbf \
#       ../ISIMIP_Sowing/ISIMIP_Sowing_Dates.csv data/management \
#       Rice,Maize,Sorghum,PearlMillet,Cassava

args <- commandArgs(trailingOnly = TRUE)
dbf     <- if (length(args) >= 1) args[1] else "../shp/westafrica_grid.dbf"
isimip  <- if (length(args) >= 2) args[2] else "../ISIMIP_Sowing/ISIMIP_Sowing_Dates.csv"
out_dir <- if (length(args) >= 3) args[3] else "data/management"
crops   <- if (length(args) >= 4) strsplit(args[4], ",")[[1]] else
             c("Rice", "Maize", "Sorghum", "PearlMillet", "Cassava")

this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))
source(file.path(root, "R", "management_db.R"))

if (!requireNamespace("foreign", quietly = TRUE))
  install.packages("foreign", repos = "https://cloud.r-project.org")
grid <- foreign::read.dbf(dbf, as.is = TRUE)
id_col <- intersect(c("GridID", "grid_id", "ID"), names(grid))[1]
grid_ids <- as.character(grid[[id_col]])

sow <- if (file.exists(isimip)) {
  utils::read.csv(isimip, stringsAsFactors = FALSE)
} else {
  warning("ISIMIP sowing file not found; planting_doy = -99")
  data.frame(GridID = character(0), crop = character(0), planting_day = integer(0))
}

build_management_dbs(grid_ids, sow, crops, out_dir)

cat(sprintf("Generated per-crop management databases for %d grids -> %s/<crop>/\n",
            length(grid_ids), out_dir))
for (crop in crops) {
  s <- utils::read.csv(file.path(out_dir, crop, "sowing_dates.csv"))
  cat(sprintf("  %-12s %d grids, %d with an ISIMIP sowing date\n",
              crop, nrow(s), sum(s$planting_doy != -99)))
}
