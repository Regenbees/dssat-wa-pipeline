# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-04 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/60_extract_climate_indicators.R
# =============================================================================
# CLIMATE INDICATORS FOR THE YIELD-vs-CLIMATE CHECK (2026-10-04). For every
# observed (grid, year) of each crop, computes growing-season climate
# indicators from that grid's own W5E5 daily weather file. 61_climate_yield_
# regression.R then regresses observed yield on them - an INDEPENDENT test of
# the observations: rainfed, near-zero-fertiliser systems should show real
# interannual yield variability tied to rainfall/temperature, so where
# observed yield is unrelated to climate the observation itself (not just the
# DSSAT calibration) is the suspect.
#
# Independent of the calibration on purpose: the growing season comes from
# the FAO sowing calendar (inputs/sowing/sowing_window_fao_2026.csv, nominal
# sowing_doy per grid+crop) plus a FIXED per-crop season length - NOT from
# any simulated run - so a calibration problem cannot leak into this check.
#
# Season window for an observed (harvest) year Y: starts at the grid's
# sowing_doy; ends season_days later. If that window runs past 31 Dec (always
# the case for Cassava's ~12-month cycle) the crop was sown in the PREVIOUS
# calendar year and Y is its harvest year - the same convention
# hpc_common.R's collect_rows() uses (HYEAR).
#
# Indicators (all over the season window):
#   rain_total      mm
#   rain_days       days with >= 1 mm
#   max_dry_spell   longest run of consecutive days < 1 mm
#   rain_first30    mm in the first 30 days after sowing (establishment)
#   tmean, tmax_mean  deg C
#   hot_days        days with TMAX > 35 C
#   gdd             growing degree days above the crop's base temperature
#   srad_mean       MJ m-2 d-1
#   et0_total       Hargreaves-Samani reference ET, mm (needs only TMAX/TMIN
#                   + latitude - FAO-56 extraterrestrial radiation)
#   water_balance   rain_total - et0_total, mm
#
#   Rscript scripts/60_extract_climate_indicators.R [PKG_ROOT] [crops]
#           [--out=<dir>] [--obs-file=observations_dedup_detrended.csv]
#           [--sowing-file=sowing_window_fao_2026.csv]
#           [--season-days=Maize:120,Cassava:360,...]
#
#   PKG_ROOT  package root holding inputs/ (default: hpc_pik/ beside the repo)
#   --out     output folder (default <PKG_ROOT>/climate)
# Output: <out>/<Crop>_climate_indicators.csv

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
PKG_ROOT <- if (length(pos) >= 1) normalizePath(pos[1]) else normalizePath(file.path(this_dir, "..", "..", "hpc_pik"))
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
OUT_DIR  <- getarg("out", file.path(PKG_ROOT, "climate"))
OBS_FILE <- getarg("obs-file", "observations_dedup_detrended.csv")
SOW_FILE <- getarg("sowing-file", "sowing_window_fao_2026.csv")

Y0 <- 1979L; Y1 <- 2017L   # same observation window hpc_common.R scores against
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)
OBS_CROP <- c(Maize = "Maize", Rice = "Rice", Cassava = "Cassava", PearlMillet = "Millet", Sorghum = "Sorghum")

# sowing -> end of season, days. Generic West-African rainfed cycle lengths
# (cereals ~100-120 d, cassava harvested at ~12 months); not calibrated to
# anything, override with --season-days= to test sensitivity.
SEASON_DAYS <- c(Maize = 120, Rice = 120, Sorghum = 120, PearlMillet = 100, Cassava = 360)
sd_arg <- getarg("season-days", "")
if (nzchar(sd_arg)) for (kv in strsplit(sd_arg, ",")[[1]]) { p <- strsplit(kv, ":")[[1]]; SEASON_DAYS[[p[1]]] <- as.numeric(p[2]) }
# base temperatures for growing degree days (generic literature values)
TBASE <- c(Maize = 8, Rice = 10, Sorghum = 8, PearlMillet = 8, Cassava = 12)
HOT_TMAX <- 35

obs <- utils::read.csv(file.path(PKG_ROOT, "inputs", "obs", OBS_FILE), stringsAsFactors = FALSE)
obs <- obs[obs$Year >= Y0 & obs$Year <= Y1 & is.finite(obs$yield), c("GridID", "Year", "Crop")]
cal <- utils::read.csv(file.path(PKG_ROOT, "inputs", "sowing", SOW_FILE), stringsAsFactors = FALSE)
gm  <- utils::read.csv(file.path(PKG_ROOT, "inputs", "project", "Maize", "grid_main.csv"), stringsAsFactors = FALSE)
wdir <- file.path(PKG_ROOT, "inputs", "weather", "W5E5")
dir.create(OUT_DIR, recursive = TRUE, showWarnings = FALSE)

# which (grid, crop, year) rows we need, keyed by grid so each weather file
# is read exactly once
need <- do.call(rbind, lapply(CROPS, function(cr) {
  z <- unique(obs[obs$Crop == OBS_CROP[[cr]], c("GridID", "Year")]); if (!nrow(z)) return(NULL)
  z$crop <- cr; z
}))
if (is.null(need) || !nrow(need)) stop("no observations found for crops: ", paste(CROPS, collapse = ", "))
grids <- sort(unique(need$GridID))
message(sprintf("%d grid(s) across %d crop(s); reading each weather file once", length(grids), length(CROPS)))

# FAO-56 extraterrestrial radiation, mm/day-equivalent
ra_mm <- function(lat, doy) {
  phi <- lat * pi / 180
  dr <- 1 + 0.033 * cos(2 * pi * doy / 365)
  dl <- 0.409 * sin(2 * pi * doy / 365 - 1.39)
  ws <- acos(pmin(1, pmax(-1, -tan(phi) * tan(dl))))
  0.408 * (24 * 60 / pi) * 0.0820 * dr * (ws * sin(phi) * sin(dl) + cos(phi) * cos(dl) * sin(ws))
}
read_wth <- function(f) {
  hdr <- readLines(f, n = 3, warn = FALSE)
  lat <- as.numeric(strsplit(trimws(hdr[3]), "\\s+")[[1]][2])
  d <- utils::read.table(f, skip = 4, header = FALSE, colClasses = "numeric",
                         col.names = c("DATE", "SRAD", "TMAX", "TMIN", "RAIN", "CO2"), comment.char = "")
  yy <- d$DATE %/% 1000; doy <- d$DATE %% 1000
  d$year <- ifelse(yy >= 79, 1900 + yy, 2000 + yy)
  d$doy <- doy
  d$date <- as.Date(sprintf("%d-01-01", d$year)) + doy - 1
  list(lat = lat, d = d)
}
cs <- function(x) c(0, cumsum(x))   # prefix sums: window sum = cs[end+1] - cs[start]

out <- setNames(vector("list", length(CROPS)), CROPS)
t0 <- Sys.time()
for (gi in seq_along(grids)) {
  g <- grids[gi]
  wid <- gm$weather_id[match(g, gm$grid_id)]
  f <- file.path(wdir, paste0(wid, ".WTH"))
  if (is.na(wid) || !file.exists(f)) next
  w <- read_wth(f); d <- w$d; n <- nrow(d); d1 <- d$date[1]
  tmean <- (d$TMAX + d$TMIN) / 2
  et0 <- pmax(0, 0.0023 * (tmean + 17.8) * sqrt(pmax(d$TMAX - d$TMIN, 0)) * ra_mm(w$lat, d$doy))
  C <- list(rain = cs(d$RAIN), rd = cs(d$RAIN >= 1), tmean = cs(tmean), tmax = cs(d$TMAX),
            hot = cs(d$TMAX > HOT_TMAX), srad = cs(d$SRAD), et0 = cs(et0))
  dry <- d$RAIN < 1
  for (cr in CROPS) {
    yrs <- need$Year[need$GridID == g & need$crop == cr]; if (!length(yrs)) next
    sow <- cal$sowing_doy[cal$GridID == g & cal$crop == cr][1]; if (is.na(sow)) next
    L <- SEASON_DAYS[[cr]]; k <- as.integer(sow + L - 1 > 365)
    st <- as.Date(sprintf("%d-01-01", yrs - k)) + sow - 1
    ps <- as.integer(st - d1) + 1L; pe <- ps + L - 1L
    ok <- ps >= 1L & pe <= n; if (!any(ok)) next
    yrs <- yrs[ok]; ps <- ps[ok]; pe <- pe[ok]
    win <- function(cm) cm[pe + 1L] - cm[ps]
    gdd_cs <- cs(pmax(tmean - TBASE[[cr]], 0))
    dry_spell <- vapply(seq_along(ps), function(i) { r <- rle(dry[ps[i]:pe[i]]); if (any(r$values)) max(r$lengths[r$values]) else 0L }, 0L)
    r30 <- vapply(seq_along(ps), function(i) sum(d$RAIN[ps[i]:min(ps[i] + 29L, pe[i])]), 0)
    rain_total <- win(C$rain); et0_total <- win(C$et0)
    out[[cr]][[length(out[[cr]]) + 1L]] <- data.frame(
      GridID = g, Year = yrs, sowing_doy = sow, season_days = L,
      rain_total = rain_total, rain_days = win(C$rd), max_dry_spell = dry_spell, rain_first30 = r30,
      tmean = win(C$tmean) / L, tmax_mean = win(C$tmax) / L, hot_days = win(C$hot),
      gdd = win(gdd_cs), srad_mean = win(C$srad) / L,
      et0_total = et0_total, water_balance = rain_total - et0_total, stringsAsFactors = FALSE)
  }
  if (gi %% 200 == 0) message(sprintf("  ...%d/%d grids (%.1f min)", gi, length(grids), as.numeric(difftime(Sys.time(), t0, units = "mins"))))
}

for (cr in CROPS) {
  if (!length(out[[cr]])) { message(sprintf("%-12s no indicator rows produced", cr)); next }
  df <- do.call(rbind, out[[cr]]); df <- df[order(df$GridID, df$Year), ]
  f <- file.path(OUT_DIR, sprintf("%s_climate_indicators.csv", cr))
  utils::write.csv(df, f, row.names = FALSE)
  cat(sprintf("%-12s %6d grid-years, %4d grids | season %g d from FAO sowing_doy | rain %.0f mm (median) | -> %s\n",
              cr, nrow(df), length(unique(df$GridID)), SEASON_DAYS[[cr]], stats::median(df$rain_total), f))
}
