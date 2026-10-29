# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-07 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/30_run_and_rasterize.R
# =============================================================================
# Run the crop model over a grid database and write yields to a GeoTIFF.
#
#   Rscript scripts/30_run_and_rasterize.R <crop> <grid_database.csv> <weather_dir> \
#           [out_tif] [max_grids]
#
# Example:
#   Rscript scripts/30_run_and_rasterize.R Maize project/Maize/grid_database.csv \
#           ../Weather/W5E5 results/rasters/Maize_yield.tif

args <- commandArgs(trailingOnly = TRUE)
crop        <- if (length(args) >= 1) args[1] else stop("crop required")
gdb_csv     <- if (length(args) >= 2) args[2] else stop("grid_database.csv required")
weather_dir <- if (length(args) >= 3) args[3] else "../Weather/W5E5"
out_tif     <- if (length(args) >= 4) args[4] else sprintf("results/rasters/%s_yield.tif", crop)
max_grids   <- if (length(args) >= 5) as.integer(args[5]) else NA

this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))
source(file.path(root, "R", "pipeline.R")); load_autocal(file.path(root, "R"))

registry <- load_crops(file.path(root, "config", "crops.csv"))
meta <- crop_meta(registry, crop)

gdb <- utils::read.csv(gdb_csv, stringsAsFactors = FALSE)
if (!is.na(max_grids) && nrow(gdb) > max_grids) gdb <- gdb[seq_len(max_grids), ]

# Persistent run dir so DSSAT's Summary.OUT / WARNING.OUT etc. are kept.
work_dir <- file.path(dirname(out_tif), "runs", crop)
res <- run_grid(meta, gdb, weather_dir, work_dir)
cat("  DSSAT run dir (Summary.OUT, WARNING.OUT, FileX, batch):", normalizePath(work_dir), "\n")

write_yield_raster(res, out_tif, res = 0.5, varname = paste0(crop, "_yield_kg_ha"))

ok <- res[is.finite(res$sim), ]
cat(sprintf("\n%s yield raster written: %s\n", crop, out_tif))
cat(sprintf("  cells with yield: %d / %d\n", nrow(ok), nrow(res)))
cat(sprintf("  yield kg/ha: min %.0f  mean %.0f  max %.0f\n",
            min(ok$sim), mean(ok$sim), max(ok$sim)))
