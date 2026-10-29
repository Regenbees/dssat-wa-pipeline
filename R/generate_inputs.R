# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-07 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/generate_inputs.R
# =============================================================================
# Generate the full per-crop input-database folder from a grid + options.
# Used by both the Shiny app (app.R) and command-line setup. Region-agnostic:
# values are pre-filled where regional data is supplied, else left as -99/blank.

`%||%` <- function(a, b) if (is.null(a) || (length(a) == 1 && is.na(a))) b else a

# Read grid ids + lon/lat from a shapefile (.shp) or its .dbf.
read_grid <- function(path) {
  dbf <- if (grepl("\\.shp$", path, ignore.case = TRUE))
           sub("\\.shp$", ".dbf", path, ignore.case = TRUE) else path
  if (!file.exists(dbf)) stop(sprintf("Cannot find attribute table (.dbf) for %s", path))
  d <- foreign::read.dbf(dbf, as.is = TRUE)
  idc  <- intersect(c("GridID", "grid_id", "ID", "GRIDID", "gridid"), names(d))[1]
  lonc <- intersect(c("Long", "Lon", "lon", "LONG", "X", "x"), names(d))[1]
  latc <- intersect(c("Lat", "lat", "LAT", "Y", "y"), names(d))[1]
  if (is.na(idc))
    stop("No grid-ID column found. The shapefile needs a column named 'GridID'.")
  if (is.na(lonc) || is.na(latc)) {
    shp <- sub("\\.dbf$", ".shp", dbf, ignore.case = TRUE)
    g <- sf::st_read(shp, quiet = TRUE)
    ct <- sf::st_coordinates(sf::st_centroid(sf::st_geometry(g)))
    return(data.frame(grid_id = as.character(d[[idc]]), lon = ct[, 1], lat = ct[, 2],
                      stringsAsFactors = FALSE))
  }
  data.frame(grid_id = as.character(d[[idc]]), lon = as.numeric(d[[lonc]]),
             lat = as.numeric(d[[latc]]), stringsAsFactors = FALSE)
}

# Pivot the long cultivar table (crop, cultivar, param, value) to WIDE
# (crop, variety_name, <coef columns>) for one crop.
cultivars_wide <- function(long, crop) {
  cc <- long[long$crop == crop, ]
  if (nrow(cc) == 0) return(data.frame(crop = crop, variety_name = character(0)))
  vars <- unique(cc$cultivar); params <- unique(cc$param)
  m <- data.frame(crop = crop, variety_name = vars, stringsAsFactors = FALSE)
  key <- paste(cc$cultivar, cc$param)
  for (p in params) m[[p]] <- cc$value[match(paste(vars, p), key)]
  m
}

# Repoint a crop's template/cultivar paths to the user's DSSAT install folder.
remap_dssat_paths <- function(meta, dssat_dir) {
  if (is.null(dssat_dir) || !nzchar(dssat_dir)) return(meta)
  dssat_dir <- gsub("\\\\", "/", dssat_dir)
  for (k in c("template", "cultivar_file"))
    if (!is.null(meta[[k]]))
      meta[[k]] <- sub("(?i)^[A-Za-z]:/DSSAT[0-9]+", dssat_dir, gsub("\\\\", "/", meta[[k]]), perl = TRUE)
  meta
}

# One-line description per generated file (for the app's "files to edit" table).
FILE_DESC <- c(
  grid_main.csv = "grid_id, weather_id, lat, lon, soil_id, elevation",
  sowing_dates.csv = "planting calendar (DOY pre-filled where available)",
  fertilizer.csv = "fertiliser applications (multi-row: appl_no, date, material, N/P/K)",
  irrigation.csv = "irrigation (multi-row: rainfed/automatic/reported, amount, date)",
  tillage.csv = "tillage (multi-row: date, implement, depth)",
  initial_conditions.csv = "residue, initial soil water/N (blank = default)",
  simulation_controls.csv = "sim type, start/end year, NYERS, water/N switches",
  automatic_management.csv = "planting/irrigation/N/harvest windows (auto mode)",
  coefficient_ranges.csv = "coefficient min/max (DSSAT) + sensitivity-based step",
  cultivars_initial.csv = "WIDE: crop, variety_name, one column per coefficient",
  observations.csv = "grid_id, year, observed yield (validation)",
  README_INPUTS.md = "guide to every file/column")

# Elevation (m) per grid from a DEM raster; -99 where no DEM or off-grid.
fill_elevation <- function(coords, dem_path) {
  n <- nrow(coords)
  if (is.null(dem_path) || !file.exists(dem_path) ||
      !requireNamespace("terra", quietly = TRUE)) return(rep(-99, n))
  e <- tryCatch({
    r <- terra::rast(dem_path)
    v <- terra::extract(r, cbind(coords$lon, coords$lat))[, 1]
    ifelse(is.finite(v), round(v), -99)
  }, error = function(e) rep(-99, n))
  e
}

# Write every input database for ONE crop into out_dir (+ a per-crop Excel with a
# descriptions sheet). Returns a data.frame of the files created.
# opts: wsuffix, sim_type, start_year, end_year, isimip_df, ranges_default,
#       cultivars_long, obs_aligned, soil_default, dssat_dir, dem_path
generate_crop_inputs <- function(crop, meta, grids, coords, out_dir, opts = list()) {
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  meta <- remap_dssat_paths(meta, opts$dssat_dir)
  wsuffix <- opts$wsuffix %||% "7941"
  start_year <- opts$start_year %||% opts$year %||% 2000
  end_year   <- opts$end_year %||% start_year
  sim_type   <- opts$sim_type %||% "seasonal"
  tv <- tryCatch(extract_filex(meta$template), error = function(e) list(soil_id = -99))
  soil <- opts$soil_default %||% tv$soil_id %||% -99
  ix <- match(grids, coords$grid_id)
  co <- coords[ix, ]

  # 1. grid master (elevation from DEM if available)
  grid_main <- data.frame(
    grid_id = grids, field_id = substr(grids, 1, 8),
    weather_id = paste0(grids, wsuffix),
    lat = co$lat, lon = co$lon, soil_id = soil,
    elevation = fill_elevation(co, opts$dem_path),
    stringsAsFactors = FALSE)
  utils::write.csv(grid_main, file.path(out_dir, "grid_main.csv"), row.names = FALSE)

  # 2. full DSSAT management set (planting, IC, fertilizer, organic, irrigation,
  #    tillage, chemical, automatic_management, simulation_controls)
  isimip <- if (is.null(opts$isimip_df))
    data.frame(GridID = character(0), crop = character(0), planting_day = integer(0)) else
    opts$isimip_df
  mtab <- crop_management_tables(grids, isimip, crop, sim_type = sim_type,
                                 start_year = start_year, end_year = end_year)
  write_management_tables(mtab, out_dir, write_xlsx = FALSE)

  # 3. coefficient ranges (from the shipped DSSAT default DB)
  rd <- opts$ranges_default; cranges <- NULL
  if (!is.null(rd)) {
    sub <- rd[rd$model == meta$run_module | toupper(rd$crop) == toupper(crop), ]
    if (nrow(sub)) { cranges <- sub
      utils::write.csv(sub, file.path(out_dir, "coefficient_ranges.csv"), row.names = FALSE) }
  }

  # 4. cultivars_initial (WIDE)
  cult <- NULL
  if (!is.null(opts$cultivars_long)) {
    cult <- cultivars_wide(opts$cultivars_long, crop)
    utils::write.csv(cult, file.path(out_dir, "cultivars_initial.csv"), row.names = FALSE)
  }

  # 5. observations
  if (!is.null(opts$obs_aligned))
    utils::write.csv(opts$obs_aligned, file.path(out_dir, "observations.csv"), row.names = FALSE)

  # 6. Excel workbook: every table as a sheet + a descriptions sheet
  all_tabs <- c(list(grid_main = grid_main), mtab)
  if (!is.null(cranges)) all_tabs$coefficient_ranges <- cranges
  if (!is.null(cult))    all_tabs$cultivars_initial <- cult
  if (requireNamespace("writexl", quietly = TRUE)) {
    desc <- build_descriptions(all_tabs)
    tryCatch(writexl::write_xlsx(c(all_tabs, list(descriptions = desc)),
             file.path(out_dir, sprintf("%s_inputs.xlsx", crop))), error = function(e) NULL)
  }

  # 7. README
  writeLines(c(sprintf("# %s inputs", crop), "",
    "Edit the CSVs (or the *_inputs.xlsx sheets), then Build. -99 / rainfed = not applied.",
    "Multiple applications are WIDE columns: app1_*, app2_*, app3_* (fertilizer,",
    "organic, irrigation, tillage, chemical). See the 'descriptions' sheet in the",
    "Excel workbook for what every column means."),
    file.path(out_dir, "README_INPUTS.md"))

  fs <- list.files(out_dir)
  data.frame(crop = crop, file = fs,
             location = normalizePath(file.path(out_dir, fs), mustWork = FALSE),
             description = ifelse(paste0(sub("\\.csv$", "", fs)) %in% names(all_tabs),
                                  "input table", ""),
             stringsAsFactors = FALSE)
}
