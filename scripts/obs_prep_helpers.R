# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/obs_prep_helpers.R
# =============================================================================
# OBSERVATION PREPARATION SHARED BY 65 AND 67 (2026-10-06).
# Why this exists: observations_dedup_detrended.csv was detrended BEFORE zeros
# were screened. A raw yield of exactly 0 (a missing-data code in the country-level
# and MAPSPAM sources, not a crop failure) became a positive number once the
# trend was subtracted and the series mean added back, so the sentinel screen on
# the detrended column never saw it: 1.7 to 13.1 % of the records kept by that
# screen had a raw yield of zero (cassava highest). Here the order is:
#   1. drop raw sentinels (non-finite, <= 0, -99, -999)
#   2. detrend the raw yield per grid cell over the retained years (linear, series
#      mean kept, < 4 distinct years left unchanged) - the same window and rule used
#      for the climate indicators
#   3. Tukey fence (1.5 x IQR) per cell on the detrended yield, >= 8 years
#   4. detrend again on the retained records
# The caller must define sentinel_flag() and flag_outliers() first.

detr_raw <- function(df) {
  df$yield <- df$yield_raw
  for (g in split(seq_len(nrow(df)), df$GridID)) {
    if (length(unique(df$Year[g])) < 4) next
    f <- stats::lm(yield_raw ~ Year, data = df[g, ])
    df$yield[g] <- stats::resid(f) + mean(df$yield_raw[g])
  }
  df
}

# o0: records of ONE crop (GridID, Year, Source, yield_raw, ...). Returns
#   $all  every input record with flags sentinel (raw or detrended <= 0 / -99 / -999) and outlier (removed for any reason)
#   $kept the retained records with the re-detrended yield in `yield` and the raw value in `yield_raw`
prep_obs <- function(o0) {
  o0$.id <- seq_len(nrow(o0))
  raw_sen <- sentinel_flag(o0$yield_raw)
  d <- detr_raw(o0[!raw_sen, ])
  d <- flag_outliers(d, "yield")
  o0$sentinel <- raw_sen | o0$.id %in% d$.id[d$sentinel]
  o0$outlier <- raw_sen | o0$.id %in% d$.id[d$outlier]
  kept <- detr_raw(d[!d$outlier, setdiff(names(d), c("outlier", "sentinel"))])
  list(all = o0, kept = kept)
}
