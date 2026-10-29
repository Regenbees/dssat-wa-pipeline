# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-17 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/31_combine_sowing_sources.R
# =============================================================================
# Combine the TWO independent sowing sources into one optimal set of sowing
# dates + windows.
#
#   A. ISIMIP3b / GGCMI 2015soc crop calendars  -> per-GRID sowing date (0.5 deg,
#      spatially detailed, but filled globally so it also covers desert cells).
#   B. World Bank / JRC "Crop Calendar for Africa" (Dimou 2018; Gascoigne et al.
#      2024; CC-BY 4.0) -> per-COUNTRY x CROP OBSERVED sowing window (sos_s..sos_e
#      in dekads). Agronomically observed, but only country resolution.
#
# Synthesis: B gives the WINDOW (observed first/last sowing date), A gives the
# per-grid DATE within it. The ISIMIP date is CLAMPED into the observed window.
# Where B has no entry for a country x crop, fall back to a latitude rule with a
# +/-HW window.
#
# This replaces the assumed +/-20 d window with the OBSERVED window width, and
# supersedes the flat/latitude DOY floor: the WB calendar shows the southern
# bimodal first season legitimately sows from 01-Feb (Ghana cassava) / 21-Feb
# (Cote d'Ivoire maize), i.e. far earlier than a DOY-80 floor allows.
#
#   Rscript scripts/31_combine_sowing_sources.R [half_window_fallback]

args <- commandArgs(trailingOnly = TRUE)
HW  <- if (length(args) >= 1) as.integer(args[1]) else 20L
KNN <- 5L

this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, "..")); repo <- normalizePath(file.path(root, ".."))
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")

# ---- dekad (1-36) -> day of year -------------------------------------------
MDAYS <- c(31,28,31,30,31,30,31,31,30,31,30,31); CUM <- c(0, cumsum(MDAYS))
dek_start <- function(d) { m <- ceiling(d/3); p <- ((d-1) %% 3)+1; CUM[m] + (p-1)*10 + 1 }
dek_end   <- function(d) { m <- ceiling(d/3); p <- ((d-1) %% 3)+1; ifelse(p < 3, CUM[m] + p*10, CUM[m+1]) }
lab <- function(d) ifelse(is.na(d), NA_character_,
  format(as.Date(d - 1, origin = "2001-01-01"), "%d-%b"))

# our crop -> World Bank crop_name, in priority order (RAINFED, MAIN season)
WB_CROP <- list(
  Maize       = c("Maize (Main)", "Maize (South/Main)", "Maize"),
  Rice        = c("Rice (Rainfed)", "Rice (Main)", "Rice"),          # never Irrigated
  Cassava     = c("Cassava", "Cassava (Year1, year2)"),
  PearlMillet = c("Millet", "Millet (South/Main)"),
  Sorghum     = c("Sorghum (Main)", "Sorghum"))

# fallback only: latitude rule (used where the WB has no country x crop entry)
LAT_BREAKS <- c(-Inf, 8, 12, 16, Inf)
LAT_MIN_DOY <- c(80, 120, 150, 170); LAT_MAX_DOY <- c(300, 260, 230, 210)
band_i <- function(lat) as.integer(cut(lat, LAT_BREAKS))

g0 <- utils::read.csv(file.path(repo, "WorldBank_CropCalendar", "crop_calendar_gaul0.csv"),
                      sep = ";", stringsAsFactors = FALSE)
iso <- utils::read.csv(file.path(repo, "ISIMIP_CropCalendar", "sowing_dates_2015soc.csv"),
                       stringsAsFactors = FALSE)
iso <- iso[iso$irrigation == "rainfed", ]

# ---- WB observed window per (country string x crop), averaged over the
#      constituent countries of a border grid ---------------------------------
wb_lookup <- function(country_str, crop) {
  cs <- trimws(strsplit(country_str, ",")[[1]])
  prio <- WB_CROP[[crop]]; f <- numeric(0); l <- numeric(0); used <- character(0)
  for (cn in cs) {
    sub <- g0[g0$name0_shr == cn & g0$crop_name %in% prio, ]
    if (!nrow(sub)) next
    sub <- sub[order(match(sub$crop_name, prio)), ][1, ]      # best-priority entry
    f <- c(f, dek_start(sub$sos_s)); l <- c(l, dek_end(sub$sos_e))
    used <- c(used, sprintf("%s:%s", cn, sub$crop_name))
  }
  if (!length(f)) return(list(first = NA, last = NA, used = NA_character_))
  list(first = round(mean(f)), last = round(mean(l)), used = paste(used, collapse = "; "))
}

rows <- list()
for (cr in CROPS) {
  cc <- iso[iso$crop == cr, ]
  key <- unique(cc$Country)
  tab <- do.call(rbind, lapply(key, function(k) {
    w <- wb_lookup(k, cr)
    data.frame(Country = k, wb_first = w$first, wb_last = w$last, wb_used = w$used,
               stringsAsFactors = FALSE) }))
  m <- merge(cc, tab, by = "Country", all.x = TRUE)
  bi <- band_i(m$Lat)
  # window: WB observed where available, else latitude-clamped ISIMIP +/- HW.
  # Clamp the DATE into the latitude range FIRST, then build +/-HW around it --
  # otherwise a date outside the range inverts the window (first > last).
  s_iso <- m$planting_day
  s_lat <- pmin(pmax(s_iso, LAT_MIN_DOY[bi]), LAT_MAX_DOY[bi])
  fb_first <- s_lat - HW; fb_last <- s_lat + HW
  # SLIDE the window into the latitude range (keeps the full 2*HW width) rather
  # than truncating it against the boundary
  sh <- pmax(0, LAT_MIN_DOY[bi] - fb_first); fb_first <- fb_first + sh; fb_last <- fb_last + sh
  sh <- pmax(0, fb_last - LAT_MAX_DOY[bi]);  fb_first <- fb_first - sh; fb_last <- fb_last - sh
  fb_first <- pmax(fb_first, LAT_MIN_DOY[bi]); fb_last <- pmin(fb_last, LAT_MAX_DOY[bi])
  has_wb <- is.finite(m$wb_first) & is.finite(m$wb_last)
  first <- ifelse(has_wb, m$wb_first, fb_first)
  last  <- ifelse(has_wb, m$wb_last,  fb_last)
  # sowing date: the ISIMIP grid date CLAMPED into the window
  inside <- is.finite(s_iso) & is.finite(first) & s_iso >= first & s_iso <= last
  s_fin <- pmin(pmax(s_iso, first), last)
  src <- ifelse(!is.finite(s_iso), "no ISIMIP date",
          ifelse(!has_wb, "ISIMIP + latitude fallback window",
           ifelse(inside, "ISIMIP (inside WB window)", "ISIMIP clamped into WB window")))
  # grids with no ISIMIP date: interpolate from the K nearest that have one
  gap <- !is.finite(s_fin); hv <- which(!gap)
  if (any(gap) && length(hv)) for (i in which(gap)) {
    dd <- (m$Lon[hv] - m$Lon[i])^2 + (m$Lat[hv] - m$Lat[i])^2
    nn <- hv[order(dd)][seq_len(min(KNN, length(hv)))]
    s_fin[i] <- round(stats::median(s_fin[nn]))
    if (!is.finite(first[i])) { first[i] <- s_fin[i] - HW; last[i] <- s_fin[i] + HW }
    s_fin[i] <- min(max(s_fin[i], first[i]), last[i])
    src[i] <- sprintf("interpolated: median of %d nearest grids", length(nn))
  }
  width <- ifelse(last >= first, last - first, 365 - first + last)
  rows[[cr]] <- data.frame(GridID = m$GridID, Country = m$Country, Lon = m$Lon, Lat = m$Lat,
    crop = cr, sowing_doy = s_fin, first_doy = first, last_doy = last, window_days = width,
    sowing_date = lab(s_fin), first_date = lab(first), last_date = lab(last),
    isimip_doy = s_iso, isimip_date = lab(s_iso),
    wb_first_doy = m$wb_first, wb_last_doy = m$wb_last,
    wb_first_date = lab(m$wb_first), wb_last_date = lab(m$wb_last), wb_entry = m$wb_used,
    isimip_inside_wb = ifelse(has_wb & is.finite(s_iso), inside, NA),
    source = src, stringsAsFactors = FALSE)
}
comb <- do.call(rbind, rows); rownames(comb) <- NULL

# ---- agreement between the two sources -------------------------------------
agree <- do.call(rbind, lapply(CROPS, function(cr) {
  d <- comb[comb$crop == cr & !is.na(comb$isimip_inside_wb), ]
  a <- comb[comb$crop == cr, ]
  data.frame(crop = cr, grids = nrow(a),
    with_WB_window = sum(is.finite(a$wb_first_doy)),
    ISIMIP_inside_WB = sum(d$isimip_inside_wb), pct_inside = round(100*mean(d$isimip_inside_wb), 1),
    clamped = sum(a$source == "ISIMIP clamped into WB window"),
    median_window_days = stats::median(a$window_days, na.rm = TRUE),
    sow_median_date = lab(stats::median(a$sowing_doy, na.rm = TRUE)), stringsAsFactors = FALSE) }))

base <- unique(iso[, c("GridID", "Country", "Lon", "Lat")]); base <- base[order(base$GridID), ]
wide <- base
for (cr in CROPS) { d <- comb[comb$crop == cr, ]; i <- match(wide$GridID, d$GridID)
  wide[[paste0(cr, "_sowing")]] <- d$sowing_date[i]
  wide[[paste0(cr, "_first")]]  <- d$first_date[i]
  wide[[paste0(cr, "_last")]]   <- d$last_date[i] }

srcs <- data.frame(item = c("source A", "source B", "synthesis", "window", "date",
                            "fallback", "irrigation", "licence"),
  value = c("ISIMIP3b/GGCMI 2015soc crop calendars (0.5 deg, per grid, rainfed noirr)",
    "World Bank / JRC Crop Calendar for Africa, dataset 0066842 (Dimou 2018; Gascoigne et al. 2024)",
    "WB gives the observed sowing WINDOW per country x crop; ISIMIP gives the per-grid DATE, clamped into it",
    "first/last = WB sos_s..sos_e converted from dekads to day-of-year",
    "sowing = ISIMIP grid date clamped into the WB window",
    sprintf("no WB entry -> ISIMIP +/- %d d clamped to a latitude rule", HW),
    "rainfed only (WB: Rice (Rainfed)/main season, never Irrigated)",
    "WB data CC-BY 4.0"), stringsAsFactors = FALSE)

outx <- file.path(repo, "sowing_window_combined.xlsx")
if (requireNamespace("writexl", quietly = TRUE))
  writexl::write_xlsx(list(combined = comb, by_crop_wide = wide, agreement = agree,
                           sources = srcs), outx)
utils::write.csv(comb, file.path(repo, "sowing_window_combined.csv"), row.names = FALSE)

cat("=== agreement: does the ISIMIP grid date fall inside the WB observed window? ===\n")
print(agree, row.names = FALSE)
cat("\n=== sample (combined) ===\n")
print(utils::head(comb[, c("GridID","Country","crop","isimip_date","wb_first_date","wb_last_date",
                           "sowing_date","first_date","last_date","source")], 6), row.names = FALSE)
cat("\nWrote", outx, "\n")
