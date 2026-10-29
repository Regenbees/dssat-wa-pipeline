# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_analysis/R2_05_probability_maps.R
# =============================================================================
# R2_05_probability_maps.R - probability distribution of seasonal yield, factual against counterfactual (MIROC6, 50 + 50 realizations).
# For every productive grid the thresholds are the 10th percentile, the median and the 90th percentile of the counterfactual seasonal yields of the
# recent period (50 realizations x 29 harvest years). The probability of a factual season below the 10th percentile, above the median and above the
# 90th percentile is compared with the same probability of the counterfactual seasons (10, 50 and 10 % in the absence of ties).
#   Fig. maps  change of probability (percentage points), 3 columns x 5 crops
#   Fig. dist  distribution of seasonal yield relative to the counterfactual mean of the grid, pooled over productive grids
# Writes transfer/results_report2/<Crop>_prob_grid.csv, prob_ratio_distribution.csv. Run after R2_01.
#   Rscript R2_05_probability_maps.R [crop1,crop2]

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else getwd() })
source(file.path(.sd, "R2_00_config.R"))
suppressMessages({library(data.table); library(ggplot2); library(sf); library(patchwork)})
args <- commandArgs(trailingOnly = TRUE)
if (length(args)) CROPS <- intersect(CROPS, strsplit(args[1], ",")[[1]])
BR <- seq(0, 4, by = 0.02)
HIST <- list()
for (cr in CROPS) {
  t0 <- Sys.time()
  G <- fread(file.path(OUT2, sprintf("%s_grid_stats.csv", cr)))
  ids <- G[productive == TRUE, GridID]
  rd <- function(sc) fread(file.path(DB_DIR, cr, sprintf("%s_grid_year_%s.csv", cr, sc)), select = c("GridID", "Yield", "year"))[GridID %in% ids & year %in% P_RECENT]
  F <- rd("historical"); N <- rd("hist-nat")
  thr <- N[, .(p10 = quantile(Yield, .10, names = FALSE), p50 = quantile(Yield, .50, names = FALSE), p90 = quantile(Yield, .90, names = FALSE)), by = GridID]
  pr <- function(D, tag) { x <- merge(D, thr, by = "GridID")
                           r <- x[, .(a = mean(Yield <= p10), b = mean(Yield > p50), c = mean(Yield > p90)), by = GridID]
                           setnames(r, c("a", "b", "c"), paste0(c("below_p10_", "above_p50_", "above_p90_"), tag)); r }
  P <- merge(pr(F, "F"), pr(N, "N"), by = "GridID")
  P[, `:=`(d_below_p10 = 100 * (below_p10_F - below_p10_N), d_above_p50 = 100 * (above_p50_F - above_p50_N), d_above_p90 = 100 * (above_p90_F - above_p90_N))]
  P[, `:=`(lon = G$lon[match(GridID, G$GridID)], lat = G$lat[match(GridID, G$GridID)], country = G$country[match(GridID, G$GridID)])]
  fwrite(P, file.path(OUT2, sprintf("%s_prob_grid.csv", cr)))
  # distribution of seasonal yield relative to the counterfactual recent mean of the grid
  mN <- G[productive == TRUE, .(GridID, m = mean_N_recent)]
  hh <- function(D, sc) { x <- merge(D, mN, by = "GridID"); v <- pmin(x$Yield / x$m, 3.999)
                          h <- tabulate(findInterval(v, BR, rightmost.closed = TRUE), nbins = length(BR) - 1)
                          data.table(crop = cr, scenario = sc, lo = BR[-length(BR)], hi = BR[-1], share = h / sum(h)) }
  HIST[[cr]] <- rbind(hh(F, "factual"), hh(N, "counterfactual"))
  log2_msg("%-12s %d grids, %.1f min | factual below P10 %.1f %%, above median %.1f %%, above P90 %.1f %% (counterfactual %.1f, %.1f, %.1f)", cr, length(ids),
           as.numeric(difftime(Sys.time(), t0, units = "mins")), 100 * mean(P$below_p10_F), 100 * mean(P$above_p50_F), 100 * mean(P$above_p90_F),
           100 * mean(P$below_p10_N), 100 * mean(P$above_p50_N), 100 * mean(P$above_p90_N))
}
H <- rbindlist(HIST); fwrite(H, file.path(OUT2, "prob_ratio_distribution.csv"))

# ---------------- figures
sf::sf_use_s2(FALSE)
shp <- sf::st_read(SHP_COUNTRIES, quiet = TRUE)
by_c <- split(seq_len(nrow(shp)), shp$COUNTRY)
cty <- sf::st_sf(country = names(by_c), geometry = do.call(c, lapply(by_c, function(i) sf::st_union(sf::st_geometry(shp)[i]))), crs = sf::st_crs(shp))
lk <- fread(LOOKUP, encoding = "UTF-8")
xlim <- range(lk$lon) + c(-0.5, 0.5); ylim <- range(lk$lat) + c(-0.5, 0.5)
LB <- c("< -20", "-20 to -10", "-10 to -5", "-5 to 5", "5 to 10", "10 to 20", "> 20")
BRK <- c(-Inf, -20, -10, -5, 5, 10, 20, Inf)
PAL <- c("#8C510A", "#D8B365", "#F6E8C3", "#F5F5F5", "#C7EAE5", "#5AB4AC", "#01665E")
panel <- function(x, var, show_title, title, ylab, show_y) {
  x <- copy(x); x[, cc := cut(get(var), BRK, labels = LB, right = FALSE)]
  ggplot() + geom_tile(data = x, aes(lon, lat, fill = cc), width = 0.5, height = 0.5) + geom_sf(data = cty, fill = NA, colour = "grey25", linewidth = 0.15) +
    scale_fill_manual(values = setNames(PAL, LB), limits = LB, drop = FALSE, na.translate = FALSE, name = NULL) +
    coord_sf(xlim = xlim, ylim = ylim, expand = FALSE) + labs(title = if (show_title) title else NULL, y = if (show_y) ylab else NULL, x = NULL) + theme_void(base_size = 8) +
    theme(plot.title = element_text(face = "bold", hjust = 0.5, size = 7.5), axis.title.y = element_text(angle = 90, face = "bold", size = 8.5, margin = margin(r = 3)),
          legend.position = "none", panel.border = element_rect(colour = "grey60", fill = NA, linewidth = 0.3), plot.margin = margin(1, 1, 1, 1))
}
pl <- list()
for (k in seq_along(CROPS)) {
  cr <- CROPS[k]; x <- fread(file.path(OUT2, sprintf("%s_prob_grid.csv", cr)))
  pl[[3 * k - 2]] <- panel(x, "d_below_p10", k == 1, "Below P10", CROP_LAB[[cr]], TRUE)
  pl[[3 * k - 1]] <- panel(x, "d_above_p50", k == 1, "Above median", CROP_LAB[[cr]], FALSE)
  pl[[3 * k]]     <- panel(x, "d_above_p90", k == 1, "Above P90", CROP_LAB[[cr]], FALSE)
}
leg <- ggplot(data.frame(lev = factor(LB, levels = LB), x = 1, y = seq_along(LB)), aes(x, y, fill = lev)) + geom_tile() +
  scale_fill_manual(values = setNames(PAL, LB), drop = FALSE, name = "Change of probability
(percentage points)") + coord_cartesian(xlim = c(10, 11)) + theme_void() +
  theme(legend.position = "left", legend.key.width = unit(0.3, "cm"), legend.key.height = unit(0.3, "cm"), legend.text = element_text(size = 6.5), legend.title = element_text(size = 6.5))
fig <- (wrap_plots(pl, ncol = 3) | leg) + plot_layout(widths = c(3, 0.55))
ggsave(file.path(R2_FIGS, "R2_fig_maps_probability.png"), fig, width = 6.8, height = 6.2, dpi = 300, device = ragg::agg_png, bg = "white")
H[, crop := factor(CROP_LAB[crop], levels = CROP_LAB[CROPS])]; H[, mid := 100 * (lo + hi) / 2]
# kernel smoothing of the binned shares (Gaussian, bandwidth 5 % of the counterfactual mean), expressed as probability density (per 1 % of relative yield)
SM <- H[, { d <- stats::density(mid, weights = share / sum(share), bw = 5, from = 0, to = 300, n = 301)
            .(x = d$x, y = d$y) }, by = .(crop, scenario)]
MED <- H[, .(med = mid[which(cumsum(share) / sum(share) >= 0.5)[1]]), by = .(crop, scenario)]
pd <- ggplot(SM, aes(x, y, colour = scenario)) + geom_vline(xintercept = 100, colour = "grey60", linewidth = 0.3) + geom_line(linewidth = 0.7) +
  geom_vline(data = MED, aes(xintercept = med, colour = scenario), linetype = 2, linewidth = 0.4, show.legend = FALSE) +
  scale_colour_manual(values = c(factual = "#B2182B", counterfactual = "#2166AC"), labels = c(factual = "Factual (historical)", counterfactual = "Counterfactual (hist-nat)"), name = NULL) +
  facet_wrap(~crop, ncol = 3, scales = "free_y") + scale_x_continuous(breaks = seq(0, 300, 50), limits = c(0, 300)) +
  labs(x = "Seasonal yield (% of the counterfactual mean yield of the grid), 1990 to 2018", y = "Density") + theme_bw(base_size = 8) +
  theme(legend.position = "bottom", strip.text = element_text(face = "bold"), panel.grid.minor = element_blank())
ggsave(file.path(R2_FIGS, "R2_fig_distribution.pdf"), pd, width = 6.8, height = 4.6, device = grDevices::pdf)
log2_msg("done")
