# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-19 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/metrics.R
# =============================================================================
# Goodness-of-fit statistics comparing simulated vs observed vectors.
# Each function drops pairs where either value is NA before computing.

.clean_pairs <- function(sim, obs) {
  ok <- is.finite(sim) & is.finite(obs)
  list(sim = sim[ok], obs = obs[ok], n = sum(ok))
}

m_rmse <- function(sim, obs) {
  p <- .clean_pairs(sim, obs); if (p$n == 0) return(NA_real_)
  sqrt(mean((p$sim - p$obs)^2))
}

m_mae <- function(sim, obs) {
  p <- .clean_pairs(sim, obs); if (p$n == 0) return(NA_real_)
  mean(abs(p$sim - p$obs))
}

# Mean bias error (sim - obs); positive => model over-predicts.
m_mbe <- function(sim, obs) {
  p <- .clean_pairs(sim, obs); if (p$n == 0) return(NA_real_)
  mean(p$sim - p$obs)
}

# RMSE normalised by the observed mean, in percent.
m_rrmse <- function(sim, obs) {
  p <- .clean_pairs(sim, obs); if (p$n == 0) return(NA_real_)
  mo <- mean(p$obs); if (mo == 0) return(NA_real_)
  100 * sqrt(mean((p$sim - p$obs)^2)) / mo
}

m_r2 <- function(sim, obs) {
  p <- .clean_pairs(sim, obs); if (p$n < 2) return(NA_real_)
  v <- suppressWarnings(cor(p$sim, p$obs))
  if (is.na(v)) NA_real_ else v^2
}

# Nash-Sutcliffe efficiency: 1 perfect, <=0 no better than the observed mean.
m_nse <- function(sim, obs) {
  p <- .clean_pairs(sim, obs); if (p$n < 2) return(NA_real_)
  denom <- sum((p$obs - mean(p$obs))^2); if (denom == 0) return(NA_real_)
  1 - sum((p$sim - p$obs)^2) / denom
}

# Willmott's index of agreement: 1 perfect, 0 none.
m_d_index <- function(sim, obs) {
  p <- .clean_pairs(sim, obs); if (p$n < 2) return(NA_real_)
  mo <- mean(p$obs)
  den <- sum((abs(p$sim - mo) + abs(p$obs - mo))^2); if (den == 0) return(NA_real_)
  1 - sum((p$sim - p$obs)^2) / den
}

METRICS <- list(
  rmse    = m_rmse,
  rrmse   = m_rrmse,
  mae     = m_mae,
  mbe     = m_mbe,
  r2      = m_r2,
  nse     = m_nse,
  d_index = m_d_index
)

# Pearson correlation: r (not r2) -- keeps the SIGN, so a model that is
# anti-correlated with the observations is distinguishable from an uncorrelated
# one (r2 hides that).
m_r <- function(sim, obs) {
  ok <- is.finite(sim) & is.finite(obs)
  if (sum(ok) < 3) return(NA_real_)
  s <- sim[ok]; o <- obs[ok]
  if (stats::sd(s) == 0 || stats::sd(o) == 0) return(NA_real_)
  stats::cor(s, o)
}

# RMSE normalised by the MEAN of the observations, in % (nRMSE / CV(RMSE)).
# m_rrmse above normalises the same way; nrmse is kept as the explicit name used
# in the calibration reports.
m_nrmse <- function(sim, obs) {
  ok <- is.finite(sim) & is.finite(obs)
  if (!any(ok)) return(NA_real_)
  mo <- mean(obs[ok])
  if (mo == 0) return(NA_real_)
  100 * m_rmse(sim, obs) / mo
}

# Percent bias: >0 = model over-predicts.
m_pbias <- function(sim, obs) {
  ok <- is.finite(sim) & is.finite(obs)
  if (!any(ok) || sum(obs[ok]) == 0) return(NA_real_)
  100 * sum(sim[ok] - obs[ok]) / sum(obs[ok])
}

METRICS$r <- m_r
METRICS$nrmse <- m_nrmse
METRICS$pbias <- m_pbias

# TRUE if a larger value of the metric is a better fit.
HIGHER_IS_BETTER <- c(
  rmse = FALSE, rrmse = FALSE, nrmse = FALSE, mae = FALSE, mbe = FALSE,
  pbias = FALSE, r2 = TRUE, r = TRUE, nse = TRUE, d_index = TRUE
)

compute_all_metrics <- function(sim, obs) {
  vapply(METRICS, function(f) f(sim, obs), numeric(1))
}

# Compare two objective scores; mbe is judged by closeness to zero.
is_better <- function(new_val, old_val, objective) {
  if (is.na(new_val)) return(FALSE)
  if (is.na(old_val)) return(TRUE)
  if (objective == "mbe") return(abs(new_val) < abs(old_val))
  if (isTRUE(HIGHER_IS_BETTER[[objective]])) new_val > old_val else new_val < old_val
}
