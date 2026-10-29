# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/observations_prep.R
# =============================================================================
# Turn the combined West-Africa observed-yield table into a framework-ready
# observations file keyed by GridID, for one crop / source / period.
#
# Input columns: GridID, Year, Crop, country, Lon, Lat, yield, Source
# Output columns: GridID, yield_obs (+ year and n_years depending on `agg`).
#
# Crop names differ between the observations and the DSSAT registry
# (obs "Millet" == registry "PearlMillet"); map with OBS_CROP.

# registry crop name -> observed-table crop name
OBS_CROP <- c(Rice = "Rice", Maize = "Maize", Sorghum = "Sorghum",
              PearlMillet = "Millet", Cassava = "Cassava")

prepare_observations <- function(csv, crop, source = NULL, years = NULL,
                                 agg = c("mean", "median", "none"),
                                 min_yield = 0, max_yield = Inf) {
  agg <- match.arg(agg)
  obs_crop <- if (crop %in% names(OBS_CROP)) OBS_CROP[[crop]] else crop

  d <- utils::read.csv(csv, stringsAsFactors = FALSE)
  # normalise country spelling inconsistencies in the source table
  if ("country" %in% names(d)) {
    d$country <- trimws(d$country)
    d$country[d$country == "NIger"] <- "Niger"
  }
  d$yield <- suppressWarnings(as.numeric(d$yield))
  d <- d[!is.na(d$yield) & d$yield > min_yield & d$yield <= max_yield, ]
  d <- d[d$Crop == obs_crop, ]
  if (nrow(d) == 0)
    stop(sprintf("No observations for crop '%s' (obs name '%s').", crop, obs_crop))
  if (!is.null(source)) d <- d[d$Source %in% source, ]
  if (!is.null(years))  d <- d[d$Year >= years[1] & d$Year <= years[2], ]
  if (nrow(d) == 0)
    stop("No observations left after source/year filtering.")

  if (agg == "none") {
    out <- data.frame(GridID = d$GridID, year = d$Year, yield_obs = d$yield,
                      Lon = d$Lon, Lat = d$Lat, stringsAsFactors = FALSE)
    return(out[order(out$GridID, out$year), ])
  }

  fn <- if (agg == "median") stats::median else mean
  ag <- aggregate(yield ~ GridID, data = d, FUN = fn)
  names(ag)[2] <- "yield_obs"
  ag$n_years <- aggregate(yield ~ GridID, data = d, FUN = length)$yield
  # one country/coordinate per GridID
  meta <- d[!duplicated(d$GridID), c("GridID", "country", "Lon", "Lat")]
  ag <- merge(ag, meta, by = "GridID", all.x = TRUE)
  ag[order(ag$GridID), ]
}
