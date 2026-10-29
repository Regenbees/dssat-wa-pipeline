# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-17 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/27_extract_isimip_crop_calendar.R
# =============================================================================
# Extract sowing (planting) dates from the ISIMIP3b / GGCMI Phase 3 2015soc crop
# calendars for the project's grids.
#
# Source files (downloaded from data.isimip.org -> files.isimip.org):
#   ISIMIP_CropCalendar/2015soc/ggcmi-crop-calendar-phase3_2015soc_<crop>_<irr>.nc
#   vars: planting_day, maturity_day, growing_season_length (day of year / days)
#
# Writes ISIMIP_CropCalendar/sowing_dates_2015soc.csv:
#   GridID, Country, Lon, Lat, crop, irrigation, planting_day, maturity_day,
#   growing_season_length
#
#   Rscript scripts/27_extract_isimip_crop_calendar.R

suppressMessages(library(terra))
this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, "..")); repo <- normalizePath(file.path(root, ".."))

caldir <- file.path(repo, "ISIMIP_CropCalendar", "2015soc")
# project crop -> ISIMIP crop code (ri1 = main rice season; ri2 = 2nd season)
CROP_NC <- c(Maize = "mai", Rice = "ri1", Cassava = "cas",
             PearlMillet = "mil", Sorghum = "sor")
IRR <- c(rainfed = "noirr", irrigated = "firr")
VARS <- c("planting_day", "maturity_day", "growing_season_length")

gm <- utils::read.csv(file.path(repo, "project", "Maize", "grid_main.csv"), stringsAsFactors = FALSE)
co <- gm[, c("lon", "lat")]
sow0 <- utils::read.csv(file.path(repo, "ISIMIP_Sowing", "ISIMIP_Sowing_Dates.csv"),
                        stringsAsFactors = FALSE)
country <- sow0$Country[match(gm$grid_id, sow0$GridID)]

out <- list()
for (nm in names(CROP_NC)) {
  for (ir in names(IRR)) {
    f <- file.path(caldir, sprintf("ggcmi-crop-calendar-phase3_2015soc_%s_%s.nc",
                                   CROP_NC[[nm]], IRR[[ir]]))
    if (!file.exists(f)) { message("missing: ", basename(f)); next }
    d <- data.frame(GridID = gm$grid_id, Country = country, Lon = gm$lon, Lat = gm$lat,
                    crop = nm, irrigation = ir, stringsAsFactors = FALSE)
    for (v in VARS) {
      r <- rast(f, subds = v)
      d[[v]] <- round(terra::extract(r, co)[, 2])
    }
    out[[length(out) + 1L]] <- d
    message(sprintf("  %-12s %-9s planting_day: %d/%d grids with data",
      nm, ir, sum(is.finite(d$planting_day)), nrow(d)))
  }
}
cal <- do.call(rbind, out)
outf <- file.path(repo, "ISIMIP_CropCalendar", "sowing_dates_2015soc.csv")
utils::write.csv(cal, outf, row.names = FALSE)

cat("\n=== sowing (planting_day, DOY) summary over project grids ===\n")
s <- do.call(rbind, lapply(split(cal, list(cal$crop, cal$irrigation), drop = TRUE), function(d) {
  p <- d$planting_day[is.finite(d$planting_day)]
  data.frame(crop = d$crop[1], irrigation = d$irrigation[1], n_grids = length(p),
             min = if (length(p)) min(p) else NA, median = if (length(p)) stats::median(p) else NA,
             max = if (length(p)) max(p) else NA,
             mean_season_len = round(mean(d$growing_season_length, na.rm = TRUE)))
}))
print(s[order(s$crop, s$irrigation), ], row.names = FALSE)
cat("\nWrote:", outf, "\n")
