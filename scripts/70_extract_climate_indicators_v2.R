# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/70_extract_climate_indicators_v2.R
# =============================================================================
# CLIMATE INDICATORS v2 (2026-10-06): season totals, CROP-STAGE windows, CO2 and the
# anomaly definitions requested for the observed-vs-simulated comparison.
# Computed for EVERY year 1979-2017 (harvest year) of every grid cell that has a
# simulated series, so long-term and previous-decade references use the full record.
#
# Season window (as in 60): starts on the FAO nominal sowing day, fixed length
# (Maize/Rice/Sorghum 120 d, PearlMillet 100, Cassava 360); harvest-year convention.
# Stage windows (days after sowing), from the simulation's per-cell median phenology
# (ADAP = anthesis, MDAP = maturity, hpc_rasterize_best.R grid_year table):
#   cereals  vegetative  1 .. ADAP          reproductive (flowering to grain filling)  ADAP+1 .. MDAP
#   cassava  establishment 1 .. 90          bulking                                     91 .. 360  (no anthesis in the model)
# Raw indicators
#   rain_total, max_dry_spell, tmean, hot_days (TMAX > 35 C), rain_first30, srad_mean, co2   whole season
#   rain_veg, tmean_veg, rain_rep, tmean_rep, hot_rep, dry_rep (longest dry spell)            stages
# Anomaly indicators (grid level, then averaged to provinces by the model script)
#   rainfall and radiation:  value minus the cell's LONG-TERM mean (all years)      *_a
#   temperature and CO2:     value minus the mean of the PREVIOUS 10 years          *_a  (needs >= 5 of them)
#   dry spells and hot days: used as actual values (no anomaly)
#
#   Rscript scripts/70_extract_climate_indicators_v2.R [PKG_ROOT] [crops] [--sim-dir=<PKG_ROOT>/results/rasters_region]
#       [--out=<PKG_ROOT>/climate_v2] [--sowing-file=sowing_window_fao_2026.csv]

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
PKG_ROOT <- if (length(pos) >= 1) normalizePath(pos[1]) else normalizePath(file.path(this_dir, "..", "..", "hpc_pik"))
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
SIM_DIR <- getarg("sim-dir", file.path(PKG_ROOT, "results", "rasters_region"))
OUT_DIR <- getarg("out", file.path(PKG_ROOT, "climate_v2"))
SOW_FILE <- getarg("sowing-file", "sowing_window_fao_2026.csv")
dir.create(OUT_DIR, recursive = TRUE, showWarnings = FALSE)
Y0 <- 1979L; Y1 <- 2017L
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum"); if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)
SEASON_DAYS <- c(Maize = 120, Rice = 120, Sorghum = 120, PearlMillet = 100, Cassava = 360)
HOT <- 35

cal <- utils::read.csv(file.path(PKG_ROOT, "inputs", "sowing", SOW_FILE), stringsAsFactors = FALSE)
gm <- utils::read.csv(file.path(PKG_ROOT, "inputs", "project", "Maize", "grid_main.csv"), stringsAsFactors = FALSE)
wdir <- file.path(PKG_ROOT, "inputs", "weather", "W5E5")
read_wth <- function(f) {
  d <- utils::read.table(f, skip = 4, header = FALSE, colClasses = "numeric", col.names = c("DATE", "SRAD", "TMAX", "TMIN", "RAIN", "CO2"), comment.char = "")
  yy <- d$DATE %/% 1000; d$year <- ifelse(yy >= 79, 1900 + yy, 2000 + yy); d$doy <- d$DATE %% 1000
  d$date <- as.Date(sprintf("%d-01-01", d$year)) + d$doy - 1; d
}
cs <- function(x) c(0, cumsum(x))
longest_dry <- function(dry, a, b) { if (b < a) return(NA_real_); r <- rle(dry[a:b]); if (any(r$values)) max(r$lengths[r$values]) else 0 }

# per-grid simulated phenology
phen <- list()
for (cr in CROPS) {
  f <- file.path(SIM_DIR, cr, sprintf("%s_grid_year.csv", cr)); if (!file.exists(f)) { message(cr, ": no simulated grid-year file"); next }
  s <- utils::read.csv(f, stringsAsFactors = FALSE); s <- s[!s$outlier, ]
  g <- split(seq_len(nrow(s)), s$GridID)
  phen[[cr]] <- data.frame(GridID = names(g), adap = vapply(g, function(i) stats::median(s$ADAP[i], na.rm = TRUE), 0), mdap = vapply(g, function(i) stats::median(s$MDAP[i], na.rm = TRUE), 0), stringsAsFactors = FALSE)
}
grids <- sort(unique(unlist(lapply(phen, function(p) p$GridID))))
message(sprintf("%d grid(s) with a simulated series; reading each weather file once", length(grids)))

out <- setNames(vector("list", length(CROPS)), CROPS); t0 <- Sys.time()
for (gi in seq_along(grids)) {
  g <- grids[gi]; wid <- gm$weather_id[match(g, gm$grid_id)]; f <- file.path(wdir, paste0(wid, ".WTH"))
  if (is.na(wid) || !file.exists(f)) next
  d <- read_wth(f); n <- nrow(d); d1 <- d$date[1]; tm <- (d$TMAX + d$TMIN) / 2
  C <- list(rain = cs(d$RAIN), tm = cs(tm), hot = cs(d$TMAX > HOT), sr = cs(d$SRAD), co2 = cs(d$CO2)); dry <- d$RAIN < 1
  for (cr in CROPS) {
    ph <- phen[[cr]]; i <- match(g, ph$GridID); if (is.na(i)) next
    sow <- cal$sowing_doy[cal$GridID == g & cal$crop == cr][1]; if (is.na(sow)) next
    L <- SEASON_DAYS[[cr]]; k <- as.integer(sow + L - 1 > 365)
    if (cr == "Cassava") { vend <- 90L; mend <- L } else { vend <- as.integer(round(ph$adap[i])); mend <- as.integer(round(ph$mdap[i])) }
    if (!is.finite(vend) || !is.finite(mend) || vend < 5 || mend <= vend) next
    yrs <- Y0:Y1; ps <- as.integer(as.Date(sprintf("%d-01-01", yrs - k)) + sow - 1 - d1) + 1L; pe <- ps + L - 1L
    ok <- ps >= 1L & pe <= n; if (!any(ok)) next
    yrs <- yrs[ok]; ps <- ps[ok]; pe <- pe[ok]
    w <- function(cm, a, b) cm[b + 1L] - cm[a]                      # sum over days a..b (absolute indices)
    va <- ps; vb <- ps + vend - 1L; ra <- vb + 1L; rb <- pmin(ps + mend - 1L, pe)
    rec <- data.frame(GridID = g, Year = yrs, sowing_doy = sow, season_days = L, adap_days = vend, mdap_days = mend,
      rain_total = w(C$rain, ps, pe), max_dry_spell = mapply(longest_dry, list(dry), ps, pe), tmean = w(C$tm, ps, pe) / L, hot_days = w(C$hot, ps, pe),
      rain_first30 = w(C$rain, ps, pmin(ps + 29L, pe)), srad_mean = w(C$sr, ps, pe) / L, co2 = w(C$co2, ps, pe) / L,
      rain_veg = w(C$rain, va, vb), tmean_veg = w(C$tm, va, vb) / (vb - va + 1L),
      rain_rep = w(C$rain, ra, rb), tmean_rep = w(C$tm, ra, rb) / (rb - ra + 1L), hot_rep = w(C$hot, ra, rb), dry_rep = mapply(longest_dry, list(dry), ra, rb), stringsAsFactors = FALSE)
    # anomalies at grid level
    lt <- c("rain_total", "rain_first30", "srad_mean", "rain_veg", "rain_rep")
    for (v in lt) rec[[paste0(v, "_a")]] <- rec[[v]] - mean(rec[[v]], na.rm = TRUE)
    prev10 <- function(x, yr) vapply(seq_along(x), function(j) { m <- yr >= yr[j] - 10 & yr < yr[j]; if (sum(m) >= 5) mean(x[m]) else NA_real_ }, 0)
    for (v in c("tmean", "tmean_veg", "tmean_rep", "co2")) rec[[paste0(v, "_a")]] <- rec[[v]] - prev10(rec[[v]], rec$Year)
    out[[cr]][[length(out[[cr]]) + 1L]] <- rec
  }
  if (gi %% 250 == 0) message(sprintf("  ...%d/%d grids (%.1f min)", gi, length(grids), as.numeric(difftime(Sys.time(), t0, units = "mins"))))
}
for (cr in CROPS) {
  if (!length(out[[cr]])) { message(cr, ": no rows"); next }
  df <- do.call(rbind, out[[cr]]); df <- df[order(df$GridID, df$Year), ]
  utils::write.csv(df, file.path(OUT_DIR, sprintf("%s_climate_v2.csv", cr)), row.names = FALSE)
  cat(sprintf("%-12s %6d grid-years, %4d grids | median stage split %d / %d d | rain %.0f mm, tmean %.1f C, co2 %.0f ppm\n", cr, nrow(df), length(unique(df$GridID)),
              as.integer(stats::median(df$adap_days)), as.integer(stats::median(df$mdap_days)), stats::median(df$rain_total), stats::median(df$tmean), stats::median(df$co2)))
}
