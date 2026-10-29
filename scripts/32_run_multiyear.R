# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-07 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/32_run_multiyear.R
# =============================================================================
# Run a multi-year (seasonal) simulation over the grid and write:
#   <out>/summary/<crop>_summary.csv        grid x year x yield (+ coords)
#   <out>/rasters/<crop>_yield_<year>.tif   one GeoTIFF per season
#   <out>/rasters/<crop>_yield_mean_<a>_<b>.tif   multi-year mean
#
#   Rscript scripts/32_run_multiyear.R <crop> <grid_database.csv> <weather_dir> \
#           [out_root] [start_year] [nyers] [max_grids]

args <- commandArgs(trailingOnly = TRUE)
crop        <- if (length(args) >= 1) args[1] else stop("crop required")
gdb_csv     <- if (length(args) >= 2) args[2] else stop("grid_database.csv required")
weather_dir <- if (length(args) >= 3) args[3] else "../Weather/W5E5"
out_root    <- if (length(args) >= 4) args[4] else "../Outputs"
start_year  <- if (length(args) >= 5) as.integer(args[5]) else 1979L
nyers       <- if (length(args) >= 6) as.integer(args[6]) else 41L
max_grids   <- if (length(args) >= 7) as.integer(args[7]) else NA

this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))
source(file.path(root, "R", "pipeline.R")); load_autocal(file.path(root, "R"))

registry <- load_crops(file.path(root, "config", "crops.csv"))
meta <- crop_meta(registry, crop)

gdb <- utils::read.csv(gdb_csv, stringsAsFactors = FALSE)
if (!is.na(max_grids) && nrow(gdb) > max_grids) gdb <- gdb[seq_len(max_grids), ]
doy <- as.integer(substr(gsub("[^0-9]", "", gdb$plant_date), 5, 7))
doy[is.na(doy) | doy <= 0] <- 152L
gdb$plant_date <- sprintf("%04d%03d", start_year, doy)

# Persistent run directory: DSSAT writes Summary.OUT, WARNING.OUT, Overview.OUT,
# PlantGro.OUT, the FileX and DSSBatch.v48 here, and they are KEPT for inspection.
work_dir <- file.path(out_root, "runs", crop)
res <- run_grid_multiyear(meta, gdb, weather_dir, work_dir, nyers, start_year)
cat("  DSSAT run dir (Summary.OUT, WARNING.OUT, FileX, batch):", normalizePath(work_dir), "\n")

# --- summary CSV ---
sum_dir <- file.path(out_root, "summary"); dir.create(sum_dir, recursive = TRUE, showWarnings = FALSE)
res <- res[order(res$GridID, res$year), c("GridID", "year", "sim", "lat", "lon")]
names(res)[names(res) == "sim"] <- "yield_kg_ha"
sum_csv <- file.path(sum_dir, sprintf("%s_summary.csv", crop))
utils::write.csv(res, sum_csv, row.names = FALSE)

# --- per-year rasters + multi-year mean ---
ras_dir <- file.path(out_root, "rasters"); dir.create(ras_dir, recursive = TRUE, showWarnings = FALSE)
years <- sort(unique(res$year[!is.na(res$year)]))
for (y in years) {
  d <- res[res$year == y, c("lon", "lat")]; d$sim <- res$yield_kg_ha[res$year == y]
  write_yield_raster(d, file.path(ras_dir, sprintf("%s_yield_%d.tif", crop, y)),
                     varname = sprintf("%s_yield_%d", crop, y))
}
mean_df <- aggregate(yield_kg_ha ~ GridID + lat + lon, data = res, FUN = mean, na.rm = TRUE)
names(mean_df)[names(mean_df) == "yield_kg_ha"] <- "sim"
write_yield_raster(mean_df, file.path(ras_dir, sprintf("%s_yield_mean_%d_%d.tif",
                   crop, start_year, start_year + nyers - 1L)),
                   varname = sprintf("%s_yield_mean", crop))

cat(sprintf("\n%s multi-year run complete (%d grids x %d years)\n",
            crop, length(unique(res$GridID)), length(years)))
cat("  summary CSV :", sum_csv, "\n")
cat(sprintf("  rasters     : %s/%s_yield_<year>.tif  (%d years) + mean\n",
            ras_dir, crop, length(years)))
cat(sprintf("  yield kg/ha : min %.0f  mean %.0f  max %.0f\n",
            min(res$yield_kg_ha, na.rm = TRUE), mean(res$yield_kg_ha, na.rm = TRUE),
            max(res$yield_kg_ha, na.rm = TRUE)))
