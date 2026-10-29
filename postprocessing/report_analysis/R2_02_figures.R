# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_analysis/R2_02_figures.R
# =============================================================================
# R2_02_figures.R - figures and tables of Report 2 (factual against counterfactual yield). Run after R2_01.
#   Fig. 1  maps: mean factual yield, mean counterfactual yield, relative difference (significant grids only), recent period
#   Fig. 2  domain time series of both ensembles with the 5th to 95th percentile of the realizations
#   Fig. 3  country-level relative difference with 90 % bootstrap interval over realizations
#   Fig. S1 maps of the absolute difference (kg/ha)
#   Fig. S2 maps of the frequency of low-yield years, factual relative to counterfactual (risk ratio)
#   Tables: t_country.tex (country x crop, % difference), t_w5e5.tex (MIROC factual against W5E5 run)
#
#   Rscript R2_02_figures.R

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else getwd() })
source(file.path(.sd, "R2_00_config.R"))
suppressMessages({library(data.table); library(ggplot2); library(sf); library(patchwork)})
BS <- "\\"
sf::sf_use_s2(FALSE)
shp <- sf::st_read(SHP_COUNTRIES, quiet = TRUE)
by_c <- split(seq_len(nrow(shp)), shp$COUNTRY)
cty <- sf::st_sf(country = names(by_c), geometry = do.call(c, lapply(by_c, function(i) sf::st_union(sf::st_geometry(shp)[i]))), crs = sf::st_crs(shp))
lk <- fread(LOOKUP, encoding = "UTF-8")
xlim <- range(lk$lon) + c(-0.5, 0.5); ylim <- range(lk$lat) + c(-0.5, 0.5)
G <- rbindlist(lapply(CROPS, function(cr) { x <- fread(file.path(OUT2, sprintf("%s_grid_stats.csv", cr))); x[, crop := cr]; x[productive == TRUE] }))
fdir <- file.path(OUT2, "figures")

panel <- function(x, var, scale, title, ylab, show_title, show_y) {
  ggplot() + geom_tile(data = x, aes(lon, lat, fill = .data[[var]]), width = 0.5, height = 0.5) +
    geom_sf(data = cty, fill = NA, colour = "grey25", linewidth = 0.15) + scale + coord_sf(xlim = xlim, ylim = ylim, expand = FALSE) +
    labs(title = if (show_title) title else NULL, x = NULL, y = if (show_y) ylab else NULL) + theme_void(base_size = 8) +
    theme(plot.title = element_text(face = "bold", hjust = 0.5, size = 8.5), axis.title.y = element_text(angle = 90, face = "bold", size = 8.5, margin = margin(r = 3)),
          legend.position = "none", panel.border = element_rect(colour = "grey60", fill = NA, linewidth = 0.3), plot.margin = margin(1, 1, 1, 1))
}
legend_panel <- function(levels, pal, pos = "left") {
  ggplot(data.frame(lev = factor(levels, levels = levels), x = 1, y = seq_along(levels)), aes(x, y, fill = lev)) + geom_tile() +
    scale_fill_manual(values = setNames(pal, levels), drop = FALSE, name = NULL) + coord_cartesian(xlim = c(10, 11)) + theme_void() +
    theme(legend.position = pos, legend.key.width = unit(0.3, "cm"), legend.key.height = unit(0.3, "cm"), legend.text = element_text(size = 6.5), plot.margin = margin(0, 0, 0, 0))
}
PAL_Y <- c("#FFFFCC", "#D9F0A3", "#ADDD8E", "#78C679", "#31A354", "#006837", "#00441B")
LB_D <- c("< -20", "-20 to -10", "-10 to -5", "-5 to 5", "5 to 10", "10 to 20", "> 20", "not significant")
BR_D <- c(-Inf, -20, -10, -5, 5, 10, 20, Inf)
PAL_D <- c("#B2182B", "#EF8A62", "#FDDBC7", "#F7F7F7", "#D1E5F0", "#67A9CF", "#2166AC", "#D0D0D0")
cut_d <- function(v, sig) { z <- cut(v, BR_D, labels = LB_D[1:7], right = FALSE); z <- as.character(z); z[!sig] <- LB_D[8]; factor(z, levels = LB_D) }

# ---------------- Fig. 1
rows <- list()
for (k in seq_along(CROPS)) {
  cr <- CROPS[k]; x <- copy(G[crop == cr])
  top <- quantile(c(x$mean_F_recent, x$mean_N_recent), 0.98, names = FALSE)
  br <- pretty(c(0, top), n = 6); br <- br[br <= top * 1.001]; br <- br[seq_len(min(length(br), 7))]
  kk <- max(br) >= 10000                       # cassava classes are given in thousand kg/ha to keep the legend narrow
  fb <- function(v) if (kk) format(v / 1000, trim = TRUE) else format(v, big.mark = ",", trim = TRUE)
  lab <- c(paste0(fb(br[-length(br)]), "-", fb(br[-1])), paste0("> ", fb(br[length(br)])))
  x[, cF := cut(mean_F_recent, c(br, Inf), labels = lab, right = FALSE, include.lowest = TRUE)]; x[, cN := cut(mean_N_recent, c(br, Inf), labels = lab, right = FALSE, include.lowest = TRUE)]
  x[, cD := cut_d(pct_recent, p_diff < 0.05)]
  pal <- PAL_Y[seq_along(lab)]
  scY <- scale_fill_manual(values = setNames(pal, lab), limits = lab, drop = FALSE, na.translate = FALSE, name = NULL)
  scD <- scale_fill_manual(values = setNames(PAL_D, LB_D), limits = LB_D, drop = FALSE, na.translate = FALSE, name = NULL)
  rows[[k]] <- (panel(x, "cF", scY, "Factual (kg/ha)", CROP_LAB[[cr]], k == 1, TRUE) | panel(x, "cN", scY, "Counterfactual (kg/ha)", CROP_LAB[[cr]], k == 1, FALSE) |
                legend_panel(lab, pal) | panel(x, "cD", scD, "Difference (%)", CROP_LAB[[cr]], k == 1, FALSE) | legend_panel(LB_D, PAL_D)) + plot_layout(widths = c(1, 1, 0.42, 1, 0.58))
}
out <- file.path(fdir, "R2_fig_maps_mean_difference.png")
ggsave(out, wrap_plots(rows, ncol = 1), width = 6.8, height = 6.5, dpi = 300, device = ragg::agg_png)
file.copy(out, file.path(R2_FIGS, basename(out)), overwrite = TRUE)

# ---------------- Fig. 2 time series
TS <- rbindlist(lapply(CROPS, function(cr) fread(file.path(OUT2, sprintf("%s_ts_domain.csv", cr)))))
TS[, crop := factor(CROP_LAB[crop], levels = CROP_LAB[CROPS])]
p2 <- ggplot(TS, aes(year, mean, colour = scenario, fill = scenario)) +
  geom_ribbon(aes(ymin = p05, ymax = p95), alpha = 0.22, colour = NA) + geom_line(linewidth = 0.7) +
  scale_colour_manual(values = c(factual = "#B2182B", counterfactual = "#2166AC"), labels = c(factual = "Factual (historical)", counterfactual = "Counterfactual (hist-nat)"), name = NULL) +
  scale_fill_manual(values = c(factual = "#B2182B", counterfactual = "#2166AC"), labels = c(factual = "Factual (historical)", counterfactual = "Counterfactual (hist-nat)"), name = NULL) +
  facet_wrap(~crop, ncol = 2, scales = "free_y") + scale_y_continuous(labels = function(v) format(v, big.mark = ",", scientific = FALSE, trim = TRUE)) +
  labs(x = "Harvest year", y = "Mean yield of productive grids (kg/ha)") + theme_bw(base_size = 9) +
  theme(legend.position = "bottom", strip.text = element_text(face = "bold"), panel.grid.minor = element_blank())
ggsave(file.path(fdir, "R2_fig_timeseries.pdf"), p2, width = 6.8, height = 6.2, device = grDevices::pdf)
file.copy(file.path(fdir, "R2_fig_timeseries.pdf"), file.path(R2_FIGS, "R2_fig_timeseries.pdf"), overwrite = TRUE)

# ---------------- Fig. 3 country
C <- rbindlist(lapply(CROPS, function(cr) fread(file.path(OUT2, sprintf("%s_country.csv", cr)))))
C[, crop := factor(CROP_LAB[crop], levels = CROP_LAB[CROPS])]
ord <- c(sort(setdiff(unique(C$country), "West Africa"), decreasing = TRUE), "West Africa")
C[, country := factor(country, levels = ord)]
C[, sig := fifelse(pct_lo > 0 | pct_hi < 0, "90 % interval excludes zero", "90 % interval includes zero")]
p3 <- ggplot(C[grids >= 5], aes(pct, country, colour = sig)) + geom_vline(xintercept = 0, linewidth = 0.3, colour = "grey40") +
  geom_errorbarh(aes(xmin = pct_lo, xmax = pct_hi), height = 0, linewidth = 0.5) + geom_point(size = 1.4) +
  scale_colour_manual(values = c("90 % interval excludes zero" = "#B2182B", "90 % interval includes zero" = "grey50"), name = NULL) +
  facet_wrap(~crop, nrow = 1, scales = "free_x") + labs(x = "Factual minus counterfactual yield (% of counterfactual), 1990 to 2018", y = NULL) +
  theme_bw(base_size = 8) + theme(legend.position = "bottom", strip.text = element_text(face = "bold"), panel.grid.minor = element_blank())
ggsave(file.path(fdir, "R2_fig_country.pdf"), p3, width = 7.2, height = 3.9, device = grDevices::pdf)
file.copy(file.path(fdir, "R2_fig_country.pdf"), file.path(R2_FIGS, "R2_fig_country.pdf"), overwrite = TRUE)

# ---------------- Fig. S1 absolute difference, Fig. S2 low-yield risk ratio
BR_A <- c(-Inf, -400, -200, -100, -25, 25, 100, 200, 400, Inf); LB_A <- c("< -400", "-400 to -200", "-200 to -100", "-100 to -25", "-25 to 25", "25 to 100", "100 to 200", "200 to 400", "> 400")
PAL_A <- c("#67001F", "#B2182B", "#EF8A62", "#FDDBC7", "#F7F7F7", "#D1E5F0", "#67A9CF", "#2166AC", "#053061")
BR_R <- c(0, 0.5, 0.8, 1.25, 2, 4, Inf); LB_R <- c("< 0.5", "0.5 to 0.8", "0.8 to 1.25", "1.25 to 2", "2 to 4", "> 4")
PAL_R <- c("#2166AC", "#92C5DE", "#F7F7F7", "#F4A582", "#D6604D", "#67001F")
mk <- function(var, br, lb, pal, ttl, fn, cuts) {
  rows <- list()
  for (k in seq_along(CROPS)) {
    cr <- CROPS[k]; x <- copy(G[crop == cr]); x[, v := cuts(x)]
    x[, cc := cut(v, br, labels = lb, right = FALSE, include.lowest = TRUE)]
    sc <- scale_fill_manual(values = setNames(pal, lb), limits = lb, drop = FALSE, na.translate = FALSE, name = NULL)
    rows[[k]] <- (panel(x, "cc", sc, ttl, CROP_LAB[[cr]], FALSE, TRUE) | legend_panel(lb, pal)) + plot_layout(widths = c(1, 0.4))
  }
  # five crops as 2 columns
  fig <- wrap_plots(rows, ncol = 2)
  ggsave(file.path(fdir, fn), fig, width = 5.6, height = 4.4, dpi = 300, device = ragg::agg_png)
  file.copy(file.path(fdir, fn), file.path(R2_FIGS, fn), overwrite = TRUE)
}
mk("diff", BR_A, LB_A, PAL_A, "Factual minus counterfactual (kg/ha)", "R2_fig_maps_absolute.png", function(x) x$diff_recent)
G[, risk := fifelse(low_N > 0, low_F / low_N, NA_real_)]
mk("risk", BR_R, LB_R, PAL_R, "Low-yield frequency ratio", "R2_fig_maps_lowyield.png", function(x) { v <- x$low_F / pmax(x$low_N, 1e-9); v })

# ---------------- tables
fmtp <- function(x) sprintf("%+.1f", x)
cw <- dcast(C[grids >= 5, .(crop, country, txt = sprintf("%s (%s, %s)", fmtp(pct), fmtp(pct_lo), fmtp(pct_hi)))], country ~ crop, value.var = "txt")
cw[, country := factor(country, levels = c(sort(setdiff(country, "West Africa")), "West Africa"))]; setorder(cw, country)
L <- character(0)
for (i in seq_len(nrow(cw))) {
  u <- as.character(cw$country[i]); cells <- vapply(CROP_LAB[CROPS], function(cl) { v <- cw[[cl]][i]; if (is.na(v)) "--" else v }, "")
  if (u == "West Africa") cells <- paste0(BS, "textbf{", cells, "}")
  L <- c(L, paste0(if (u == "West Africa") paste0(BS, "textbf{West Africa}") else u, " & ", paste(cells, collapse = " & "), " ", BS, BS), paste0(BS, "hline"))
}
L[length(L)] <- paste0(L[length(L)], "%")
writeLines(enc2utf8(L), file.path(R2_TABLES, "t_country.tex"), useBytes = TRUE)
W <- fread(file.path(OUT2, "w5e5_comparison.csv")); W[, crop := CROP_LAB[crop]]
LW <- vapply(seq_len(nrow(W)), function(i) paste0(W$crop[i], " & ", W$grids[i], " & ", format(round(W$w5e5_mean[i]), big.mark = ","), " & ", format(round(W$miroc_factual_mean[i]), big.mark = ","), " & ",
                                                   sprintf("%+.1f", W$bias_pct[i]), " & ", sprintf("%.2f", W$r_grids[i]), " ", BS, BS, " ", BS, "hline"), "")
LW[length(LW)] <- paste0(LW[length(LW)], "%")
writeLines(enc2utf8(LW), file.path(R2_TABLES, "t_w5e5.tex"), useBytes = TRUE)
log2_msg("done")
