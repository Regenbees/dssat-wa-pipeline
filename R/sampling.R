# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/sampling.R
# =============================================================================
# Generate the parameter sets to simulate.
#
# Methods:
#   grid   : full factorial over seq(min, max, step) for each parameter
#   random : uniform random draws within [min, max]
#   lhs     : Latin-hypercube draws (better coverage than random for same N)
#
# Returns a list of named numeric vectors (parameter name -> value).

generate_samples <- function(cfg) {
  params <- cfg$parameters
  names_p <- vapply(params, function(p) p$name, character(1))

  if (cfg$method == "grid") {
    grids <- lapply(params, function(p) {
      if (is.null(p$step) || is.na(p$step)) c(p$min, p$max)
      else seq(p$min, p$max, by = p$step)
    })
    names(grids) <- names_p
    combos <- expand.grid(grids, KEEP.OUT.ATTRS = FALSE)
    return(lapply(seq_len(nrow(combos)), function(i) {
      v <- as.numeric(combos[i, ]); names(v) <- names_p; v
    }))
  }

  if (cfg$method %in% c("random", "lhs")) {
    set.seed(cfg$seed)
    n <- cfg$samples
    cols <- lapply(params, function(p) {
      if (cfg$method == "lhs") {
        strat <- (sample(0:(n - 1)) + stats::runif(n)) / n   # 1 draw per stratum
        p$min + strat * (p$max - p$min)
      } else {
        stats::runif(n, p$min, p$max)
      }
    })
    names(cols) <- names_p
    return(lapply(seq_len(n), function(i) {
      v <- vapply(cols, function(col) col[i], numeric(1))
      names(v) <- names_p; v
    }))
  }

  stop(sprintf("Unknown calibration method '%s' (use grid, random or lhs)",
               cfg$method))
}
