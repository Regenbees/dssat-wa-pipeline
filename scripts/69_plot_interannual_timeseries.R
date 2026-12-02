# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/69_plot_interannual_timeseries.R
# =============================================================================
# INTERANNUAL TIME SERIES, observed vs simulated, with the best-correlated climate
# variable on a secondary axis (2026-10-06). Uses the matched province-year cells
# written by 67_obs_vs_sim_comparison.R (<Crop>_cells.csv): same cells for both series.
#
# For each crop and year:
#   observed anomaly   = mean over provinces of (detrended observed yield / province mean - 1)
#   simulated anomaly  = the same for the simulated yield
#   climate deviation  = mean over provinces of the detrended climate indicator minus its
#                        province mean, in natural units
# A year is drawn only when it has at least --min-prov provinces, because coverage grows
# from about 10 provinces in 1979 to about 100 in 2017 and the province mix changes.
# The climate variable on the secondary axis is the predictor of that crop with the
# highest mean of |r(observed, climate)| and |r(simulated, climate)| over the plotted years;
# all correlations are written to a table. The secondary axis is a linear rescaling that
# keeps the sign, so a negative correlation shows as opposite movement.
#
#   Rscript scripts/69_plot_interannual_timeseries.R [crops] [--cmp-dir=...] [--out=...] [--report-dir=...] [--min-prov=15]

suppressMessages({library(ggplot2); library(patchwork)})
args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
CMP <- getarg("cmp-dir", file.path(Sys.getenv("WA_PROJECT_DIR", ".."), "Outputs/climate/obs_vs_sim"))
OUT <- getarg("out", file.path(CMP, "timeseries"))
REP <- getarg("report-dir", file.path(Sys.getenv("WA_PROJECT_DIR", ".."), "report_obs_vs_sim"))
MIN_PROV <- as.integer(getarg("min-prov", "15"))
dir.create(OUT, recursive = TRUE, showWarnings = FALSE); dir.create(file.path(REP, "figures"), recursive = TRUE, showWarnings = FALSE); dir.create(file.path(REP, "tables"), recursive = TRUE, showWarnings = FALSE)
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum"); if (length(pos)) CROPS <- intersect(CROPS, strsplit(pos[1], ",")[[1]])
CN <- c(Maize = "Maize", Rice = "Rice", Cassava = "Cassava", PearlMillet = "Pearl millet", Sorghum = "Sorghum")
PRED <- list(Maize = c("rain_total", "max_dry_spell", "tmean", "hot_days"), Sorghum = c("rain_total", "max_dry_spell", "rain_first30", "tmean"),
             PearlMillet = c("rain_total", "max_dry_spell", "rain_first30", "tmean"), Rice = c("rain_total", "max_dry_spell", "tmean", "hot_days", "srad_mean"),
             Cassava = c("rain_total", "max_dry_spell", "tmean", "srad_mean"))
PLAB <- c(rain_total = "Seasonal rainfall deviation (mm)", max_dry_spell = "Longest dry spell deviation (days)", rain_first30 = "Rainfall deviation, first 30 days (mm)",
          tmean = "Mean temperature deviation (\u00b0C)", hot_days = "Days above 35 \u00b0C, deviation (days)", srad_mean = "Mean solar radiation deviation (MJ m-2 d-1)")
PNAME <- c(rain_total = "Seasonal rainfall", max_dry_spell = "Longest dry spell", rain_first30 = "Rainfall, first 30 days", tmean = "Mean temperature", hot_days = "Days above 35 C", srad_mean = "Mean solar radiation")
cols <- c(Observed = "#1b6ca8", Simulated = "#d95f02", Climate = "#4d4d4d")
th <- theme_bw(base_family = "sans", base_size = 10) + theme(panel.grid.minor = element_blank(), legend.position = "bottom", plot.title = element_text(face = "bold", size = 11), plot.subtitle = element_text(size = 9))

tabs <- list(); allc <- list(); plots <- list()
for (cr in CROPS) {
  f <- file.path(CMP, sprintf("%s_cells.csv", cr)); if (!file.exists(f)) { message(cr, ": no cells file"); next }
  d <- utils::read.csv(f, stringsAsFactors = FALSE); preds <- PRED[[cr]]
  d$ya <- d$yd / stats::ave(d$yd, d$province) - 1; d$sa <- d$sdt / stats::ave(d$sdt, d$province) - 1
  for (p in preds) d[[paste0("dev_", p)]] <- d[[paste0(p, "_d")]] - stats::ave(d[[paste0(p, "_d")]], d$province)
  yr <- stats::aggregate(d[, c("ya", "sa", paste0("dev_", preds))], by = list(Year = d$Year), FUN = mean)
  yr$n_prov <- as.vector(table(d$Year)[as.character(yr$Year)])
  yr <- yr[yr$n_prov >= MIN_PROV, ]
  cor_tab <- do.call(rbind, lapply(preds, function(p) data.frame(crop = cr, predictor = p, r_obs = stats::cor(yr$ya, yr[[paste0("dev_", p)]]), r_sim = stats::cor(yr$sa, yr[[paste0("dev_", p)]]), stringsAsFactors = FALSE)))
  cor_tab$score <- (abs(cor_tab$r_obs) + abs(cor_tab$r_sim)) / 2; allc[[cr]] <- cor_tab
  best <- cor_tab$predictor[which.max(cor_tab$score)]; bx <- yr[[paste0("dev_", best)]]
  k <- stats::sd(c(yr$ya, yr$sa)) / stats::sd(bx)
  pl <- rbind(data.frame(Year = yr$Year, series = "Observed yield anomaly", v = yr$ya), data.frame(Year = yr$Year, series = "Simulated yield anomaly", v = yr$sa), data.frame(Year = yr$Year, series = "Climate deviation (right axis)", v = bx * k))
  pl$series <- factor(pl$series, levels = c("Observed yield anomaly", "Simulated yield anomaly", "Climate deviation (right axis)"))
  r_os <- stats::cor(yr$ya, yr$sa); bt <- cor_tab[cor_tab$predictor == best, ]
  sub <- sprintf("Climate variable: %s. Correlation with climate: observed %.2f, simulated %.2f; observed with simulated %.2f. %d to %d provinces per year, %d to %d.",
                 tolower(PNAME[[best]]), bt$r_obs, bt$r_sim, r_os, min(yr$n_prov), max(yr$n_prov), min(yr$Year), max(yr$Year))
  g <- ggplot(pl, aes(Year, v, colour = series, linetype = series)) + geom_hline(yintercept = 0, colour = "grey75", linewidth = 0.3) +
    geom_line(linewidth = 0.7) + geom_point(size = 1.1) +
    scale_colour_manual(values = c("Observed yield anomaly" = cols[["Observed"]], "Simulated yield anomaly" = cols[["Simulated"]], "Climate deviation (right axis)" = cols[["Climate"]]), name = NULL) +
    scale_linetype_manual(values = c("Observed yield anomaly" = "solid", "Simulated yield anomaly" = "solid", "Climate deviation (right axis)" = "dashed"), name = NULL) +
    scale_y_continuous(name = "Yield anomaly relative to province mean", labels = scales::percent_format(accuracy = 1), sec.axis = sec_axis(~ . / k, name = PLAB[[best]])) +
    scale_x_continuous(breaks = seq(1980, 2015, 5)) + labs(title = CN[[cr]], subtitle = paste(strwrap(sub, 120), collapse = "\n"), x = NULL) + th
  plots[[cr]] <- g
  ggsave(file.path(OUT, sprintf("%s_timeseries.png", cr)), g, width = 9, height = 4, dpi = 300, bg = "white")
  write.csv(yr, file.path(OUT, sprintf("%s_yearly_means.csv", cr)), row.names = FALSE)
  tabs[[cr]] <- data.frame(crop = CN[[cr]], variable = PNAME[[best]], r_obs = bt$r_obs, r_sim = bt$r_sim, r_obs_sim = r_os, years = nrow(yr), prov_min = min(yr$n_prov), prov_max = max(yr$n_prov), stringsAsFactors = FALSE)
  cat(sprintf("%-12s climate variable %-18s r obs %+.2f sim %+.2f | obs-sim %+.2f | %d years (%d-%d), %d-%d provinces/yr\n", cr, best, bt$r_obs, bt$r_sim, r_os, nrow(yr), min(yr$Year), max(yr$Year), min(yr$n_prov), max(yr$n_prov)))
}
ct <- do.call(rbind, allc); rownames(ct) <- NULL; write.csv(ct, file.path(OUT, "timeseries_correlations_all_predictors.csv"), row.names = FALSE)
sm <- do.call(rbind, tabs); rownames(sm) <- NULL; write.csv(sm, file.path(OUT, "timeseries_selected.csv"), row.names = FALSE)
fig <- patchwork::wrap_plots(plots, ncol = 1) + patchwork::plot_layout(guides = "collect") & theme(legend.position = "bottom")
ggsave(file.path(OUT, "all_crops_timeseries.png"), fig, width = 9, height = 4 * length(plots), dpi = 200, bg = "white")
file.copy(file.path(OUT, sprintf("%s_timeseries.png", names(plots))), file.path(REP, "figures", sprintf("fig_ts_%s.png", names(plots))), overwrite = TRUE)

# plain gridded table for the report
f2 <- function(x) formatC(x, format = "f", digits = 2)
body <- apply(data.frame(sm$crop, sm$variable, f2(sm$r_obs), f2(sm$r_sim), f2(sm$r_obs_sim), sm$years, paste(sm$prov_min, "to", sm$prov_max)), 1, function(r) paste0(paste(r, collapse = " & "), " \\\\ \\hline"))
hdr <- paste0(paste0("\\textbf{", c("Crop", "Climate variable", "r observed", "r simulated", "r observed and simulated", "Years", "Provinces per year"), "}", collapse = " & "), " \\\\ \\hline")
writeLines(c("\\begin{tabular}{|l|l|r|r|r|r|r|}", "\\hline", hdr, body, "\\end{tabular}"), file.path(REP, "tables", "t_ts.tex"))
# all-predictor correlations for the appendix
ct$pred <- PNAME[ct$predictor]
body2 <- apply(data.frame(CN[ct$crop], ct$pred, f2(ct$r_obs), f2(ct$r_sim)), 1, function(r) paste0(paste(r, collapse = " & "), " \\\\ \\hline"))
writeLines(c("\\begin{tabular}{|l|l|r|r|}", "\\hline", paste0(paste0("\\textbf{", c("Crop", "Climate variable", "r observed", "r simulated"), "}", collapse = " & "), " \\\\ \\hline"), body2, "\\end{tabular}"), file.path(REP, "tables", "t_ts_all.tex"))
# number macros for the report text
cn <- function(x) gsub("[^A-Za-z]", "", x)
mm <- c("% generated by 69_plot_interannual_timeseries.R - do not edit")
for (i in seq_len(nrow(sm))) { k <- cn(names(CN)[match(sm$crop[i], CN)])
  mm <- c(mm, sprintf("\\newcommand{\\TsVar%s}{%s}", k, tolower(sm$variable[i])), sprintf("\\newcommand{\\TsRobs%s}{%s}", k, f2(sm$r_obs[i])), sprintf("\\newcommand{\\TsRsim%s}{%s}", k, f2(sm$r_sim[i])),
          sprintf("\\newcommand{\\TsRos%s}{%s}", k, f2(sm$r_obs_sim[i])), sprintf("\\newcommand{\\TsYears%s}{%d}", k, sm$years[i]), sprintf("\\newcommand{\\TsProvMin%s}{%d}", k, sm$prov_min[i]), sprintf("\\newcommand{\\TsProvMax%s}{%d}", k, sm$prov_max[i])) }
mm <- c(mm, sprintf("\\newcommand{\\TsMinProv}{%d}", MIN_PROV))
writeLines(mm, file.path(REP, "numbers_ts.tex"))
cat("figures ->", OUT, "\n")
