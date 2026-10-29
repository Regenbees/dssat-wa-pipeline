# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/11_seed_database.R
# =============================================================================
# Seed the grid database from existing DSSAT template FileX files (a check).
#
# For each crop it extracts treatment 1 of the crop's template experiment and
# writes those inputs as a database row, attaching real grid IDs from the
# shapefile. The result round-trips through scripts/10_build_filex.R and should
# simulate successfully -- proving the FileX <-> database pipeline before real
# per-grid weather/soil/variety data is populated.
#
#   Rscript scripts/11_seed_database.R [shapefile.dbf] [out.csv] [crops.csv]

args <- commandArgs(trailingOnly = TRUE)
dbf_path  <- if (length(args) >= 1) args[1] else "../shp/westafrica_grid.dbf"
out_csv   <- if (length(args) >= 2) args[2] else "data/grid/grid_database_seeded.csv"
crops_csv <- if (length(args) >= 3) args[3] else "config/crops.csv"

this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))
source(file.path(root, "R", "pipeline.R"))
load_autocal(file.path(root, "R"))

# crops requested (millet = pearl millet in DSSAT)
CROPS <- c("Rice", "Maize", "Sorghum", "PearlMillet", "Cassava")

registry <- load_crops(crops_csv)

# grid IDs from the shapefile attribute table
if (!requireNamespace("foreign", quietly = TRUE))
  install.packages("foreign", repos = "https://cloud.r-project.org")
grid <- foreign::read.dbf(dbf_path, as.is = TRUE)
id_col <- intersect(c("GridID", "grid_id", "ID", "GRIDID"), names(grid))[1]
if (is.na(id_col)) stop("No grid-id column found in shapefile dbf.")
grid_ids <- as.character(grid[[id_col]])
cat(sprintf("Loaded %d grid cells from %s (id column '%s').\n",
            length(grid_ids), basename(dbf_path), id_col))

rows <- list()
for (k in seq_along(CROPS)) {
  crop <- CROPS[k]
  meta <- crop_meta(registry, crop)
  if (!file.exists(meta$template)) {
    warning(sprintf("Template for %s not found: %s -- skipping", crop, meta$template))
    next
  }
  vals <- extract_filex(meta$template)
  vals$grid_id <- grid_ids[k]   # one distinct grid cell per crop for the check
  vals$crop <- crop
  rows[[length(rows) + 1L]] <- vals
  cat(sprintf("Extracted %-12s from %s -> grid %s (cultivar %s, soil %s, wsta %s)\n",
              crop, basename(meta$template), vals$grid_id,
              vals$cultivar, vals$soil_id, vals$weather))
}

db <- do.call(rbind, rows)
col_order <- c("grid_id", "crop", "cultivar", "cultivar_name", "soil_id",
               "weather", "plant_date", "irrigation", "nitrogen", "plant_pop",
               "row_spacing", "plant_depth", "lat", "lon", "elev")
db <- db[, col_order]

dir.create(dirname(out_csv), recursive = TRUE, showWarnings = FALSE)
utils::write.csv(db, out_csv, row.names = FALSE)
cat("\nSeeded database written to:", out_csv, "\n")
cat("Next: Rscript scripts/10_build_filex.R", out_csv, "experiments config/crops.csv\n")
