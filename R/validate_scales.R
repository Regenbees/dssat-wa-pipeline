# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/validate_scales.R
# =============================================================================
# Validate simulated vs observed yields at three scales: grid cell, region
# (agro-ecological latitude zone) and country. Regional/country metrics compare
# the mean simulated vs mean observed yield of each unit.

# West-Africa agro-ecological zones by latitude (editable).
lat_zone <- function(lat) {
  as.character(cut(lat, breaks = c(-Inf, 8, 11, 14, Inf),
                   labels = c("Guinea", "Sudan-Guinea", "Sahel-Sudan", "Sahel")))
}

.metric_row <- function(scale, sim, obs) {
  mm <- compute_all_metrics(sim, obs)
  data.frame(scale = scale, n_units = length(sim),
             rmse = round(mm[["rmse"]], 1), rrmse = round(mm[["rrmse"]], 1),
             d_index = round(mm[["d_index"]], 3), r2 = round(mm[["r2"]], 3),
             nse = round(mm[["nse"]], 3), mbe = round(mm[["mbe"]], 1),
             stringsAsFactors = FALSE)
}

# sim_by_grid: data.frame(GridID, sim). obs: data.frame(GridID, yield_obs, country, lat, lon).
metrics_by_scale <- function(sim_by_grid, obs) {
  m <- merge(obs, sim_by_grid, by = "GridID")
  m <- m[is.finite(m$sim) & is.finite(m$yield_obs), ]
  if (nrow(m) == 0) stop("No overlapping grid cells between simulation and observations.")
  m$region <- lat_zone(m$lat)

  agg <- function(grp) {
    a <- aggregate(cbind(sim, yield_obs) ~ m[[grp]], data = m, FUN = mean)
    names(a)[1] <- grp
    .metric_row(grp, a$sim, a$yield_obs)
  }
  rbind(.metric_row("grid", m$sim, m$yield_obs), agg("region"), agg("country"))
}

# Per-country mean simulated vs observed (for choosing the best variety/country).
country_summary <- function(sim_by_grid, obs) {
  m <- merge(obs, sim_by_grid, by = "GridID")
  m <- m[is.finite(m$sim) & is.finite(m$yield_obs), ]
  a <- aggregate(cbind(sim, yield_obs) ~ country, data = m, FUN = mean)
  a$n_grid <- aggregate(sim ~ country, data = m, FUN = length)$sim
  a$bias <- round(a$sim - a$yield_obs, 1)
  a$sim <- round(a$sim, 1); a$yield_obs <- round(a$yield_obs, 1)
  a
}
