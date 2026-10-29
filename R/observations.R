# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-07 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/observations.R
# =============================================================================
# Load gridwise / trial observations.
#
# Expected: a CSV with one row per treatment (grid cell) containing a join key
# that matches the treatment number (TRNO) in Summary.OUT, plus one column per
# observed variable referenced by `targets` in the config.

load_observations <- function(path) {
  obs <- utils::read.csv(path, stringsAsFactors = FALSE, check.names = FALSE)
  if (nrow(obs) == 0L)
    stop(sprintf("Observations file %s is empty.", path))
  obs
}

# Join simulated Summary.OUT rows to observations and return aligned vectors
# for one target (simulated variable vs observed column), keyed by treatment.
# Resolve a column name in a data.frame: exact match, else the first column that
# starts with the key (Summary.OUT writes dotted headers like "TNAM.....").
.resolve_df_col <- function(df, key) {
  if (key %in% names(df)) return(key)
  hit <- names(df)[startsWith(names(df), key)]
  if (length(hit)) return(hit[1])
  stop(sprintf("Column '%s' not found. Available: %s",
               key, paste(names(df), collapse = ", ")))
}

align_target <- function(sim, obs, sim_key, obs_key, sim_var, obs_var) {
  sim_key <- .resolve_df_col(sim, sim_key)
  sim_var <- .resolve_df_col(sim, sim_var)
  if (!obs_var %in% names(obs))
    stop(sprintf("Observed column '%s' not in observations: %s",
                 obs_var, paste(names(obs), collapse = ", ")))

  s <- data.frame(.k = trimws(as.character(sim[[sim_key]])),
                  .sim = to_numeric(sim[[sim_var]]), stringsAsFactors = FALSE)
  o <- data.frame(.k = as.character(obs[[obs_key]]),
                  .obs = suppressWarnings(as.numeric(obs[[obs_var]])),
                  stringsAsFactors = FALSE)
  m <- merge(s, o, by = ".k")
  list(sim = m$.sim, obs = m$.obs, n = nrow(m))
}
