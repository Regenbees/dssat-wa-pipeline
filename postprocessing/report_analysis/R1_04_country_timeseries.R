# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_analysis/R1_04_country_timeseries.R
# =============================================================================
# R1_04_country_timeseries.R - Results 2 of Report 1: interannual variability of reported, FAOSTAT and simulated yield,
# aggregated to country level, one figure per crop.
#
# Series
#   Reported   mean over the matched grid cells (cells that have both a screened observation and a simulated yield in that
#              year, from R1_02) for each country and year; a country-year needs >= MIN_CELLS cells and a country series
#              >= MIN_YEARS years. "West Africa" is the mean over all matched cells of the year (cell-weighted), needing
#              >= MIN_CELLS_WA cells.
#   Simulated  the same matched cells, final simulation.
#   FAOSTAT    national yield (R1_06); West Africa = sum(production) / sum(area harvested) of the countries with data.
# Actual (not detrended) yields are shown. Metrics over the years that both series have, sim = simulated:
#   r = Pearson correlation; d = Willmott index of agreement; nRMSE = 100 * RMSE / mean(reference); PBIAS = 100 * sum(sim - ref) / sum(ref)
# computed twice: "Reported" (grid-level observations aggregated to the country) vs simulated, and FAOSTAT vs simulated.
# Figure: thin transparent line per country (reported in a red range, simulated in a blue range, FAOSTAT in a green range),
# thick line for the West Africa mean, and a small table inside the panel with r, d and nRMSE of the West Africa series
# for the two comparisons.
#
#   Rscript R1_04_country_timeseries.R
# Output: transfer/results_report1/R1_timeseries_metrics.csv (long, column `reference`), R1_timeseries_data.csv,
#   figures/R1_fig_timeseries_<Crop>.pdf (also copied to REPORT_FIGURES).

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else getwd() })
source(file.path(.sd, "R1_00_config.R"))
suppressMessages({library(ggplot2); library(grid); library(patchwork)})
MIN_CELLS <- 3L; MIN_YEARS <- 10L; MIN_CELLS_WA <- 20L
fdir <- file.path(OUT, "figures"); dir.create(fdir, recursive = TRUE, showWarnings = FALSE); dir.create(REPORT_FIGURES, recursive = TRUE, showWarnings = FALSE)

willmott <- function(p, o) 1 - sum((p - o)^2) / sum((abs(p - mean(o)) + abs(o - mean(o)))^2)
metrics <- function(d, crop, unit, reference) {     # d has columns Year, ref, sim
  d <- d[stats::complete.cases(d$ref, d$sim), ]; n <- nrow(d)
  if (n < MIN_YEARS) return(NULL)
  ct <- tryCatch(stats::cor.test(d$sim, d$ref), error = function(e) NULL)
  rdet <- stats::cor(stats::resid(stats::lm(d$sim ~ d$Year)), stats::resid(stats::lm(d$ref ~ d$Year)))   # r after removing a linear trend from both series
  data.frame(crop = crop, unit = unit, reference = reference, years = n, r = stats::cor(d$sim, d$ref), p = if (is.null(ct)) NA_real_ else ct$p.value, r_detrended = rdet,
             d = willmott(d$sim, d$ref), nrmse = 100 * sqrt(mean((d$sim - d$ref)^2)) / mean(d$ref), pbias = 100 * sum(d$sim - d$ref) / sum(d$ref),
             obs_mean = mean(d$ref), sim_mean = mean(d$sim), obs_cv = 100 * stats::sd(d$ref) / mean(d$ref), sim_cv = 100 * stats::sd(d$sim) / mean(d$sim), stringsAsFactors = FALSE)
}
CROP_LAB <- c(Maize = "Maize", Rice = "Rice", Sorghum = "Sorghum", PearlMillet = "Pearl millet", Cassava = "Cassava")
ramp <- function(cols, n) grDevices::colorRampPalette(cols)(max(n, 2))[seq_len(n)]
OBS_MEAN <- "#8B1A0E"; SIM_MEAN <- "#08306B"; FAO_MEAN <- "#1B6E2E"

fao <- utils::read.csv(file.path(OUT, "R1_faostat_country_yield.csv"), stringsAsFactors = FALSE, encoding = "UTF-8")

# small table drawn BELOW the plot (own grob, npc coordinates of its own area)
table_grob <- function(m_rep, m_fao, fs, m_x = NULL) {
  f <- function(x, k) if (is.null(x) || !nrow(x)) "--" else switch(k, r = sprintf("%.2f", x$r), d = sprintf("%.2f", x$d), n = sprintf("%.0f", x$nrmse))
  xb <- c(0.01, 0.17, 0.40, 0.64, 0.99); xm <- (xb[-1] + xb[-5]) / 2     # column borders and centres
  yb <- c(0.97, 0.52, 0.35, 0.18, 0.01); ym <- (yb[-1] + yb[-5]) / 2
  gp <- gpar(fontsize = fs, fontfamily = "Helvetica"); gp_b <- gpar(fontsize = fs, fontface = "bold", fontfamily = "Helvetica"); ln <- gpar(col = "grey40", lwd = 0.6)
  cols3 <- list(m_rep, m_fao, m_x)
  vals <- unlist(lapply(1:3, function(c) lapply(c("r", "d", "n"), function(k) textGrob(f(cols3[[c]], k), x = xm[c + 1], y = ym[match(k, c("r", "d", "n")) + 1], gp = gp))), recursive = FALSE)
  do.call(grobTree, c(list(
    rectGrob(x = xb[1], y = yb[5], width = xb[5] - xb[1], height = yb[1] - yb[5], just = c("left", "bottom"), gp = gpar(fill = NA, col = "grey40", lwd = 0.8)),
    segmentsGrob(xb[1], yb[2], xb[5], yb[2], gp = ln), segmentsGrob(xb[1], yb[3], xb[5], yb[3], gp = gpar(col = "grey75", lwd = 0.4)), segmentsGrob(xb[1], yb[4], xb[5], yb[4], gp = gpar(col = "grey75", lwd = 0.4)),
    segmentsGrob(xb[2], yb[5], xb[2], yb[1], gp = ln), segmentsGrob(xb[3], yb[5], xb[3], yb[1], gp = ln), segmentsGrob(xb[4], yb[5], xb[4], yb[1], gp = ln),
    textGrob("Reported vs Sim.", x = xm[2], y = 0.865, gp = gp_b), textGrob("(grid level)", x = xm[2], y = 0.665, gp = gp),
    textGrob("FAOSTAT vs Sim.", x = xm[3], y = 0.865, gp = gp_b), textGrob("(country level)", x = xm[3], y = 0.665, gp = gp),
    textGrob("Reported vs FAOSTAT", x = xm[4], y = 0.865, gp = gp_b), textGrob("(country level)", x = xm[4], y = 0.665, gp = gp),
    textGrob("r", x = xm[1], y = ym[2], gp = gp_b), textGrob("d", x = xm[1], y = ym[3], gp = gp_b), textGrob("nRMSE (%)", x = xm[1], y = ym[4], gp = gp_b)), vals))
}

allm <- list(); alld <- list()
for (cr in CROPS) {
  f <- file.path(OUT, "matched", sprintf("%s_cell_year.csv", cr)); if (!file.exists(f)) { log_msg("%s: run R1_02 first", cr); next }
  m <- utils::read.csv(f, stringsAsFactors = FALSE, encoding = "UTF-8")
  c1 <- stats::aggregate(cbind(obs = obs_actual, sim = sim_actual) ~ country + Year, data = m, FUN = mean)
  nc <- stats::aggregate(obs_actual ~ country + Year, data = m, FUN = length); names(nc)[3] <- "cells"; c1 <- merge(c1, nc, by = c("country", "Year"))
  c1 <- c1[c1$cells >= MIN_CELLS, ]
  ny <- table(c1$country); c1 <- c1[c1$country %in% names(ny)[ny >= MIN_YEARS], ]
  w <- stats::aggregate(cbind(obs = obs_actual, sim = sim_actual) ~ Year, data = m, FUN = mean)
  wn <- stats::aggregate(obs_actual ~ Year, data = m, FUN = length); names(wn)[2] <- "cells"; w <- merge(w, wn, by = "Year"); w <- w[w$cells >= MIN_CELLS_WA, ]
  w$country <- "West Africa"
  # FAOSTAT
  fc <- fao[fao$crop == cr, ]
  fa <- merge(fc[, c("country", "Year", "yield_kgha")], c1[, c("country", "Year", "sim")], by = c("country", "Year"))
  names(fa)[3] <- "fao"
  fw <- do.call(rbind, lapply(split(fc[is.finite(fc$area_ha) & is.finite(fc$production_t) & fc$area_ha > 0, ], fc$Year[is.finite(fc$area_ha) & is.finite(fc$production_t) & fc$area_ha > 0]),
                              function(x) data.frame(Year = x$Year[1], fao = 1000 * sum(x$production_t) / sum(x$area_ha), countries = nrow(x))))
  fw <- merge(fw, w[, c("Year", "sim")], by = "Year")
  d <- rbind(c1[, c("country", "Year", "obs", "sim", "cells")], w[, c("country", "Year", "obs", "sim", "cells")]); d$crop <- cr
  d <- merge(d, rbind(fa[, c("country", "Year", "fao")], data.frame(country = "West Africa", Year = fw$Year, fao = fw$fao)), by = c("country", "Year"), all.x = TRUE)
  alld[[cr]] <- d
  mm <- list()
  for (u in unique(d$country)) {
    x <- d[d$country == u, ]
    mm[[length(mm) + 1L]] <- metrics(data.frame(Year = x$Year, ref = x$obs, sim = x$sim), cr, u, "Reported")
    mm[[length(mm) + 1L]] <- metrics(data.frame(Year = x$Year, ref = x$fao, sim = x$sim), cr, u, "FAOSTAT")
    mm[[length(mm) + 1L]] <- metrics(data.frame(Year = x$Year, ref = x$fao, sim = x$obs), cr, u, "Reported vs FAOSTAT")   # FAOSTAT is the reference
  }
  allm[[cr]] <- do.call(rbind, mm)
  wm_r <- allm[[cr]][allm[[cr]]$unit == "West Africa" & allm[[cr]]$reference == "Reported", ]
  wm_f <- allm[[cr]][allm[[cr]]$unit == "West Africa" & allm[[cr]]$reference == "FAOSTAT", ]
  wm_x <- allm[[cr]][allm[[cr]]$unit == "West Africa" & allm[[cr]]$reference == "Reported vs FAOSTAT", ]
  log_msg("%-12s West Africa | reported: r %.2f d %.2f nRMSE %.0f %% | FAOSTAT: r %.2f d %.2f nRMSE %.0f %% (FAO mean %.0f, sim mean %.0f)", cr, wm_r$r, wm_r$d, wm_r$nrmse,
          wm_f$r, wm_f$d, wm_f$nrmse, wm_f$obs_mean, wm_f$sim_mean)

  # ------------------------------------------------------------ figure
  ctry <- sort(unique(c1$country)); k <- length(ctry)
  fcty <- sort(unique(fa$country)); kf <- length(fcty)
  long <- rbind(data.frame(c1[, c("country", "Year")], value = c1$obs, series = "Reported", stringsAsFactors = FALSE),
                data.frame(c1[, c("country", "Year")], value = c1$sim, series = "Simulated", stringsAsFactors = FALSE),
                data.frame(fc[fc$country %in% fcty, c("country", "Year")], value = fc$yield_kgha[fc$country %in% fcty], series = "FAOSTAT", stringsAsFactors = FALSE))
  long <- long[long$Year >= min(w$Year) & long$Year <= max(w$Year), ]
  long$key <- paste(long$series, long$country)
  cols <- c(setNames(ramp(c("#FDD0A2", "#E6550D", "#7F2704"), k), paste("Reported", ctry)), setNames(ramp(c("#C6DBEF", "#4292C6", "#08306B"), k), paste("Simulated", ctry)),
            setNames(ramp(c("#C7E9C0", "#41AB5D", "#00441B"), kf), paste("FAOSTAT", fcty)))
  wl <- rbind(data.frame(Year = w$Year, value = w$obs, key = "Reported"), data.frame(Year = w$Year, value = w$sim, key = "Simulated"),
              data.frame(Year = fw$Year, value = fw$fao, key = "FAOSTAT"))
  wl <- wl[wl$Year >= min(w$Year) & wl$Year <= max(w$Year), ]
  cols <- c(cols, c(Reported = OBS_MEAN, Simulated = SIM_MEAN, FAOSTAT = FAO_MEAN))
  ymax <- max(c(long$value, wl$value), na.rm = TRUE)
  yb <- pretty(c(0, ymax), n = 5); ytop <- max(yb)      # rounded axis range, from 0 to a round maximum
  p <- ggplot() +
    geom_line(data = long, aes(Year, value, group = key, colour = key), linewidth = 0.4, alpha = 0.38) +
    geom_line(data = wl, aes(Year, value, colour = key), linewidth = 1.5) +
    scale_colour_manual(values = cols, breaks = c("Reported", "Simulated", "FAOSTAT"), name = NULL) +
    scale_y_continuous(limits = c(0, ytop), breaks = yb, expand = expansion(0), labels = function(v) format(v, big.mark = ",", scientific = FALSE, trim = TRUE)) +
    scale_x_continuous(limits = c(1975, 2020), breaks = seq(1980, 2020, 10), expand = expansion(0)) +
    labs(x = "Harvest year", y = "Yield (kg/ha)", title = CROP_LAB[[cr]]) +
    theme_bw(base_size = 11) + theme(legend.position = "bottom", legend.key.width = unit(1.1, "cm"), legend.text = element_text(size = 10), panel.grid.minor = element_blank(),
                                     plot.title = element_text(face = "bold", size = 12.5), axis.text = element_text(size = 9.5), axis.title = element_text(size = 10.5),
                                     legend.margin = margin(t = -4))
  tb <- patchwork::wrap_elements(full = table_grob(wm_r, wm_f, 7.5, wm_x))
  fig <- p / tb + patchwork::plot_layout(heights = c(1, 0.42))
  out <- file.path(fdir, sprintf("R1_fig_timeseries_%s.pdf", cr))
  ggsave(out, fig, width = 4.2, height = 3.9, device = grDevices::pdf)
  file.copy(out, file.path(REPORT_FIGURES, basename(out)), overwrite = TRUE)
}
utils::write.csv(do.call(rbind, allm), file.path(OUT, "R1_timeseries_metrics.csv"), row.names = FALSE)
utils::write.csv(do.call(rbind, alld), file.path(OUT, "R1_timeseries_data.csv"), row.names = FALSE)

# ---- LaTeX table of country-level agreement (supplementary Table S2): countries in rows, crops in columns
mt <- do.call(rbind, allm)
CROP_ORDER <- c("Maize", "Rice", "Sorghum", "PearlMillet", "Cassava")
cellf <- function(r, ref) { x <- mt[mt$crop == r$crop & mt$unit == r$unit & mt$reference == ref, ]; if (!nrow(x)) "--" else sprintf("%.2f/%.2f/%.0f", x$r, x$d, x$nrmse) }
units <- c(sort(setdiff(unique(mt$unit), "West Africa")), "West Africa")
L <- character(0)
for (u in units) {
  cells <- vapply(CROP_ORDER, function(cr) {
    rr <- data.frame(crop = cr, unit = u)
    sprintf("\\begin{tabular}[c]{@{}c@{}}\\textcolor{repcol}{%s}\\\\\\textcolor{faocol}{%s}\\\\\\textcolor{xcol}{%s}\\end{tabular}", cellf(rr, "Reported"), cellf(rr, "FAOSTAT"), cellf(rr, "Reported vs FAOSTAT"))
  }, "")
  L <- c(L, sprintf("%s & %s \\\\", gsub("&", "\\\\&", u), paste(cells, collapse = " & ")), "\\hline")
}
L[length(L)] <- paste0(L[length(L)], "%")
writeLines(enc2utf8(L), file.path(REPORT_TABLES, "t_country_metrics.tex"), useBytes = TRUE)
log_msg("done")
