# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-19 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/phenology.R
# =============================================================================
# Phenology from Summary.OUT: emergence, anthesis, maturity and the durations
# between them.
#
# DSSAT reports these as YrDoy (YYYYDDD) DATES. A raw YYYYDDD must never be
# averaged -- 1979121 and 1980005 average to a number that is not a date, and it
# also breaks across the year boundary. Everything is therefore converted to
# DAYS AFTER PLANTING (and true calendar dates) before any aggregation:
#
#   EDAP = emergence - planting        (d)
#   ADAP = anthesis  - planting        (d)   [not for cassava: no anthesis stage]
#   MDAP = maturity  - planting        (d)
#   EM2MAT = maturity - emergence      (d)   <- emergence-to-maturity duration
#   NDCH = planting  - harvest         (d)   (DSSAT's own, kept as reported)
#
# Day-of-year is also kept (EDOY/ADOY/MDOY) for reporting when the calendar
# timing matters rather than the duration.

# YrDoy (YYYYDDD, or the 5-digit YYDDD form) -> Date
yrdoy_to_date <- function(x) {
  v <- suppressWarnings(as.numeric(x))
  v[!is.finite(v) | v <= 0] <- NA
  s <- sprintf("%07d", as.integer(v))
  y <- as.integer(substr(s, 1, 4)); d <- as.integer(substr(s, 5, 7))
  ok <- !is.na(v) & d >= 1 & d <= 366
  out <- rep(as.Date(NA), length(v))
  # guard the all-missing case: a stage a crop never reaches is -99 for every
  # row (cassava has no anthesis), which would leave an empty origin vector
  if (any(ok)) out[ok] <- as.Date(d[ok] - 1, origin = paste0(y[ok], "-01-01"))
  out
}

# Add EDAP/ADAP/MDAP, EM2MAT and the DOYs to a Summary.OUT data.frame.
add_phenology <- function(s) {
  g <- function(k) if (k %in% names(s)) s[[k]] else rep(NA, nrow(s))
  pd <- yrdoy_to_date(g("PDAT")); ed <- yrdoy_to_date(g("EDAT"))
  ad <- yrdoy_to_date(g("ADAT")); md <- yrdoy_to_date(g("MDAT"))
  hd <- yrdoy_to_date(g("HDAT"))
  dif <- function(a, b) as.numeric(difftime(a, b, units = "days"))
  s$EDAP   <- dif(ed, pd)          # planting -> emergence
  s$ADAP   <- dif(ad, pd)          # planting -> anthesis
  s$MDAP   <- dif(md, pd)          # planting -> maturity
  s$EM2MAT <- dif(md, ed)          # EMERGENCE -> MATURITY
  s$PDOY <- as.integer(format(pd, "%j")); s$EDOY <- as.integer(format(ed, "%j"))
  s$ADOY <- as.integer(format(ad, "%j")); s$MDOY <- as.integer(format(md, "%j"))
  s$HDAP <- dif(hd, pd)
  # A negative or absurd duration means a stage never occurred (DSSAT writes -99)
  for (k in c("EDAP", "ADAP", "MDAP", "EM2MAT", "HDAP"))
    s[[k]][is.finite(s[[k]]) & (s[[k]] < 0 | s[[k]] > 400)] <- NA
  s
}

PHENO_COLS <- c("EDAP", "ADAP", "MDAP", "EM2MAT", "EDOY", "ADOY", "MDOY", "NDCH")

# Mean phenology over whatever grouping is passed (grid / country / region).
# Returns one row per group with mean + n for each phenology variable.
summarise_phenology <- function(s, by) {
  s <- add_phenology(s)
  keys <- s[, by, drop = FALSE]
  out <- unique(keys); rownames(out) <- NULL
  key_of <- function(d) do.call(paste, c(d[, by, drop = FALSE], sep = "\r"))
  k_all <- key_of(s); k_out <- key_of(out)
  for (p in intersect(PHENO_COLS, names(s))) {
    v <- suppressWarnings(as.numeric(s[[p]]))
    m <- tapply(v, k_all, function(z) mean(z[is.finite(z)]))
    n <- tapply(v, k_all, function(z) sum(is.finite(z)))
    out[[paste0(p, "_mean")]] <- round(as.numeric(m[k_out]), 1)
    out[[paste0(p, "_n")]] <- as.integer(n[k_out])
  }
  out
}
