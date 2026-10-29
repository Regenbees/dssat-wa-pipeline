# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_analysis/R2_04_agreement.R
# =============================================================================
# R2_04_agreement.R - agreement between the W5E5 simulation (Report 1 final run) and the factual MIROC6 ensemble (historical + SSP2-4.5),
# 1979-2017, productive grids. The ensemble mean uses ALL 50 realizations. Run after R2_01.
#   Fig. agreement scatter: grid means, W5E5 against ensemble mean, with r, d, bias, RMSE
#   Fig. agreement time series: domain mean per harvest year, W5E5 against ensemble mean and 5th-95th percentile of realizations
# Writes transfer/results_report2/agreement_metrics.csv and figures to reports/Report 2/figures.
#   Rscript R2_04_agreement.R

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else getwd() })
source(file.path(.sd, "R2_00_config.R"))
suppressMessages({library(data.table); library(ggplot2)})
willmott <- function(p, o) 1 - sum((p - o)^2) / sum((abs(p - mean(o)) + abs(o - mean(o)))^2)
SC <- list(); TS <- list(); MET <- list()
for (cr in CROPS) {
  G <- fread(file.path(OUT2, sprintf("%s_grid_stats.csv", cr)), select = c("GridID", "productive"))
  ids <- G[productive == TRUE, GridID]
  W <- fread(file.path(DB_DIR, cr, sprintf("%s_grid_year_w5e5.csv", cr)), select = c("GridID", "Yield", "year"))[GridID %in% ids]
  F <- fread(file.path(DB_DIR, cr, sprintf("%s_grid_year_historical.csv", cr)), select = c("GridID", "Yield", "gcm", "year"))[GridID %in% ids]
  yrs <- intersect(unique(W$year), unique(F$year)); yrs <- yrs[yrs >= 1979 & yrs <= 2017]
  W <- W[year %in% yrs]; F <- F[year %in% yrs]
  log2_msg("%-12s %d realizations, %d grids, %d-%d", cr, uniqueN(F$gcm), length(ids), min(yrs), max(yrs))
  gm <- merge(W[, .(w5e5 = mean(Yield)), by = GridID], F[, .(miroc = mean(Yield)), by = GridID], by = "GridID")   # mean over all realizations and years
  gm[, crop := cr]
  SC[[cr]] <- gm
  tw <- W[, .(w5e5 = mean(Yield)), by = year]
  tf <- F[, .(y = mean(Yield)), by = .(gcm, year)][, .(miroc = mean(y), p05 = quantile(y, .05), p95 = quantile(y, .95)), by = year]
  t <- merge(tw, tf, by = "year"); t[, crop := cr]; TS[[cr]] <- t
  MET[[cr]] <- data.table(crop = cr, grids = nrow(gm), realizations = uniqueN(F$gcm), w5e5_mean = mean(gm$w5e5), miroc_mean = mean(gm$miroc),
    bias_pct = 100 * (mean(gm$miroc) - mean(gm$w5e5)) / mean(gm$w5e5), r_grid = cor(gm$w5e5, gm$miroc), d_grid = willmott(gm$miroc, gm$w5e5),
    rmse_grid = sqrt(mean((gm$miroc - gm$w5e5)^2)), r_domain_series = cor(t$w5e5, t$miroc),
    r_domain_series_detrended = cor(resid(lm(w5e5 ~ year, t)), resid(lm(miroc ~ year, t))))
}
M <- rbindlist(MET); fwrite(M, file.path(OUT2, "agreement_metrics.csv")); print(M)
SC <- rbindlist(SC); TS <- rbindlist(TS)
fwrite(SC, file.path(OUT2, "agreement_grid_means.csv")); fwrite(TS, file.path(OUT2, "agreement_domain_series.csv"))
lab <- function(x) factor(CROP_LAB[x], levels = CROP_LAB[CROPS])
SC[, crop := lab(crop)]; TS[, crop := lab(crop)]; M[, crop := lab(crop)]
M[, txt := sprintf("r = %.2f, d = %.2f\nbias %+.1f %%", r_grid, d_grid, bias_pct)]
lim <- SC[, .(m = max(w5e5, miroc)), by = crop]
p1 <- ggplot(SC, aes(w5e5, miroc)) + geom_point(size = 0.35, alpha = 0.35, colour = "#2166AC") + geom_abline(slope = 1, intercept = 0, linetype = 2, colour = "grey30") +
  geom_blank(data = lim, aes(x = m, y = m)) + geom_blank(data = lim, aes(x = 0, y = 0)) +
  geom_text(data = M, aes(x = -Inf, y = Inf, label = txt), hjust = -0.05, vjust = 1.2, size = 2.6, inherit.aes = FALSE) +
  facet_wrap(~crop, ncol = 3, scales = "free") + scale_x_continuous(labels = function(v) format(v, big.mark = ",", trim = TRUE)) +
  scale_y_continuous(labels = function(v) format(v, big.mark = ",", trim = TRUE)) +
  labs(x = "W5E5 simulation, mean yield 1979 to 2017 (kg/ha)", y = "MIROC6 factual ensemble mean, 50 realizations (kg/ha)") +
  theme_bw(base_size = 8) + theme(strip.text = element_text(face = "bold"), panel.grid.minor = element_blank())
ggsave(file.path(R2_FIGS, "R2_fig_agreement_scatter.png"), p1, width = 6.8, height = 4.6, dpi = 300)
p2 <- ggplot(TS, aes(year)) + geom_ribbon(aes(ymin = p05, ymax = p95), fill = "#B2182B", alpha = 0.2) +
  geom_line(aes(y = miroc, colour = "MIROC6 factual, ensemble mean"), linewidth = 0.6) + geom_line(aes(y = w5e5, colour = "W5E5 simulation"), linewidth = 0.6) +
  scale_colour_manual(values = c("MIROC6 factual, ensemble mean" = "#B2182B", "W5E5 simulation" = "black"), name = NULL) +
  facet_wrap(~crop, ncol = 2, scales = "free_y") + scale_y_continuous(labels = function(v) format(v, big.mark = ",", trim = TRUE)) +
  labs(x = "Harvest year", y = "Mean yield of productive grids (kg/ha)") + theme_bw(base_size = 9) +
  theme(legend.position = "bottom", strip.text = element_text(face = "bold"), panel.grid.minor = element_blank())
ggsave(file.path(R2_FIGS, "R2_fig_agreement_timeseries.pdf"), p2, width = 6.8, height = 6.2, device = grDevices::pdf)
log2_msg("done")
