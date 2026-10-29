# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_analysis/R2_07_country_distribution.R
# =============================================================================
# R2_07_country_distribution.R - distribution of seasonal yield (kg/ha) by country, factual against counterfactual, recent period (1990-2018),
# pooled over the productive grids of the country, 50 realizations and 29 seasons; Gaussian kernel density, one figure per crop.
# Countries with fewer than five productive grids are left out. Run after R2_01.
# Writes reports/Report 2/figures/R2_fig_distribution_country_<Crop>.pdf and transfer/results_report2/yield_distribution_country_summary.csv
#   Rscript R2_07_country_distribution.R [crop1,crop2]

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else getwd() })
source(file.path(.sd, "R2_00_config.R"))
suppressMessages({library(data.table); library(ggplot2)})
args <- commandArgs(trailingOnly = TRUE)
if (length(args)) CROPS <- intersect(CROPS, strsplit(args[1], ",")[[1]])
UPPER <- c(Maize = 5000, Rice = 4000, Sorghum = 3500, PearlMillet = 3500, Cassava = 50000)
STEP  <- c(Maize = 25, Rice = 20, Sorghum = 20, PearlMillet = 20, Cassava = 250)
lk <- fread(LOOKUP, encoding = "UTF-8")
LAB <- c(factual = "Factual (historical)", counterfactual = "Counterfactual (hist-nat)")
SUM <- list()
for (cr in CROPS) {
  ids <- fread(file.path(OUT2, sprintf("%s_grid_stats.csv", cr)), select = c("GridID", "productive"))[productive == TRUE, GridID]
  ctry <- lk$country[match(ids, lk$GridID)]
  keep <- names(which(table(ctry) >= 5))
  rd <- function(sc) { d <- fread(file.path(DB_DIR, cr, sprintf("%s_grid_year_%s.csv", cr, sc)), select = c("GridID", "Yield", "year"))[GridID %in% ids & year %in% P_RECENT]
                       d[, country := lk$country[match(GridID, lk$GridID)]][country %in% keep] }
  br <- seq(0, UPPER[[cr]], by = STEP[[cr]]); bins <- list()
  for (sc in c("historical", "hist-nat")) {
    d <- rd(sc)
    for (u in keep) {
      v <- pmin(d[country == u, Yield], UPPER[[cr]] - 1e-6)
      h <- tabulate(findInterval(v, br, rightmost.closed = TRUE), nbins = length(br) - 1)
      bins[[length(bins) + 1L]] <- data.table(country = u, scenario = ifelse(sc == "historical", "factual", "counterfactual"), mid = br[-length(br)] + STEP[[cr]] / 2, count = h)
    }
  }
  H <- rbindlist(bins); H[, share := count / sum(count), by = .(country, scenario)]
  SM <- H[, { d <- stats::density(mid, weights = share, bw = 3 * STEP[[cr]], from = 0, to = UPPER[[cr]], n = 300); .(x = d$x, y = d$y) }, by = .(country, scenario)]
  MED <- H[, .(med = mid[which(cumsum(share) >= 0.5)[1]]), by = .(country, scenario)]
  SUM[[cr]] <- dcast(MED, country ~ scenario, value.var = "med")[, crop := cr]
  p <- ggplot(SM, aes(x, y, colour = scenario)) + geom_line(linewidth = 0.55) +
    geom_vline(data = MED, aes(xintercept = med, colour = scenario), linetype = 2, linewidth = 0.35, show.legend = FALSE) +
    scale_colour_manual(values = c(factual = "#B2182B", counterfactual = "#2166AC"), labels = LAB, name = NULL) +
    scale_x_continuous(labels = function(v) format(v, big.mark = ",", trim = TRUE), n.breaks = 4) +
    facet_wrap(~country, ncol = 4, scales = "free") + labs(x = sprintf("%s seasonal yield (kg/ha), 1990 to 2018", CROP_LAB[[cr]]), y = "Density") +
    theme_bw(base_size = 7.5) + theme(legend.position = "bottom", strip.text = element_text(face = "bold", size = 7), panel.grid.minor = element_blank(),
                                      axis.text.y = element_text(size = 5.5))
  ggsave(file.path(R2_FIGS, sprintf("R2_fig_distribution_country_%s.pdf", cr)), p, width = 6.8, height = 7.2, device = grDevices::pdf)
  log2_msg("%-12s %d countries", cr, length(keep))
}
fwrite(rbindlist(SUM), file.path(OUT2, "yield_distribution_country_summary.csv"))
log2_msg("done")
