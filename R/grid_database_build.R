# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-07 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/grid_database_build.R
# =============================================================================
# Build a grid database (for FileX generation) AND an aligned observations file
# (for validation) for one crop, directly from the observed-yield table.
#
# The two outputs share row order, so treatment N in the generated FileX
# corresponds to row N of the observations -> the validation join is by TRNO.
#
# WSTA (weather station) is set to the GridID, so DSSAT resolves the per-grid
# weather file <GridID><YYNN>.WTH (e.g. AAAA7941.WTH) once those files are in
# the DSSAT Weather directory (or staged into the run dir).

# length-safe: never call is.na() on a multi-element object inside `||`
`%||%` <- function(a, b) if (is.null(a) || (length(a) == 1 && is.na(a))) b else a

# Default sowing day-of-year per crop (West-Africa main rainy season; editable).
PLANT_DOY <- c(Rice = 166, Maize = 152, Sorghum = 175,
               PearlMillet = 180, Cassava = 152)

# obs_df : output of prepare_observations() (must have GridID, yield_obs, Lon, Lat;
#          may have `year` when agg = "none").
# meta   : crop registry row (supplies default cultivar/soil from the template).
# year   : simulation year to plant in (used when obs has no per-row year).
# weather_suffix : appended to GridID to form the 8-char WSTA, which DSSAT maps
#          directly to <WSTA>.WTH. Default "7941" = 1979 start, 41 years
#          (matches the W5E5 files); change if the file naming differs.
grid_db_from_observations <- function(obs_df, crop, meta, year,
                                       plant_doy = NULL, weather_suffix = "7941",
                                       defaults = list()) {
  tv <- extract_filex(meta$template)            # template cultivar/soil defaults
  doy <- plant_doy %||% (if (crop %in% names(PLANT_DOY)) PLANT_DOY[[crop]] else 152)
  yr <- if (!is.null(obs_df$year)) obs_df$year else rep(year, nrow(obs_df))

  db <- data.frame(
    grid_id       = obs_df$GridID,
    crop          = crop,
    cultivar      = defaults$cultivar   %||% tv$cultivar,
    cultivar_name = defaults$cultivar_name %||% tv$cultivar_name,
    soil_id       = defaults$soil_id    %||% tv$soil_id,
    # 8-char WSTA -> DSSAT opens <GridID><suffix>.WTH directly (multi-year file)
    weather       = paste0(obs_df$GridID, weather_suffix),
    plant_date    = sprintf("%04d%03d", as.integer(yr), as.integer(doy)),
    irrigation    = defaults$irrigation %||% "rainfed",
    nitrogen      = defaults$nitrogen   %||% "none",
    plant_pop     = -99, row_spacing = -99, plant_depth = -99,
    lat = obs_df$Lat, lon = obs_df$Lon, elev = -99,
    stringsAsFactors = FALSE)

  obs_aligned <- data.frame(
    TRNO = seq_len(nrow(db)),
    GridID = obs_df$GridID,
    yield_obs = obs_df$yield_obs,
    country = if (!is.null(obs_df$country)) obs_df$country else NA,
    lat = obs_df$Lat, lon = obs_df$Lon,
    stringsAsFactors = FALSE)

  list(db = db, obs = obs_aligned)
}
