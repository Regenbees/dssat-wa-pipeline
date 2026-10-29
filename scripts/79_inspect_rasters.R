# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-08 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/79_inspect_rasters.R
# =============================================================================
# INSPECT THE FINAL YIELD RASTERS (2026-10-08): what is in them, how many grid cells
# have data, minimum / maximum / spread of the values, how coverage changes by year,
# and a few red flags (non-positive values, extreme values). Needs only terra.
# Runs on the cluster (after: module load R GDAL PROJ SQLITE GEOS) or on your PC.
#
#   Rscript scripts/79_inspect_rasters.R <rasters_dir> [crops] [--domain-cells=2359] [--png]
#
#   <rasters_dir>   the folder holding one sub-folder per crop, e.g.
#                   results_finalrun/rasters_final   (cluster)   or   final_package/rasters   (PC)
#   --png           also write a quick preview image of the long-term mean raster per crop
#
# Writes into <rasters_dir>:  raster_inspection_summary.csv (one row per crop),
#                             raster_inspection_by_year.csv (one row per crop and year),
#                             raster_preview_<Crop>.png (with --png)

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/79_inspect_rasters.R <rasters_dir> [crops] [--domain-cells=2359] [--png]")
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
DIR <- normalizePath(pos[1])
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL
DOMAIN <- as.integer(getarg("domain-cells", "2359")); PNG <- "--png" %in% args
suppressMessages(library(terra))
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum"); if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)

summ <- list(); byyear <- list()
for (cr in CROPS) {
  d <- file.path(DIR, cr)
  yf <- list.files(d, pattern = sprintf("^%s_yield_[0-9]{4}[.]tif$", cr), full.names = TRUE)
  if (!length(yf)) { cat(sprintf("%-12s no yearly yield rasters in %s\n", cr, d)); next }
  yrs <- as.integer(sub(".*_yield_([0-9]{4})[.]tif$", "\\1", yf)); o <- order(yrs); yf <- yf[o]; yrs <- yrs[o]
  r <- rast(yf); names(r) <- as.character(yrs)
  v <- values(r, mat = TRUE)                                  # cells x years
  nc <- ncell(r); valid_by_year <- colSums(is.finite(v))
  any_data <- rowSums(is.finite(v)) > 0; all_data <- rowSums(is.finite(v)) == length(yrs)
  x <- v[is.finite(v)]; med <- stats::median(x); q <- stats::quantile(x, c(.01, .25, .75, .99), names = FALSE)
  cell_mean <- rowMeans(v, na.rm = TRUE); cell_mean[!any_data] <- NA
  mf <- file.path(d, sprintf("%s_yield_mean.tif", cr)); mr <- if (file.exists(mf)) values(rast(mf), mat = FALSE) else cell_mean; mr <- mr[is.finite(mr)]
  e <- ext(r)
  summ[[cr]] <- data.frame(crop = cr, yearly_layers = length(yrs), first_year = min(yrs), last_year = max(yrs),
    resolution_deg = res(r)[1], extent = sprintf("lon %.2f to %.2f, lat %.2f to %.2f", e[1], e[2], e[3], e[4]), cells_in_extent = nc,
    cells_with_any_data = sum(any_data), cells_with_data_every_year = sum(all_data), domain_grid_cells = DOMAIN,
    pct_of_domain_with_data = round(100 * sum(any_data) / DOMAIN, 1),
    valid_cells_per_year_min = min(valid_by_year), valid_cells_per_year_median = stats::median(valid_by_year), valid_cells_per_year_max = max(valid_by_year),
    values_total = length(x), value_min = round(min(x), 1), value_p01 = round(q[1], 1), value_p25 = round(q[2], 1), value_median = round(med, 1), value_p75 = round(q[3], 1),
    value_p99 = round(q[4], 1), value_max = round(max(x), 1), value_mean = round(mean(x), 1),
    values_zero_or_negative = sum(x <= 0), values_over_3x_median = sum(x > 3 * med),
    mean_raster_cells = length(mr), mean_raster_min = round(min(mr), 1), mean_raster_median = round(stats::median(mr), 1), mean_raster_max = round(max(mr), 1), stringsAsFactors = FALSE)
  byyear[[cr]] <- data.frame(crop = cr, year = yrs, valid_cells = valid_by_year, min = round(apply(v, 2, min, na.rm = TRUE), 1),
    median = round(apply(v, 2, stats::median, na.rm = TRUE), 1), mean = round(colMeans(v, na.rm = TRUE), 1), max = round(apply(v, 2, max, na.rm = TRUE), 1), stringsAsFactors = FALSE)
  s <- summ[[cr]]
  cat(sprintf("\n=== %s ===\n  %d yearly rasters, %d to %d, %.2f degree, extent %s\n  grid cells with data: %d of %d domain cells (%.1f%%); in every year: %d; per year: %d to %d (median %d)\n  yield values (kg/ha): min %.0f | 1%% %.0f | median %.0f | 99%% %.0f | max %.0f | mean %.0f\n  red flags: %d values <= 0, %d values above 3x the median\n  long-term mean raster: %d cells, min %.0f, median %.0f, max %.0f\n",
              cr, s$yearly_layers, s$first_year, s$last_year, s$resolution_deg, s$extent, s$cells_with_any_data, DOMAIN, s$pct_of_domain_with_data, s$cells_with_data_every_year,
              s$valid_cells_per_year_min, s$valid_cells_per_year_max, round(s$valid_cells_per_year_median), s$value_min, s$value_p01, s$value_median, s$value_p99, s$value_max, s$value_mean,
              s$values_zero_or_negative, s$values_over_3x_median, s$mean_raster_cells, s$mean_raster_min, s$mean_raster_median, s$mean_raster_max))
  if (PNG) tryCatch({ png(file.path(DIR, sprintf("raster_preview_%s.png", cr)), width = 900, height = 700, res = 110)
    plot(if (file.exists(mf)) rast(mf) else app(r, mean, na.rm = TRUE), main = sprintf("%s: simulated yield, long-term mean (kg/ha)", cr)); dev.off() }, error = function(e) message("  (preview not drawn: ", conditionMessage(e), ")"))
}
if (length(summ)) {
  utils::write.csv(do.call(rbind, summ), file.path(DIR, "raster_inspection_summary.csv"), row.names = FALSE)
  utils::write.csv(do.call(rbind, byyear), file.path(DIR, "raster_inspection_by_year.csv"), row.names = FALSE)
  cat("\n->", file.path(DIR, "raster_inspection_summary.csv"), "and raster_inspection_by_year.csv\n")
}
