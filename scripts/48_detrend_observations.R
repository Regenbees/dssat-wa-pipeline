# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-08-14 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/48_detrend_observations.R
# =============================================================================
# De-trend the de-duplicated observed yields (Outputs/calibration/
# observations_dedup.csv, built by 40_build_validation_lookups.R from
# Obs_data/Combined_Country_harvst_spam_WA.csv), so calibration validates
# against WEATHER-DRIVEN interannual variability rather than a mix of that
# plus the long-term technology/management yield trend baked into a raw
# 1960-2023 series.
#
# Method (2026-07-31 decision, confirmed with user): LINEAR trend removal,
# fit per GridID x Crop (the most spatially specific grouping - matches how
# the calibration itself scores per grid). For each GridID x Crop series:
#   detrended_yield = yield - fitted(Year) + mean(yield)
# i.e. the fitted linear trend is subtracted out, then the series mean is
# added back so the overall YIELD LEVEL is preserved (only the systematic
# time trend is removed, not detrended into an anomaly/z-score).
#
# Minimum data requirement: a 2-point series fits a perfectly-saturated line
# (zero residual df, not a meaningful trend estimate), so a GridID x Crop
# series needs >=4 distinct years to be detrended (leaves >=2 residual df).
# Series below that are left UNTOUCHED (original yield kept as-is) - flagged
# via the `detrended` column in the output, so this is auditable, not silent.
#
#   Rscript scripts/48_detrend_observations.R [in_csv] [out_csv] [min_years]

args <- commandArgs(trailingOnly = TRUE)
this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, "..")); repo <- normalizePath(file.path(root, ".."))

IN_CSV   <- if (length(args) >= 1) args[1] else file.path(repo, "Outputs", "calibration", "observations_dedup.csv")
OUT_CSV  <- if (length(args) >= 2) args[2] else file.path(repo, "Outputs", "calibration", "observations_dedup_detrended.csv")
MIN_YEARS <- if (length(args) >= 3) as.integer(args[3]) else 4L

obs <- utils::read.csv(IN_CSV, stringsAsFactors = FALSE)
stopifnot(all(c("GridID", "Year", "Crop", "yield") %in% names(obs)))
obs <- obs[is.finite(obs$yield) & is.finite(obs$Year), ]

grp_key <- paste(obs$GridID, obs$Crop, sep = "\r")
obs$yield_detrended <- obs$yield
obs$detrended <- FALSE
obs$trend_slope <- NA_real_

n_groups <- 0L; n_fit <- 0L
for (k in split(seq_len(nrow(obs)), grp_key)) {
  n_groups <- n_groups + 1L
  yrs <- obs$Year[k]
  if (length(unique(yrs)) < MIN_YEARS) next
  fit <- stats::lm(yield ~ Year, data = obs[k, ])
  resid_yield <- obs$yield[k] - stats::fitted(fit) + mean(obs$yield[k])
  obs$yield_detrended[k] <- resid_yield
  obs$detrended[k] <- TRUE
  obs$trend_slope[k] <- unname(stats::coef(fit)["Year"])
  n_fit <- n_fit + 1L
}

# guard against a fitted trend pushing any value negative (can happen for a
# steep trend near the start/end of a short, volatile series) - crop yields
# cannot be negative, so floor at zero rather than pass an invalid value
# through to scoring.
n_floored <- sum(obs$yield_detrended < 0, na.rm = TRUE)
obs$yield_detrended[obs$yield_detrended < 0] <- 0

out <- obs
out$yield_raw <- out$yield
out$yield <- out$yield_detrended   # 'yield' becomes the detrended value - drop-in
                                     # replacement for load_obs()'s expected schema
out$yield_detrended <- NULL

dir.create(dirname(OUT_CSV), recursive = TRUE, showWarnings = FALSE)
utils::write.csv(out, OUT_CSV, row.names = FALSE)

cat(sprintf("GridID x Crop series: %d total, %d detrended (>=%d distinct years), %d left as-is (too short)\n",
            n_groups, n_fit, MIN_YEARS, n_groups - n_fit))
cat(sprintf("%d values floored at 0 after detrending (steep local trend near a series' end)\n", n_floored))
cat("\nper-crop summary:\n")
tab <- do.call(rbind, lapply(sort(unique(out$Crop)), function(cr) {
  z <- out[out$Crop == cr, ]
  data.frame(crop = cr, n_obs = nrow(z),
             pct_detrended = round(100 * mean(z$detrended), 1),
             raw_mean = round(mean(z$yield_raw), 0),
             detrended_mean = round(mean(z$yield), 0),
             stringsAsFactors = FALSE)
}))
print(tab, row.names = FALSE)
cat("\n->", OUT_CSV, "\n")
