# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_analysis/R1_05_cell_metrics_maps.R
# =============================================================================
# R1_05_cell_metrics_maps.R - Supplementary figure of Report 1: grid-cell agreement between simulated and observed yield.
# For every crop and every 0.5 degree cell with >= MIN_YEARS matched years (matched cell-years from R1_02, actual yield),
#   d = Willmott index of agreement, r = Pearson correlation, nRMSE = 100 * RMSE / mean(obs) (percent).
# One figure with 15 maps: crops in rows (maize, rice, sorghum, pearl millet, cassava), metrics in columns (d, r, nRMSE).
# nRMSE is shown capped at NRMSE_CAP percent.
#
#   Rscript R1_05_cell_metrics_maps.R
# Output: transfer/results_report1/R1_cell_metrics.csv, R1_cell_metrics_summary.csv, figures/R1_fig_cell_metrics_maps.png
#   (also copied to REPORT_FIGURES).

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else getwd() })
source(file.path(.sd, "R1_00_config.R"))
suppressMessages({library(ggplot2); library(sf); library(patchwork)})
MIN_YEARS <- 8L; NRMSE_CAP <- 150
fdir <- file.path(OUT, "figures"); dir.create(fdir, recursive = TRUE, showWarnings = FALSE); dir.create(REPORT_FIGURES, recursive = TRUE, showWarnings = FALSE)
willmott <- function(p, o) 1 - sum((p - o)^2) / sum((abs(p - mean(o)) + abs(o - mean(o)))^2)
lk <- utils::read.csv(LOOKUP, stringsAsFactors = FALSE)
CROP_ORDER <- c("Maize", "Rice", "Sorghum", "PearlMillet", "Cassava")
CROP_LAB <- c(Maize = "Maize", Rice = "Rice", Sorghum = "Sorghum", PearlMillet = "Pearl millet", Cassava = "Cassava")

sf::sf_use_s2(FALSE)
shp <- sf::st_read(SHP_COUNTRIES, quiet = TRUE)
by_c <- split(seq_len(nrow(shp)), shp$COUNTRY)
cty <- do.call(c, lapply(by_c, function(i) sf::st_union(sf::st_geometry(shp)[i])))
cty <- sf::st_sf(country = names(by_c), geometry = cty, crs = sf::st_crs(shp))
xlim <- range(lk$lon) + c(-0.5, 0.5); ylim <- range(lk$lat) + c(-0.5, 0.5)

cells <- list()
for (cr in CROP_ORDER) {
  f <- file.path(OUT, "matched", sprintf("%s_cell_year.csv", cr)); if (!file.exists(f)) { log_msg("%s: run R1_02 first", cr); next }
  m <- utils::read.csv(f, stringsAsFactors = FALSE)
  g <- split(seq_len(nrow(m)), m$GridID)
  r <- lapply(names(g), function(id) { x <- m[g[[id]], ]; n <- nrow(x)
    if (n < MIN_YEARS || stats::sd(x$obs_actual) == 0 || stats::sd(x$sim_actual) == 0) return(NULL)
    data.frame(crop = cr, GridID = id, years = n, d = willmott(x$sim_actual, x$obs_actual), r = stats::cor(x$sim_actual, x$obs_actual),
               nrmse = 100 * sqrt(mean((x$sim_actual - x$obs_actual)^2)) / mean(x$obs_actual), stringsAsFactors = FALSE) })
  r <- do.call(rbind, r); r$lon <- lk$lon[match(r$GridID, lk$GridID)]; r$lat <- lk$lat[match(r$GridID, lk$GridID)]
  cells[[cr]] <- r
  log_msg("%-12s %4d cells with >= %d years: median d %.2f, r %.2f, nRMSE %.0f %%", cr, nrow(r), MIN_YEARS, stats::median(r$d), stats::median(r$r), stats::median(r$nrmse))
}
cm <- do.call(rbind, cells)
utils::write.csv(cm, file.path(OUT, "R1_cell_metrics.csv"), row.names = FALSE)
sm <- do.call(rbind, lapply(split(cm, cm$crop), function(x) data.frame(crop = x$crop[1], cells = nrow(x), min_years = MIN_YEARS, d_median = stats::median(x$d), r_median = stats::median(x$r),
                                                                      nrmse_median = stats::median(x$nrmse), r_positive_pct = 100 * mean(x$r > 0), d_above_half_pct = 100 * mean(x$d > 0.5))))
utils::write.csv(sm, file.path(OUT, "R1_cell_metrics_summary.csv"), row.names = FALSE)

# ---- country-wise grid-cell agreement and yield level (Table 4 of the main text)
# For each country and crop: number of cells with >= MIN_YEARS matched years, median d, r and nRMSE over those cells, and
# the mean and median of the observed and simulated actual yield over the matched cell-years of those cells.
BS <- "\\"
rows <- list()
for (cr in CROP_ORDER) {
  m <- utils::read.csv(file.path(OUT, "matched", sprintf("%s_cell_year.csv", cr)), stringsAsFactors = FALSE, encoding = "UTF-8")
  ok <- cells[[cr]]$GridID; m <- m[m$GridID %in% ok, ]
  cc <- cells[[cr]]; cc$country <- m$country[match(cc$GridID, m$GridID)]
  for (u in c(sort(unique(cc$country)), "West Africa")) {
    ci <- if (u == "West Africa") cc else cc[cc$country == u, ]
    mi <- if (u == "West Africa") m else m[m$country == u, ]
    rows[[length(rows) + 1L]] <- data.frame(crop = cr, country = u, cells = nrow(ci), years = nrow(mi), d_median = stats::median(ci$d), r_median = stats::median(ci$r),
      nrmse_median = stats::median(ci$nrmse), obs_mean = mean(mi$obs_actual), obs_median = stats::median(mi$obs_actual),
      sim_mean = mean(mi$sim_actual), sim_median = stats::median(mi$sim_actual), stringsAsFactors = FALSE)
  }
}
cw <- do.call(rbind, rows)
utils::write.csv(cw, file.path(OUT, "R1_cell_metrics_country.csv"), row.names = FALSE)
fmtn <- function(x) format(round(x), big.mark = ",", trim = TRUE)
units <- c(sort(setdiff(unique(cw$country), "West Africa")), "West Africa")
# two wide tables, one row per country, one column group per crop:
#   t_cell_agree.tex  per crop: n cells, median d, median r, median nRMSE (%)
#   t_cell_yield.tex  per crop: mean reported, mean simulated, median reported, median simulated (kg/ha)
write_wide <- function(file, cellfun) {
  L <- character(0)
  for (u in units) {
    cl <- unlist(lapply(CROP_ORDER, function(cr) {
      x <- cw[cw$crop == cr & cw$country == u, ]
      if (!nrow(x) || x$cells < 3) return(rep("--", 4))
      cellfun(x)
    }))
    if (u == "West Africa") cl <- paste0(BS, "textbf{", cl, "}")
    lab <- if (u == "West Africa") paste0(BS, "textbf{West Africa}") else u
    L <- c(L, paste0(lab, " & ", paste(cl, collapse = " & "), " ", BS, BS), paste0(BS, "hline"))
  }
  L[length(L)] <- paste0(L[length(L)], "%")
  writeLines(enc2utf8(L), file, useBytes = TRUE)
}
write_wide(file.path(REPORT_TABLES, "t_cell_agree.tex"), function(x) c(as.character(x$cells), sprintf("%.2f", x$d_median), sprintf("%.2f", x$r_median), sprintf("%.0f", x$nrmse_median)))
write_wide(file.path(REPORT_TABLES, "t_cell_yield.tex"), function(x) c(fmtn(x$obs_mean), fmtn(x$sim_mean), fmtn(x$obs_median), fmtn(x$sim_median)))

panel <- function(x, var, scale, title, ylab, show_title, show_y, show_legend = FALSE) {
  ggplot() +
    geom_tile(data = x, aes(lon, lat, fill = .data[[var]]), width = 0.5, height = 0.5) +
    geom_sf(data = cty, fill = NA, colour = "grey25", linewidth = 0.18) +
    scale + coord_sf(xlim = xlim, ylim = ylim, expand = FALSE) +
    labs(title = if (show_title) title else NULL, x = NULL, y = if (show_y) ylab else NULL) +
    theme_void(base_size = 8) +
    theme(plot.title = element_text(face = "bold", hjust = 0.5, size = 9), axis.title.y = element_text(angle = 90, face = "bold", size = 9, margin = margin(r = 3)),
          legend.position = if (show_legend) "bottom" else "none", legend.key.height = unit(0.3, "cm"), legend.key.width = unit(0.35, "cm"), legend.title = element_blank(), legend.text = element_text(size = 6.5),
          panel.border = element_rect(colour = "grey60", fill = NA, linewidth = 0.3))
}
# discrete classes (same classes in every panel of a column)
BR <- list(d = c(-Inf, 0.2, 0.4, 0.6, 0.8, Inf), r = c(-Inf, -0.5, -0.25, 0, 0.25, 0.5, Inf), nrmse = c(-Inf, 25, 50, 75, 100, 150, Inf))
LB <- list(d = c("< 0.2", "0.2-0.4", "0.4-0.6", "0.6-0.8", "> 0.8"),
           r = c("< -0.5", "-0.5 to -0.25", "-0.25 to 0", "0 to 0.25", "0.25 to 0.5", "> 0.5"),
           nrmse = c("< 25", "25-50", "50-75", "75-100", "100-150", "> 150"))
PAL <- list(d = c("#7F2704", "#E6550D", "#FDD0A2", "#9ECAE1", "#08519C"),
            r = c("#B2182B", "#EF8A62", "#FDDBC7", "#D1E5F0", "#67A9CF", "#2166AC"),
            nrmse = c("#FFFFCC", "#FED976", "#FEB24C", "#FD8D3C", "#E31A1C", "#800026"))
cols <- list()
for (j in 1:3) {
  var <- c("d", "r", "nrmse")[j]; ttl <- c("Index of agreement d", "Correlation r", "nRMSE (%)")[j]
  sc <- scale_fill_manual(values = setNames(PAL[[var]], LB[[var]]), limits = LB[[var]], drop = FALSE, na.translate = FALSE, name = NULL, guide = guide_legend(ncol = 2, byrow = TRUE))
  ps <- lapply(seq_along(CROP_ORDER), function(i) {
    x <- cells[[CROP_ORDER[i]]]; x[[var]] <- cut(x[[var]], breaks = BR[[var]], labels = LB[[var]], right = FALSE)
    panel(x, var, sc, ttl, CROP_LAB[[CROP_ORDER[i]]], i == 1, j == 1, show_legend = FALSE)
  })
  dummy <- ggplot(data.frame(lev = factor(LB[[var]], levels = LB[[var]]), x = 1, y = seq_along(LB[[var]])), aes(x, y, fill = lev)) + geom_tile() + sc +
    coord_cartesian(xlim = c(10, 11)) + theme_void() + theme(legend.position = "bottom", legend.key.width = unit(0.35, "cm"), legend.key.height = unit(0.3, "cm"), legend.text = element_text(size = 6.5))
  cols[[j]] <- patchwork::wrap_plots(c(ps, list(dummy), list(patchwork::guide_area())), ncol = 1, heights = c(1, 1, 1, 1, 1, 0.001, 0.36), guides = "collect")
}
fig <- cols[[1]] | cols[[2]] | cols[[3]]
out <- file.path(fdir, "R1_fig_cell_metrics_maps.png")
ggsave(out, fig, width = 6.6, height = 8.9, dpi = 300, device = ragg::agg_png)
file.copy(out, file.path(REPORT_FIGURES, basename(out)), overwrite = TRUE)
log_msg("done")
