# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-17 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/30_sowing_window_clean.R
# =============================================================================
# Sowing window sheet: SOWING DATE, FIRST DATE, LAST DATE per grid x crop,
# with implausible sowing dates removed as outliers.
#
# All pixels are RAINFED -> ISIMIP 2015soc *noirr* calendars.
#
# Outlier rule -- LATITUDE-AWARE, because the rain belt moves north with the
# monsoon and a single DOY cutoff cannot express that (it would either allow
# 1-Apr sowing in the Sahara or reject the legitimate late-March sowing of the
# southern first season):
#   lat <8N  (bimodal)      min DOY  80 (21-Mar) - major rains of the 1st season
#   lat 8-12N               min DOY 120 (01-May)
#   lat 12-16N              min DOY 150 (30-May)
#   lat >16N (Sahel/Sahara) min DOY 170 (19-Jun) - onset late Jun/early Jul
# and mirrored for the MAXIMUM (the rain belt retreats south from Sep):
#   lat <8N  max DOY 300 (27-Oct) | 8-12N max 260 (17-Sep)
#   lat 12-16N max DOY 230 (18-Aug) | >16N max 210 (29-Jul) - rains stop ~Sep
# Implausible dates are SUBSTITUTED (not dropped) with the median of the
# plausible grids of the same crop in the same latitude band -- all locations are
# simulated, so every grid must keep a date. Grids with no ISIMIP date at all
# (coastal cells the 0.5-deg land mask misses) are interpolated from the K
# nearest grids that have one. The crop mask is NOT applied (info only).
# Refs: MDPI Climate 12:44 (safe sowing windows W Africa, 25 May-21 Oct);
#       MDPI Agronomy 13:167 (optimal sowing windows, rainfed W Africa);
#       rain belt onset ~8N in May -> ~16N by July, Sahel safe sowing ~8 July;
#       FEWS NET / GIEWS Cote d'Ivoire (S. planting completed by end April).
#
# Writes sowing_window_master.xlsx at the repo root.
#   Rscript scripts/30_sowing_window_clean.R [half_window] [unused] [max_doy] [knn]

suppressMessages(library(terra))
args <- commandArgs(trailingOnly = TRUE)
HW   <- if (length(args) >= 1) as.integer(args[1]) else 20L
MIND <- if (length(args) >= 2) as.integer(args[2]) else 80L   # superseded by min_sow_for_lat()
MAXD <- if (length(args) >= 3) as.integer(args[3]) else 300L
KNN  <- if (length(args) >= 4) as.integer(args[4]) else 5L   # neighbours for gap-filling

this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, "..")); repo <- normalizePath(file.path(root, ".."))
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")

cal <- utils::read.csv(file.path(repo, "ISIMIP_CropCalendar", "sowing_dates_2015soc.csv"),
                       stringsAsFactors = FALSE)
cal <- cal[cal$irrigation == "rainfed", ]
lab <- function(d) ifelse(is.na(d), NA_character_,
  format(as.Date(d - 1, origin = "2001-01-01"), "%d-%b"))

# MINIMUM plausible sowing depends on LATITUDE, not on a single DOY cutoff: the
# West African rain belt moves north with the monsoon -- onset ~8N in May,
# reaching ~16N by July -- while the bimodal south (<8N) starts with the major
# rains in late March. A flat cutoff either allows 1-Apr sowing in the Sahara or
# rejects the legitimate late-March sowing of the southern first season.
# The MAXIMUM is latitude-aware for the same reason, mirrored: the rain belt
# RETREATS south from September, so the last date a rainfed crop can still be
# established moves earlier as you go north. In the Sahel the rains stop ~Sep, so
# sowing past late July leaves no season; the bimodal south still has its second
# rains into Nov.
LAT_BREAKS <- c(-Inf, 8, 12, 16, Inf)
LAT_LABELS <- c("<8N (bimodal)", "8-12N", "12-16N", ">16N (Sahel/Sahara)")
LAT_MIN_DOY <- c(80, 120, 150, 170)     # 21-Mar | 01-May | 30-May | 19-Jun
LAT_MAX_DOY <- c(300, 260, 230, 210)    # 27-Oct | 17-Sep | 18-Aug | 29-Jul
lat_band <- function(lat) cut(lat, LAT_BREAKS, labels = LAT_LABELS)
min_sow_for_lat <- function(lat) LAT_MIN_DOY[as.integer(lat_band(lat))]
max_sow_for_lat <- function(lat) LAT_MAX_DOY[as.integer(lat_band(lat))]

# ISIMIP fills the crop calendar globally, so a Saharan grid still gets a sowing
# date. The cropland AREA mask is what tells us the crop is actually grown there.
ndir <- file.path(repo, "04. CLIMAKID-WA (Agri Data)-20260707T095245Z-3-001",
                  "04. CLIMAKID-WA (Agri Data)",
                  "Crop Details_ Mask, Area, Irrigation, Nitrogen")
AREA_PFX <- c(Maize = "MAIZE", Rice = "RICE", Cassava = "CASSAVA",
              PearlMillet = "PMILL", Sorghum = "SORGH")

# ---- long table: sowing / first / last, with outliers removed ---------------
rows <- list()
for (cr in CROPS) {
  cc <- cal[cal$crop == cr, ]
  s <- cc$planting_day
  af <- file.path(ndir, paste0(AREA_PFX[[cr]], "_Area_05p.tif"))
  area <- if (file.exists(af)) terra::extract(rast(af), cc[, c("Lon", "Lat")])[, 2] else NA_real_
  area[!is.finite(area)] <- 0
  band <- lat_band(cc$Lat)
  mind_i <- min_sow_for_lat(cc$Lat); maxd_i <- max_sow_for_lat(cc$Lat)
  reason <- ifelse(!is.finite(s), "no ISIMIP data",
             ifelse(is.finite(s) & s < mind_i,
               sprintf("sown DOY %d before rains onset at %.2fN (min %d for %s)",
                       as.integer(s), cc$Lat, mind_i, as.character(band)),
              ifelse(is.finite(s) & s > maxd_i,
                sprintf("sown DOY %d after rains retreat at %.2fN (max %d for %s)",
                        as.integer(s), cc$Lat, maxd_i, as.character(band)), NA)))
  out <- !is.na(reason)
  s_clean <- ifelse(out, NA_integer_, s)                 # implausible -> drop
  # ALL locations are simulated, so an implausible grid still needs a date: take
  # the median of the plausible grids of the same crop in the SAME LATITUDE BAND
  # (latitude, not country, is what drives sowing), then the crop median clamped
  # to that band's minimum where a band has none.
  bmed <- tapply(s_clean, band, stats::median, na.rm = TRUE)
  overall <- stats::median(s_clean, na.rm = TRUE)
  by_band <- as.numeric(bmed[as.integer(band)])
  need <- out & is.finite(s)
  s_final <- s_clean
  s_final[need] <- ifelse(is.finite(by_band[need]), by_band[need],
                          pmax(mind_i[need], overall, na.rm = TRUE))
  # never let a substituted date fall outside its own band's [min, max]
  s_final[need] <- pmin(pmax(s_final[need], mind_i[need]), maxd_i[need])
  s_final <- round(s_final)
  src <- ifelse(!need, "ISIMIP 2015soc", "substituted: latitude-band median")
  src[!is.finite(s)] <- "no ISIMIP data"
  # Grids with NO ISIMIP date at all (coastal cells the 0.5-deg land mask misses)
  # are INTERPOLATED from the K nearest grids that do have one.
  gap <- !is.finite(s_final); hv <- which(!gap)
  if (any(gap) && length(hv)) {
    for (i in which(gap)) {
      dd <- (cc$Lon[hv] - cc$Lon[i])^2 + (cc$Lat[hv] - cc$Lat[i])^2
      nn <- hv[order(dd)][seq_len(min(KNN, length(hv)))]
      s_final[i] <- round(stats::median(s_final[nn]))
      src[i] <- sprintf("interpolated: median of %d nearest grids", length(nn))
    }
  }
  f <- s_final - HW; l <- s_final + HW
  f[!is.na(f) & f < 1] <- 1L
  roll <- !is.na(l) & l > 365
  l[roll] <- l[roll] - 365L                              # rolls into next year
  rows[[cr]] <- data.frame(
    GridID = cc$GridID, Country = cc$Country, Lon = cc$Lon, Lat = cc$Lat, crop = cr,
    lat_band = as.character(band), min_sowing_for_lat = mind_i,
    max_sowing_for_lat = maxd_i,
    sowing_doy = s_final, first_doy = f, last_doy = l,
    sowing_date = lab(s_final), first_date = lab(f), last_date = lab(l),
    window_rolls_year = ifelse(is.na(s_final), NA, roll),
    outlier_removed = out, outlier_reason = reason, sowing_source = src,
    crop_area = round(area, 1), has_cropland = area > 0,   # info only - NOT filtered
    raw_sowing_doy = s, raw_sowing_date = lab(s), stringsAsFactors = FALSE)
}
long <- do.call(rbind, rows); rownames(long) <- NULL
keep <- long                       # ALL locations simulated (no crop-mask filter)
drop <- long[long$outlier_removed, ]

# ---- wide: one block of columns per crop -----------------------------------
base <- unique(cal[, c("GridID", "Country", "Lon", "Lat")]); base <- base[order(base$GridID), ]
wide <- base
for (cr in CROPS) {
  d <- long[long$crop == cr, ]; i <- match(wide$GridID, d$GridID)
  wide[[paste0(cr, "_sowing")]] <- d$sowing_date[i]
  wide[[paste0(cr, "_first")]]  <- d$first_date[i]
  wide[[paste0(cr, "_last")]]   <- d$last_date[i]
}

# ---- summary of what changed ------------------------------------------------
summ <- do.call(rbind, lapply(CROPS, function(cr) {
  d <- long[long$crop == cr, ]
  n_sub <- sum(d$outlier_removed & is.finite(d$raw_sowing_doy))
  data.frame(crop = cr, grids = sum(is.finite(d$raw_sowing_doy)),
    outliers_substituted = n_sub,
    pct_substituted = round(100 * n_sub / max(1, sum(is.finite(d$raw_sowing_doy))), 1),
    with_sowing_date = sum(is.finite(d$sowing_doy)),
    sow_min = suppressWarnings(min(d$sowing_doy, na.rm = TRUE)),
    sow_median = suppressWarnings(stats::median(d$sowing_doy, na.rm = TRUE)),
    sow_max = suppressWarnings(max(d$sowing_doy, na.rm = TRUE)),
    sow_median_date = lab(suppressWarnings(stats::median(d$sowing_doy, na.rm = TRUE))),
    stringsAsFactors = FALSE) }))

rules <- data.frame(
  item = c("irrigation", "source", "half_window_days",
           "min_sowing lat <8N (bimodal)", "min_sowing lat 8-12N",
           "min_sowing lat 12-16N", "min_sowing lat >16N (Sahel/Sahara)",
           "max_sowing lat <8N", "max_sowing lat 8-12N", "max_sowing lat 12-16N",
           "max_sowing lat >16N", "substitution", "gap_fill",
           "crop_mask", "reference_1", "reference_2", "reference_3"),
  value = c("rainfed only (noirr)", "ISIMIP3b 2015soc GGCMI crop calendars", HW,
    sprintf("DOY %d (%s) - major rains of the southern first season", LAT_MIN_DOY[1], lab(LAT_MIN_DOY[1])),
    sprintf("DOY %d (%s)", LAT_MIN_DOY[2], lab(LAT_MIN_DOY[2])),
    sprintf("DOY %d (%s)", LAT_MIN_DOY[3], lab(LAT_MIN_DOY[3])),
    sprintf("DOY %d (%s) - Sahel onset late Jun/early Jul", LAT_MIN_DOY[4], lab(LAT_MIN_DOY[4])),
    sprintf("DOY %d (%s) - bimodal 2nd rains run into Nov", LAT_MAX_DOY[1], lab(LAT_MAX_DOY[1])),
    sprintf("DOY %d (%s)", LAT_MAX_DOY[2], lab(LAT_MAX_DOY[2])),
    sprintf("DOY %d (%s)", LAT_MAX_DOY[3], lab(LAT_MAX_DOY[3])),
    sprintf("DOY %d (%s) - Sahel rains stop ~Sep", LAT_MAX_DOY[4], lab(LAT_MAX_DOY[4])),
    "implausible -> median of plausible grids of the same crop in the same latitude band",
    sprintf("no ISIMIP date -> median of the %d nearest grids that have one", KNN),
    "NOT applied - all locations are simulated (crop_area kept as info only)",
    "MDPI Climate 12:44 - safe sowing windows W Africa (25 May - 21 Oct)",
    "MDPI Agronomy 13:167 - optimal sowing windows, rainfed W Africa",
    "Rain belt: onset ~8N in May -> ~16N by July; S. Cote d'Ivoire/Ghana major rains Mar/Apr, planting done by end Apr"),
  stringsAsFactors = FALSE)

desc <- data.frame(column = c("sowing_doy", "first_doy", "last_doy", "sowing_date",
    "first_date", "last_date", "window_rolls_year", "outlier_removed",
    "outlier_reason", "sowing_source", "crop_area", "has_cropland", "raw_sowing_doy"),
  description = c("Sowing day-of-year USED (outliers replaced by a plausible date)",
    sprintf("Window opens = sowing - %d d", HW), sprintf("Window closes = sowing + %d d", HW),
    "Sowing as a calendar date", "First date as a calendar date", "Last date as a calendar date",
    "TRUE if the window crosses 31 Dec into the next year",
    "TRUE if the original ISIMIP sowing date was implausible and was replaced",
    "Why it was replaced",
    "ISIMIP 2015soc | substituted: country median | substituted: crop median",
    "Cropland area of this crop in the grid (INFO ONLY - not filtered; all locations are simulated)",
    "TRUE if crop_area > 0 (info only)",
    "The original ISIMIP sowing DOY, before cleaning"),
  stringsAsFactors = FALSE)

outx <- file.path(repo, "sowing_window_master.xlsx")
if (requireNamespace("writexl", quietly = TRUE))
  writexl::write_xlsx(list(sowing_window = keep, by_crop_wide = wide,
    outliers_substituted = drop[, c("GridID", "Country", "Lon", "Lat", "crop",
      "raw_sowing_doy", "raw_sowing_date", "outlier_reason",
      "sowing_doy", "sowing_date", "sowing_source")],
    summary = summ, rules_and_sources = rules, descriptions = desc), outx)
utils::write.csv(keep, file.path(repo, "sowing_window_master.csv"), row.names = FALSE)

cat("=== sowing cleaning (rainfed): latitude-aware WINDOW ===\n")
cat(paste(sprintf("  %-22s DOY %3d-%3d  (%s - %s)", LAT_LABELS, LAT_MIN_DOY, LAT_MAX_DOY,
                  lab(LAT_MIN_DOY), lab(LAT_MAX_DOY)), collapse = "\n"), "\n\n")
print(summ, row.names = FALSE)
cat("\n=== sample: sowing / first / last ===\n")
print(utils::head(keep[, c("GridID", "Country", "crop", "sowing_date", "first_date", "last_date")], 6),
      row.names = FALSE)
cat("\nWrote", outx, "\n")
