# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_analysis/R1_10_grid_significance.R
# =============================================================================
# R1_10_grid_significance.R - spatial distribution of the significance of the yield-weather relationship at grid level (Report 1).
# For every grid, one regression over its years, for the reported (Obs) and the simulated (Sim) yield, on the matched grid-years of R1_02:
#   MODEL A  actual yield     ~ actual season indicators (rain_total, tmean, hot_days, max_dry_spell, co2, + rain_first30 for Sorghum and
#            PearlMillet, + srad_mean for Rice and Cassava)                              -> main text
#   MODEL B  detrended yield  ~ season anomalies (rain_total_a, tmean_a, hot_days, max_dry_spell, co2_a, + rain_first30_a, + srad_mean_a)
#            -> supplement
# A grid is fitted if it has >= MIN_YEARS complete years and >= 6 residual degrees of freedom. The significance level is the p value of the
# F test of the model (all slopes zero). Classes: p < 0.001, < 0.01, < 0.05, < 0.10, and not significant.
# Note: a statistic is assigned to all grids of a province, so neighbouring grids are not independent, and 5 % of grids are expected to be
# significant at p < 0.05 by chance alone.
#
#   Rscript R1_10_grid_significance.R
# Output: transfer/results_report1/R1_grid_significance.csv (one row per crop, series, model, grid), R1_grid_significance_summary.csv,
#   figures/R1_fig_grid_significance_A.png (main text) and R1_fig_grid_significance_B.png (supplement); also copied to REPORT_FIGURES.

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else getwd() })
source(file.path(.sd, "R1_00_config.R"))
suppressMessages({library(ggplot2); library(sf); library(patchwork)})
MIN_YEARS <- 12L
fdir <- file.path(OUT, "figures"); dir.create(fdir, recursive = TRUE, showWarnings = FALSE); dir.create(REPORT_FIGURES, recursive = TRUE, showWarnings = FALSE)
CROP_ORDER <- c("Maize", "Rice", "Sorghum", "PearlMillet", "Cassava")
CROP_LAB <- c(Maize = "Maize", Rice = "Rice", Sorghum = "Sorghum", PearlMillet = "Pearl millet", Cassava = "Cassava")
preds_actual  <- function(cr) c("rain_total", "tmean", "hot_days", "max_dry_spell", "co2", if (cr %in% c("Sorghum", "PearlMillet")) "rain_first30", if (cr %in% c("Rice", "Cassava")) "srad_mean")
preds_anomaly <- function(cr) c("rain_total_a", "tmean_a", "hot_days", "max_dry_spell", "co2_a", if (cr %in% c("Sorghum", "PearlMillet")) "rain_first30_a", if (cr %in% c("Rice", "Cassava")) "srad_mean_a")
lk <- utils::read.csv(LOOKUP, stringsAsFactors = FALSE, encoding = "UTF-8")

fit_grid <- function(y, X) {
  X <- X[, apply(X, 2, stats::sd) > 0, drop = FALSE]
  n <- length(y); k <- ncol(X)
  if (k == 0 || n - k - 1 < 6 || stats::sd(y) == 0) return(NULL)
  f <- stats::lm.fit(cbind(1, X), y); sse <- sum(f$residuals^2); sst <- sum((y - mean(y))^2)
  r2 <- 1 - sse / sst; dfr <- n - k - 1
  Fv <- ((sst - sse) / k) / (sse / dfr)
  c(n = n, k = k, R2 = r2, adjR2 = 1 - (1 - r2) * (n - 1) / dfr, p = stats::pf(Fv, k, dfr, lower.tail = FALSE))
}
res <- list()
for (cr in CROP_ORDER) {
  m <- utils::read.csv(file.path(OUT, "matched", sprintf("%s_cell_year.csv", cr)), stringsAsFactors = FALSE, encoding = "UTF-8")
  cl <- utils::read.csv(file.path(OUT, "climate", sprintf("%s_climate_indicators.csv", cr)), stringsAsFactors = FALSE)
  d <- merge(m, cl, by = c("GridID", "Year"))
  specs <- list(list(model = "A", series = "Obs", y = "obs_actual", X = preds_actual(cr)), list(model = "A", series = "Sim", y = "sim_actual", X = preds_actual(cr)),
                list(model = "B", series = "Obs", y = "obs_detrended", X = preds_anomaly(cr)), list(model = "B", series = "Sim", y = "sim_detrended", X = preds_anomaly(cr)))
  idx <- split(seq_len(nrow(d)), d$GridID)
  for (sp in specs) {
    for (g in names(idx)) {
      x <- d[idx[[g]], c(sp$y, sp$X)]; x <- x[stats::complete.cases(x), ]
      if (nrow(x) < MIN_YEARS) next
      r <- fit_grid(x[[sp$y]], as.matrix(x[, sp$X, drop = FALSE]))
      if (is.null(r)) next
      res[[length(res) + 1L]] <- data.frame(crop = cr, GridID = g, model = sp$model, series = sp$series, n = r[["n"]], k = r[["k"]], R2 = r[["R2"]], adjR2 = r[["adjR2"]], p = r[["p"]], stringsAsFactors = FALSE)
    }
  }
  log_msg("%-12s done", cr)
}
gs <- do.call(rbind, res)
gs$lon <- lk$lon[match(gs$GridID, lk$GridID)]; gs$lat <- lk$lat[match(gs$GridID, lk$GridID)]; gs$country <- lk$country[match(gs$GridID, lk$GridID)]
utils::write.csv(gs, file.path(OUT, "R1_grid_significance.csv"), row.names = FALSE)
summ <- do.call(rbind, lapply(split(gs, list(gs$crop, gs$series, gs$model), drop = TRUE), function(x)
  data.frame(crop = x$crop[1], series = x$series[1], model = x$model[1], grids = nrow(x), median_years = stats::median(x$n), median_R2 = stats::median(x$R2), median_adjR2 = stats::median(x$adjR2),
             p05 = 100 * mean(x$p < 0.05), p01 = 100 * mean(x$p < 0.01), p001 = 100 * mean(x$p < 0.001), stringsAsFactors = FALSE)))
utils::write.csv(summ, file.path(OUT, "R1_grid_significance_summary.csv"), row.names = FALSE)
print(summ[order(summ$model, summ$series, summ$crop), ], row.names = FALSE)

# ---------------------------------------------------------------- maps
sf::sf_use_s2(FALSE)
shp <- sf::st_read(SHP_COUNTRIES, quiet = TRUE)
by_c <- split(seq_len(nrow(shp)), shp$COUNTRY)
cty <- sf::st_sf(country = names(by_c), geometry = do.call(c, lapply(by_c, function(i) sf::st_union(sf::st_geometry(shp)[i]))), crs = sf::st_crs(shp))
xlim <- range(lk$lon) + c(-0.5, 0.5); ylim <- range(lk$lat) + c(-0.5, 0.5)
LV <- c("p < 0.001", "p < 0.01", "p < 0.05", "p < 0.10", "not significant")
PAL <- c("#08306B", "#2171B5", "#6BAED6", "#C6DBEF", "#E0E0E0")
cls <- function(p) factor(ifelse(p < 0.001, LV[1], ifelse(p < 0.01, LV[2], ifelse(p < 0.05, LV[3], ifelse(p < 0.10, LV[4], LV[5])))), levels = LV)
panel <- function(x, title, ylab, show_title, show_y) {
  ggplot() + geom_tile(data = x, aes(lon, lat, fill = cl), width = 0.5, height = 0.5) + geom_sf(data = cty, fill = NA, colour = "grey25", linewidth = 0.15) +
    scale_fill_manual(values = setNames(PAL, LV), limits = LV, drop = FALSE, name = NULL) + coord_sf(xlim = xlim, ylim = ylim, expand = FALSE) +
    labs(title = if (show_title) title else NULL, x = NULL, y = if (show_y) ylab else NULL) + theme_void(base_size = 8) +
    theme(plot.title = element_text(face = "bold", hjust = 0.5, size = 9), axis.title.y = element_text(angle = 90, face = "bold", size = 9, margin = margin(r = 3)),
          legend.position = "none", panel.border = element_rect(colour = "grey60", fill = NA, linewidth = 0.3), plot.margin = margin(1, 1, 1, 1))
}
legend_panel <- function() {
  ggplot(data.frame(lev = factor(LV, levels = LV), x = 1, y = seq_along(LV)), aes(x, y, fill = lev)) + geom_tile() +
    scale_fill_manual(values = setNames(PAL, LV), limits = LV, drop = FALSE, name = "F test:") +
    coord_cartesian(xlim = c(10, 11)) + theme_void() +
    theme(legend.position = "bottom", legend.key.width = unit(0.4, "cm"), legend.key.height = unit(0.3, "cm"), legend.text = element_text(size = 6.5), legend.title = element_text(size = 7, face = "bold"))
}
for (mod in c("A", "B")) {
  rows <- list()
  for (k in seq_along(CROP_ORDER)) {
    cr <- CROP_ORDER[k]
    po <- gs[gs$crop == cr & gs$model == mod & gs$series == "Obs", ]; ps <- gs[gs$crop == cr & gs$model == mod & gs$series == "Sim", ]
    po$cl <- cls(po$p); ps$cl <- cls(ps$p)
    rows[[k]] <- (panel(po, "Reported yield", CROP_LAB[[cr]], k == 1, TRUE) | panel(ps, "Simulated yield", CROP_LAB[[cr]], k == 1, FALSE))
  }
  fig <- wrap_plots(c(rows, list(legend_panel())), ncol = 1, heights = c(1, 1, 1, 1, 1, 0.14))
  out <- file.path(fdir, sprintf("R1_fig_grid_significance_%s.png", mod))
  ggsave(out, fig, width = 5.2, height = 8.6, dpi = 300, device = ragg::agg_png)
  file.copy(out, file.path(REPORT_FIGURES, basename(out)), overwrite = TRUE)
}
log_msg("done")
