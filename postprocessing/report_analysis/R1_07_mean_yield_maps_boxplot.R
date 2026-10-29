# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_analysis/R1_07_mean_yield_maps_boxplot.R
# =============================================================================
# R1_07_mean_yield_maps_boxplot.R - Results of Report 1: spatial distribution of the mean observed (reported) and simulated
# yield of each crop, and box plots of the cell-mean yields.
#
# Cells: grid cells with >= MIN_YEARS matched years (matched cell-years from R1_02, actual yield). The cell value is the mean over
# its matched years, so the observed and simulated maps rest on the same years in every cell.
# Maps: one row per crop; columns reported mean, simulated mean (same classes within a row) and the relative difference
# (simulated minus reported, % of reported). Discrete classes.
# Box plot: one panel per crop, reported and simulated cell means side by side (box = quartiles, bar = median, diamond = mean).
#
#   Rscript R1_07_mean_yield_maps_boxplot.R
# Output: transfer/results_report1/R1_cell_mean_yield.csv, R1_mean_yield_summary.csv,
#   figures/R1_fig_mean_yield_maps.png, figures/R1_fig_mean_yield_boxplot.pdf (also copied to REPORT_FIGURES).

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else getwd() })
source(file.path(.sd, "R1_00_config.R"))
suppressMessages({library(ggplot2); library(sf); library(patchwork)})
MIN_YEARS <- 8L
fdir <- file.path(OUT, "figures"); dir.create(fdir, recursive = TRUE, showWarnings = FALSE); dir.create(REPORT_FIGURES, recursive = TRUE, showWarnings = FALSE)
CROP_ORDER <- c("Maize", "Rice", "Sorghum", "PearlMillet", "Cassava")
CROP_LAB <- c(Maize = "Maize", Rice = "Rice", Sorghum = "Sorghum", PearlMillet = "Pearl millet", Cassava = "Cassava")
lk <- utils::read.csv(LOOKUP, stringsAsFactors = FALSE, encoding = "UTF-8")

sf::sf_use_s2(FALSE)
shp <- sf::st_read(SHP_COUNTRIES, quiet = TRUE)
by_c <- split(seq_len(nrow(shp)), shp$COUNTRY)
cty <- sf::st_sf(country = names(by_c), geometry = do.call(c, lapply(by_c, function(i) sf::st_union(sf::st_geometry(shp)[i]))), crs = sf::st_crs(shp))
xlim <- range(lk$lon) + c(-0.5, 0.5); ylim <- range(lk$lat) + c(-0.5, 0.5)

cells <- list()
for (cr in CROP_ORDER) {
  m <- utils::read.csv(file.path(OUT, "matched", sprintf("%s_cell_year.csv", cr)), stringsAsFactors = FALSE, encoding = "UTF-8")
  a <- stats::aggregate(cbind(obs = obs_actual, sim = sim_actual) ~ GridID, data = m, FUN = mean)
  n <- stats::aggregate(obs_actual ~ GridID, data = m, FUN = length); names(n)[2] <- "years"
  a <- merge(a, n, by = "GridID"); a <- a[a$years >= MIN_YEARS, ]
  a$crop <- cr; a$lon <- lk$lon[match(a$GridID, lk$GridID)]; a$lat <- lk$lat[match(a$GridID, lk$GridID)]; a$country <- lk$country[match(a$GridID, lk$GridID)]
  a$diff_pct <- 100 * (a$sim - a$obs) / a$obs
  cells[[cr]] <- a
}
cm <- do.call(rbind, cells)
utils::write.csv(cm, file.path(OUT, "R1_cell_mean_yield.csv"), row.names = FALSE)
sm <- do.call(rbind, lapply(split(cm, factor(cm$crop, CROP_ORDER)), function(x) data.frame(crop = x$crop[1], cells = nrow(x),
  obs_mean = mean(x$obs), obs_median = stats::median(x$obs), obs_q1 = unname(stats::quantile(x$obs, .25)), obs_q3 = unname(stats::quantile(x$obs, .75)),
  sim_mean = mean(x$sim), sim_median = stats::median(x$sim), sim_q1 = unname(stats::quantile(x$sim, .25)), sim_q3 = unname(stats::quantile(x$sim, .75)),
  diff_median_pct = stats::median(x$diff_pct), share_within_25pct = 100 * mean(abs(x$diff_pct) <= 25), r_cells = stats::cor(x$obs, x$sim), stringsAsFactors = FALSE)))
utils::write.csv(sm, file.path(OUT, "R1_mean_yield_summary.csv"), row.names = FALSE)
print(sm[, c("crop", "cells", "obs_median", "sim_median", "diff_median_pct", "share_within_25pct", "r_cells")], row.names = FALSE)

# ---------------------------------------------------------------- maps
PAL_Y <- c("#FFFFCC", "#D9F0A3", "#ADDD8E", "#78C679", "#31A354", "#006837", "#00441B")
BR_D <- c(-Inf, -75, -50, -25, -10, 10, 25, 50, 100, Inf)
LB_D <- c("< -75", "-75 to -50", "-50 to -25", "-25 to -10", "-10 to 10", "10 to 25", "25 to 50", "50 to 100", "> 100")
PAL_D <- c("#67001F", "#B2182B", "#D6604D", "#F4A582", "#F7F7F7", "#92C5DE", "#4393C3", "#2166AC", "#053061")
panel <- function(x, var, scale, title, ylab, show_title, show_y) {
  ggplot() + geom_tile(data = x, aes(lon, lat, fill = .data[[var]]), width = 0.5, height = 0.5) +
    geom_sf(data = cty, fill = NA, colour = "grey25", linewidth = 0.15) + scale + coord_sf(xlim = xlim, ylim = ylim, expand = FALSE) +
    labs(title = if (show_title) title else NULL, x = NULL, y = if (show_y) ylab else NULL) + theme_void(base_size = 8) +
    theme(plot.title = element_text(face = "bold", hjust = 0.5, size = 8.5), axis.title.y = element_text(angle = 90, face = "bold", size = 8.5, margin = margin(r = 3)),
          legend.position = "none", panel.border = element_rect(colour = "grey60", fill = NA, linewidth = 0.3), plot.margin = margin(1, 1, 1, 1))
}
legend_panel <- function(levels, pal) {
  ggplot(data.frame(lev = factor(levels, levels = levels), x = 1, y = seq_along(levels)), aes(x, y, fill = lev)) + geom_tile() +
    scale_fill_manual(values = setNames(pal, levels), drop = FALSE, name = NULL) + coord_cartesian(xlim = c(10, 11)) + theme_void() +
    theme(legend.position = "left", legend.key.width = unit(0.3, "cm"), legend.key.height = unit(0.3, "cm"), legend.text = element_text(size = 6.5), plot.margin = margin(0, 0, 0, 0))
}
rows <- list()
for (k in seq_along(CROP_ORDER)) {
  cr <- CROP_ORDER[k]; x <- cells[[cr]]
  top <- stats::quantile(c(x$obs, x$sim), 0.98, names = FALSE)
  br <- pretty(c(0, top), n = 6); br <- br[br <= top * 1.001]; if (length(br) < 4) br <- pretty(c(0, top), n = 8)
  br <- br[seq_len(min(length(br), 7))]
  lab <- c(paste0(br[-length(br)], "-", br[-1]), paste0("> ", br[length(br)])); lab <- c(lab)
  lab <- sub("^([0-9]+)-", "\\1-", lab)
  x$obs_c <- cut(x$obs, breaks = c(br, Inf), labels = lab, right = FALSE, include.lowest = TRUE)
  x$sim_c <- cut(x$sim, breaks = c(br, Inf), labels = lab, right = FALSE, include.lowest = TRUE)
  x$dif_c <- cut(x$diff_pct, breaks = BR_D, labels = LB_D, right = FALSE)
  pal <- PAL_Y[seq_len(length(lab))]
  scY <- scale_fill_manual(values = setNames(pal, lab), limits = lab, drop = FALSE, na.translate = FALSE, name = NULL)
  scD <- scale_fill_manual(values = setNames(PAL_D, LB_D), limits = LB_D, drop = FALSE, na.translate = FALSE, name = NULL)
  p1 <- panel(x, "obs_c", scY, "Reported (kg/ha)", CROP_LAB[[cr]], k == 1, TRUE)
  p2 <- panel(x, "sim_c", scY, "Simulated (kg/ha)", CROP_LAB[[cr]], k == 1, FALSE)
  p3 <- panel(x, "dif_c", scD, "Sim. minus rep. (%)", CROP_LAB[[cr]], k == 1, FALSE)
  rows[[k]] <- (p1 | p2 | legend_panel(lab, pal) | p3 | legend_panel(LB_D, PAL_D)) + plot_layout(widths = c(1, 1, 0.5, 1, 0.5))
}
fig <- wrap_plots(rows, ncol = 1)
out <- file.path(fdir, "R1_fig_mean_yield_maps.png")
ggsave(out, fig, width = 6.8, height = 7.3, dpi = 300, device = ragg::agg_png)
file.copy(out, file.path(REPORT_FIGURES, basename(out)), overwrite = TRUE)

# ---------------------------------------------------------------- box plots
long <- rbind(data.frame(crop = cm$crop, series = "Reported", value = cm$obs), data.frame(crop = cm$crop, series = "Simulated", value = cm$sim))
long$crop <- factor(CROP_LAB[long$crop], levels = CROP_LAB[CROP_ORDER]); long$series <- factor(long$series, levels = c("Reported", "Simulated"))
bp <- ggplot(long, aes(series, value, fill = series)) +
  geom_boxplot(width = 0.62, outlier.size = 0.35, outlier.alpha = 0.35, linewidth = 0.35) +
  stat_summary(fun = mean, geom = "point", shape = 23, size = 1.8, fill = "white", colour = "black", stroke = 0.4) +
  scale_fill_manual(values = c(Reported = "#B2182B", Simulated = "#2166AC"), name = NULL) +
  facet_wrap(~crop, nrow = 1, scales = "free_y") +
  scale_y_continuous(labels = function(v) format(v, big.mark = ",", scientific = FALSE, trim = TRUE)) +
  labs(x = NULL, y = "Mean yield per grid (kg/ha)") + theme_bw(base_size = 8.5) +
  theme(legend.position = "bottom", strip.text = element_text(face = "bold"), panel.grid.minor = element_blank(), axis.text.x = element_blank(), axis.ticks.x = element_blank())
out2 <- file.path(fdir, "R1_fig_mean_yield_boxplot.pdf")
ggsave(out2, bp, width = 6.8, height = 3.0, device = grDevices::pdf)
file.copy(out2, file.path(REPORT_FIGURES, basename(out2)), overwrite = TRUE)
log_msg("done")
