# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_analysis/R2_06_yield_distribution.R
# =============================================================================
# R2_06_yield_distribution.R - distribution of seasonal yield in kg/ha, factual against counterfactual, recent period (1990-2018),
# pooled over the productive grids, 50 realizations and 29 seasons. Gaussian kernel smooth of the binned shares.
# Writes transfer/results_report2/yield_distribution_bins.csv and reports/Report 2/figures/R2_fig_distribution_yield.pdf. Run after R2_01.
#   Rscript R2_06_yield_distribution.R

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else getwd() })
source(file.path(.sd, "R2_00_config.R"))
suppressMessages({library(data.table); library(ggplot2)})
UPPER <- c(Maize = 5000, Rice = 4000, Sorghum = 3500, PearlMillet = 3500, Cassava = 50000)   # plotted range (kg/ha); larger yields go to the last bin
STEP  <- c(Maize = 25, Rice = 20, Sorghum = 20, PearlMillet = 20, Cassava = 250)             # bin width (kg/ha)
CLS   <- c(Maize = 100, Rice = 100, Sorghum = 100, PearlMillet = 100, Cassava = 1000)        # class width of the y axis (kg/ha)
out <- list()
for (cr in CROPS) {
  ids <- fread(file.path(OUT2, sprintf("%s_grid_stats.csv", cr)), select = c("GridID", "productive"))[productive == TRUE, GridID]
  rd <- function(sc) fread(file.path(DB_DIR, cr, sprintf("%s_grid_year_%s.csv", cr, sc)), select = c("GridID", "Yield", "year"))[GridID %in% ids & year %in% P_RECENT]
  br <- seq(0, UPPER[[cr]], by = STEP[[cr]])
  for (sc in c("historical", "hist-nat")) {
    v <- pmin(rd(sc)$Yield, UPPER[[cr]] - 1e-6)
    h <- tabulate(findInterval(v, br, rightmost.closed = TRUE), nbins = length(br) - 1)
    out[[paste(cr, sc)]] <- data.table(crop = cr, scenario = ifelse(sc == "historical", "factual", "counterfactual"), mid = br[-length(br)] + STEP[[cr]] / 2, count = h)
  }
  log2_msg("%-12s done", cr)
}
H <- rbindlist(out); H[, share := count / sum(count), by = .(crop, scenario)]
fwrite(H, file.path(OUT2, "yield_distribution_bins.csv"))
H[, crop := factor(CROP_LAB[crop], levels = CROP_LAB[CROPS])]
SM <- H[, { cr <- names(CROP_LAB)[match(crop[1], CROP_LAB)]
            d <- stats::density(mid, weights = share, bw = 3 * STEP[[cr]], from = 0, to = UPPER[[cr]], n = 400)
            .(x = d$x, y = d$y) }, by = .(crop, scenario)]
MED <- H[, .(med = mid[which(cumsum(share) >= 0.5)[1]]), by = .(crop, scenario)]
LAB <- c(factual = "Factual (historical)", counterfactual = "Counterfactual (hist-nat)")
p <- ggplot(SM, aes(x, y, colour = scenario)) + geom_line(linewidth = 0.7) +
  geom_vline(data = MED, aes(xintercept = med, colour = scenario), linetype = 2, linewidth = 0.4, show.legend = FALSE) +
  scale_colour_manual(values = c(factual = "#B2182B", counterfactual = "#2166AC"), labels = LAB, name = NULL) +
  scale_x_continuous(labels = function(v) format(v, big.mark = ",", trim = TRUE)) +
  facet_wrap(~crop, ncol = 3, scales = "free") +
  labs(x = "Seasonal yield (kg/ha), 1990 to 2018", y = "Density") + theme_bw(base_size = 8) +
  theme(legend.position = "bottom", strip.text = element_text(face = "bold"), panel.grid.minor = element_blank())
ggsave(file.path(R2_FIGS, "R2_fig_distribution_yield.pdf"), p, width = 6.8, height = 4.6, device = grDevices::pdf)
print(MED)
log2_msg("done")
