# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_analysis/R1_01_climate_indicators.R
# =============================================================================
# R1_01_climate_indicators.R - growing-season climate indicators for every grid cell, crop and harvest year
# (1979-2017), used by Results 1 of Report 1. Adapted from dssat-autocal/scripts/70_extract_climate_indicators_v2.R;
# the stage windows now use the phenology of the FINAL simulation (5_w5e5_final_run).
#
# Season window: starts on the FAO nominal sowing day, fixed length (Maize/Rice/Sorghum 120 d, PearlMillet 100 d,
# Cassava 360 d); a season that runs into the next year belongs to the next (harvest) year.
# Stage windows (days after sowing), from the cell's median simulated phenology (ADAP anthesis, MDAP maturity):
#   cereals  vegetative 1..ADAP, reproductive ADAP+1..MDAP;   cassava  establishment 1..90, bulking 91..360
# Raw indicators
#   rain_total, max_dry_spell (longest run of days < 1 mm), tmean, hot_days (TMAX > 35 C), rain_first30,
#   srad_mean, co2                                          whole season
#   rain_veg, tmean_veg, rain_rep, tmean_rep, hot_rep, dry_rep   stages
# Anomaly indicators (cell level; averaged to provinces by R1_02)
#   rainfall and radiation: value minus the cell's long-term mean (all years)           suffix _a
#   temperature and CO2:    value minus the mean of the previous 10 years (>= 5 needed)  suffix _a
#   dry spells and hot days: used as actual values
#
#   Rscript R1_01_climate_indicators.R [crop1,crop2]

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else getwd() })
source(file.path(.sd, "R1_00_config.R"))
args <- commandArgs(trailingOnly = TRUE)
if (length(args)) CROPS <- intersect(CROPS, strsplit(args[1], ",")[[1]])
cdir <- file.path(OUT, "climate"); dir.create(cdir, recursive = TRUE, showWarnings = FALSE)

cal <- utils::read.csv(SOW_FILE, stringsAsFactors = FALSE)
gm  <- utils::read.csv(GRID_MAIN, stringsAsFactors = FALSE)
read_wth <- function(f) {
  d <- utils::read.table(f, skip = 4, header = FALSE, colClasses = "numeric", col.names = c("DATE", "SRAD", "TMAX", "TMIN", "RAIN", "CO2"), comment.char = "")
  yy <- d$DATE %/% 1000; d$year <- ifelse(yy >= 79, 1900 + yy, 2000 + yy); d$doy <- d$DATE %% 1000
  d$date <- as.Date(sprintf("%d-01-01", d$year)) + d$doy - 1; d
}
cs <- function(x) c(0, cumsum(x))
longest_dry <- function(dry, a, b) { if (b < a) return(NA_real_); r <- rle(dry[a:b]); if (any(r$values)) max(r$lengths[r$values]) else 0 }

phen <- list()
for (cr in CROPS) {
  f <- file.path(FINAL_SIM, cr, sprintf("%s_grid_year_sim_obs.csv", cr)); if (!file.exists(f)) { log_msg("%s: no final-run grid-year file", cr); next }
  s <- utils::read.csv(f, stringsAsFactors = FALSE); s <- s[!s$outlier, ]
  g <- split(seq_len(nrow(s)), s$GridID)
  phen[[cr]] <- data.frame(GridID = names(g), adap = vapply(g, function(i) stats::median(s$ADAP[i], na.rm = TRUE), 0),
                           mdap = vapply(g, function(i) stats::median(s$MDAP[i], na.rm = TRUE), 0), stringsAsFactors = FALSE)
}
grids <- sort(unique(unlist(lapply(phen, function(p) p$GridID))))
log_msg("%d grid cells with a simulated series; reading each weather file once", length(grids))

out <- setNames(vector("list", length(CROPS)), CROPS); t0 <- Sys.time()
for (gi in seq_along(grids)) {
  g <- grids[gi]; wid <- gm$weather_id[match(g, gm$grid_id)]; f <- file.path(WEATHER, paste0(wid, ".WTH"))
  if (is.na(wid) || !file.exists(f)) next
  d <- read_wth(f); n <- nrow(d); d1 <- d$date[1]; tm <- (d$TMAX + d$TMIN) / 2
  C <- list(rain = cs(d$RAIN), tm = cs(tm), hot = cs(d$TMAX > HOT_C), sr = cs(d$SRAD), co2 = cs(d$CO2)); dry <- d$RAIN < 1
  for (cr in CROPS) {
    ph <- phen[[cr]]; i <- match(g, ph$GridID); if (is.na(i)) next
    sow <- cal$sowing_doy[cal$GridID == g & cal$crop == cr][1]; if (is.na(sow)) next
    L <- SEASON_DAYS[[cr]]; k <- as.integer(sow + L - 1 > 365)
    if (cr == "Cassava") { vend <- 90L; mend <- L } else { vend <- as.integer(round(ph$adap[i])); mend <- as.integer(round(ph$mdap[i])) }
    if (!is.finite(vend) || !is.finite(mend) || vend < 5 || mend <= vend) next
    yrs <- Y0:Y1; ps <- as.integer(as.Date(sprintf("%d-01-01", yrs - k)) + sow - 1 - d1) + 1L; pe <- ps + L - 1L
    ok <- ps >= 1L & pe <= n; if (!any(ok)) next
    yrs <- yrs[ok]; ps <- ps[ok]; pe <- pe[ok]
    w <- function(cm, a, b) cm[b + 1L] - cm[a]
    va <- ps; vb <- ps + vend - 1L; ra <- vb + 1L; rb <- pmin(ps + mend - 1L, pe)
    rec <- data.frame(GridID = g, Year = yrs, sowing_doy = sow, season_days = L, adap_days = vend, mdap_days = mend,
      rain_total = w(C$rain, ps, pe), max_dry_spell = mapply(longest_dry, list(dry), ps, pe), tmean = w(C$tm, ps, pe) / L, hot_days = w(C$hot, ps, pe),
      rain_first30 = w(C$rain, ps, pmin(ps + 29L, pe)), srad_mean = w(C$sr, ps, pe) / L, co2 = w(C$co2, ps, pe) / L,
      rain_veg = w(C$rain, va, vb), tmean_veg = w(C$tm, va, vb) / (vb - va + 1L),
      rain_rep = w(C$rain, ra, rb), tmean_rep = w(C$tm, ra, rb) / (rb - ra + 1L), hot_rep = w(C$hot, ra, rb), dry_rep = mapply(longest_dry, list(dry), ra, rb), stringsAsFactors = FALSE)
    for (v in c("rain_total", "rain_first30", "srad_mean", "rain_veg", "rain_rep")) rec[[paste0(v, "_a")]] <- rec[[v]] - mean(rec[[v]], na.rm = TRUE)
    prev10 <- function(x, yr) vapply(seq_along(x), function(j) { m <- yr >= yr[j] - 10 & yr < yr[j]; if (sum(m) >= 5) mean(x[m]) else NA_real_ }, 0)
    for (v in c("tmean", "tmean_veg", "tmean_rep", "co2")) rec[[paste0(v, "_a")]] <- rec[[v]] - prev10(rec[[v]], rec$Year)
    out[[cr]][[length(out[[cr]]) + 1L]] <- rec
  }
  if (gi %% 250 == 0) log_msg("  ...%d/%d grids (%.1f min)", gi, length(grids), as.numeric(difftime(Sys.time(), t0, units = "mins")))
}
for (cr in CROPS) {
  if (!length(out[[cr]])) { log_msg("%s: no rows", cr); next }
  df <- do.call(rbind, out[[cr]]); df <- df[order(df$GridID, df$Year), ]
  utils::write.csv(df, file.path(cdir, sprintf("%s_climate_indicators.csv", cr)), row.names = FALSE)
  log_msg("%-12s %6d grid-years, %4d grids | median stage split %d / %d d | rain %.0f mm, tmean %.1f C, co2 %.0f ppm", cr, nrow(df), length(unique(df$GridID)),
          as.integer(stats::median(df$adap_days)), as.integer(stats::median(df$mdap_days)), stats::median(df$rain_total), stats::median(df$tmean), stats::median(df$co2))
}
log_msg("done")
