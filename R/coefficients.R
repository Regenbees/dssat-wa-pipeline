# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/coefficients.R
# =============================================================================
# Connect the genetic-coefficient database (data/coefficients/, built by
# scripts/20_extract_coefficients.R) to the calibration engine.
#
# Two calibration stages the database enables:
#   1. Variety screening -- try each known cultivar as-is and see which fits the
#      observed yields best (cultivar_samples()).
#   2. Perturbation -- vary each coefficient within its allowable limit, in steps,
#      around a chosen variety (perturb_parameters()) or across the full range
#      (ranges_to_parameters()), then sample with grid/lhs/random.

load_cultivars <- function(path = "data/coefficients/cultivars.csv")
  utils::read.csv(path, stringsAsFactors = FALSE)

load_coef_ranges <- function(path = "data/coefficients/coefficient_ranges.csv")
  utils::read.csv(path, stringsAsFactors = FALSE)

# Unique variety names for a crop (optionally within a country).
list_cultivars <- function(cultivars, crop, country = NULL) {
  cc <- cultivars[cultivars$crop == crop, ]
  if (!is.null(country)) cc <- cc[cc$country == country, ]
  unique(cc$cultivar)
}

# A variety's coefficients as a named numeric vector (CUL param -> value).
cultivar_coeffs <- function(cultivars, crop, cultivar_name) {
  cc <- cultivars[cultivars$crop == crop & cultivars$cultivar == cultivar_name, ]
  if (nrow(cc) == 0)
    stop(sprintf("Cultivar '%s' for crop '%s' not in the database.", cultivar_name, crop))
  setNames(cc$value, cc$param)
}

# One parameter-set per known variety, for screening. Returns a named list:
# element name = "<country>:<cultivar>", value = named coefficient vector.
cultivar_samples <- function(cultivars, crop, country = NULL) {
  cc <- cultivars[cultivars$crop == crop, ]
  if (!is.null(country)) cc <- cc[cc$country == country, ]
  if (nrow(cc) == 0) stop(sprintf("No cultivars for crop '%s'.", crop))
  keys <- unique(cc[, c("country", "cultivar")])
  out <- lapply(seq_len(nrow(keys)), function(i) {
    sub <- cc[cc$country == keys$country[i] & cc$cultivar == keys$cultivar[i], ]
    setNames(sub$value, sub$param)
  })
  names(out) <- paste(keys$country, keys$cultivar, sep = ":")
  out
}

# Ranges (from the database) as the sampler's `parameters` format:
# list of list(name, target, min, max, step). Optionally restrict to `params`.
ranges_to_parameters <- function(coef_ranges, crop, params = NULL) {
  rr <- coef_ranges[coef_ranges$crop == crop, ]
  if (!is.null(params)) rr <- rr[rr$param %in% params, ]
  if (nrow(rr) == 0) stop(sprintf("No coefficient ranges for crop '%s'.", crop))
  lapply(seq_len(nrow(rr)), function(i)
    list(name = rr$param[i], target = rr$target[i],
         min = rr$min[i], max = rr$max[i], step = rr$step[i]))
}

# Perturbation window centred on a variety's base values, +/- span_steps * step,
# clipped to each coefficient's allowable [min, max]. This implements the
# "P1 is 270, try +/-10,20,30 within limits" idea, per parameter.
perturb_parameters <- function(coef_ranges, crop, base, span_steps = 3, params = NULL) {
  rr <- coef_ranges[coef_ranges$crop == crop, ]
  if (!is.null(params)) rr <- rr[rr$param %in% params, ]
  out <- list()
  for (i in seq_len(nrow(rr))) {
    p <- rr$param[i]
    if (!p %in% names(base)) next            # only perturb params the variety defines
    b <- as.numeric(base[[p]]); s <- rr$step[i]
    lo <- max(rr$min[i], b - span_steps * s)
    hi <- min(rr$max[i], b + span_steps * s)
    if (lo >= hi) next
    out[[length(out) + 1L]] <- list(name = p, target = rr$target[i],
                                    min = lo, max = hi, step = s)
  }
  out
}
