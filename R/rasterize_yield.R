# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-07 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/rasterize_yield.R
# =============================================================================
# Write simulated crop yields to a GeoTIFF (single band = yield, kg/ha).
# Points sit on a regular lon/lat grid; each is placed in its raster cell.

write_yield_raster <- function(df, out_tif, res = 0.5, crs = "EPSG:4326",
                               varname = "yield_kg_ha") {
  if (!requireNamespace("terra", quietly = TRUE))
    stop("The 'terra' package is required for raster output.")
  d <- df[is.finite(df$sim) & is.finite(df$lon) & is.finite(df$lat), ]
  if (nrow(d) == 0) stop("No finite yield/coordinate rows to rasterize.")

  e <- terra::ext(min(d$lon) - res / 2, max(d$lon) + res / 2,
                  min(d$lat) - res / 2, max(d$lat) + res / 2)
  tmpl <- terra::rast(e, resolution = res, crs = crs)
  pts <- terra::vect(d[, c("lon", "lat", "sim")], geom = c("lon", "lat"), crs = crs)
  r <- terra::rasterize(pts, tmpl, field = "sim")
  names(r) <- varname

  dir.create(dirname(out_tif), recursive = TRUE, showWarnings = FALSE)
  terra::writeRaster(r, out_tif, overwrite = TRUE,
                     gdal = c("COMPRESS=DEFLATE"), NAflag = -9999)
  invisible(r)
}
