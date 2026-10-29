# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/grid_database.R
# =============================================================================
# Load and validate the grid input database (one row per grid cell x crop).
#
# The database is the single place a user populates per-cell inputs — variety,
# soil type, weather, planting date, irrigation and nitrogen management — after
# extracting grid IDs from their shapefile. It is a plain CSV so it can be
# edited in Excel or produced by a GIS export.

GRID_REQUIRED <- c("grid_id", "crop", "cultivar", "soil_id", "weather", "plant_date")
GRID_OPTIONAL <- c("cultivar_name", "irrigation", "nitrogen", "plant_pop",
                   "row_spacing", "plant_depth", "lat", "lon", "elev")

load_grid_database <- function(path) {
  db <- utils::read.csv(path, stringsAsFactors = FALSE, check.names = FALSE)
  miss <- setdiff(GRID_REQUIRED, names(db))
  if (length(miss))
    stop(sprintf("Grid database missing required columns: %s",
                 paste(miss, collapse = ", ")))
  if (nrow(db) == 0L) stop("Grid database is empty.")
  if (any(duplicated(db$grid_id)))
    warning("Duplicate grid_id values found; each row still becomes a treatment.")
  # normalise optional columns so builders can rely on them existing
  for (col in GRID_OPTIONAL) if (!col %in% names(db)) db[[col]] <- NA
  db$irrigation[is.na(db$irrigation) | db$irrigation == ""] <- "rainfed"
  db$nitrogen[is.na(db$nitrogen) | db$nitrogen == ""] <- "none"
  db
}

# Convert a date to DSSAT's 5-digit YYDOY (2-digit year + day-of-year).
# Accepts "YYYY-MM-DD", "YYYY/MM/DD", a 7-digit "YYYYDDD", or an already-5-digit
# "YYDDD" string.
to_dssat_date <- function(x) {
  x <- trimws(as.character(x))
  if (grepl("^[0-9]{5}$", x)) return(x)
  if (grepl("^[0-9]{7}$", x)) {
    yr <- as.integer(substr(x, 1, 4)); doy <- as.integer(substr(x, 5, 7))
    return(sprintf("%02d%03d", yr %% 100, doy))
  }
  d <- as.Date(x, tryFormats = c("%Y-%m-%d", "%Y/%m/%d", "%d/%m/%Y"))
  if (is.na(d)) stop(sprintf("Unrecognised date: '%s'", x))
  yr <- as.integer(format(d, "%Y"))
  doy <- as.integer(format(d, "%j"))
  sprintf("%02d%03d", yr %% 100, doy)
}
