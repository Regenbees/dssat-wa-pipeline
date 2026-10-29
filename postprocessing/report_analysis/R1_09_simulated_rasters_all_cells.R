# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_analysis/R1_09_simulated_rasters_all_cells.R
# =============================================================================
# R1_09_simulated_rasters_all_cells.R - Results of Report 1: simulated mean yield for ALL grid cells of West Africa, irrespective
# of whether observations exist, with country names.
# Source: transfer/rasters/w5e5/w5e5/<Crop>/<Crop>_yield_mean.tif (long-term mean of the valid seasons of the final W5E5 run,
# kg/ha, 0.5 degree, EPSG:4326), i.e. the rasters delivered in the transfer folder.
# Output: figures/R1_fig_simulated_mean_all_cells.png (also copied to REPORT_FIGURES) and R1_simulated_mean_all_cells_summary.csv
#   (number of simulated cells, number of cells with and without reported yield, median, quartiles).
#
#   Rscript R1_09_simulated_rasters_all_cells.R

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else getwd() })
source(file.path(.sd, "R1_00_config.R"))
suppressMessages({library(terra); library(ggplot2); library(sf); library(patchwork)})
fdir <- file.path(OUT, "figures"); dir.create(fdir, recursive = TRUE, showWarnings = FALSE); dir.create(REPORT_FIGURES, recursive = TRUE, showWarnings = FALSE)
CROP_ORDER <- c("Maize", "Rice", "Sorghum", "PearlMillet", "Cassava")
CROP_LAB <- c(Maize = "Maize", Rice = "Rice", Sorghum = "Sorghum", PearlMillet = "Pearl millet", Cassava = "Cassava")
lk <- utils::read.csv(LOOKUP, stringsAsFactors = FALSE, encoding = "UTF-8")
sf::sf_use_s2(FALSE)
shp <- sf::st_read(SHP_COUNTRIES, quiet = TRUE)
by_c <- split(seq_len(nrow(shp)), shp$COUNTRY)
cty <- sf::st_sf(country = names(by_c), geometry = do.call(c, lapply(by_c, function(i) sf::st_union(sf::st_geometry(shp)[i]))), crs = sf::st_crs(shp))
lab <- suppressWarnings(sf::st_point_on_surface(cty)); xy <- sf::st_coordinates(lab); lab$x <- xy[, 1]; lab$y <- xy[, 2]
lab <- sf::st_drop_geometry(lab)
xlim <- range(lk$lon) + c(-0.5, 0.5); ylim <- range(lk$lat) + c(-0.5, 0.5)
lab <- lab[lab$x > xlim[1] & lab$x < xlim[2] & lab$y > ylim[1] & lab$y < ylim[2], ]
PAL <- c("#FFFFCC", "#D9F0A3", "#ADDD8E", "#78C679", "#31A354", "#006837", "#00441B")

# cells that have reported yield (matched cell-years from R1_02)
has_obs <- lapply(CROP_ORDER, function(cr) unique(utils::read.csv(file.path(OUT, "matched", sprintf("%s_cell_year.csv", cr)), stringsAsFactors = FALSE)$GridID))
names(has_obs) <- CROP_ORDER

plots <- list(); sm <- list()
for (cr in CROP_ORDER) {
  r <- terra::rast(file.path(PKG_ROOT, "transfer", "rasters", "w5e5", "w5e5", cr, sprintf("%s_yield_mean.tif", cr)))
  d <- terra::as.data.frame(r, xy = TRUE, na.rm = TRUE); names(d)[3] <- "v"; d <- d[is.finite(d$v) & d$v > 0, ]
  # GridID of each cell from the lookup (nearest 0.5 degree centre)
  d$GridID <- lk$GridID[match(paste(round(d$x, 2), round(d$y, 2)), paste(round(lk$lon, 2), round(lk$lat, 2)))]
  d$observed <- d$GridID %in% has_obs[[cr]]
  q <- stats::quantile(d$v, c(.5, .98), names = FALSE)
  br <- pretty(c(0, q[2]), n = 6); br <- br[br <= q[2] * 1.001]; br <- br[seq_len(min(length(br), 7))]
  labs <- c(paste0(format(br[-length(br)], big.mark = ",", trim = TRUE), "-", format(br[-1], big.mark = ",", trim = TRUE)), paste0("> ", format(br[length(br)], big.mark = ",", trim = TRUE)))
  d$cl <- cut(d$v, breaks = c(br, Inf), labels = labs, right = FALSE, include.lowest = TRUE)
  sm[[cr]] <- data.frame(crop = cr, cells_simulated = nrow(d), cells_with_reported_yield = sum(d$observed), cells_without_reported_yield = sum(!d$observed),
                         median_all = stats::median(d$v), q1_all = unname(stats::quantile(d$v, .25)), q3_all = unname(stats::quantile(d$v, .75)),
                         median_without_reported = stats::median(d$v[!d$observed]), stringsAsFactors = FALSE)
  plots[[cr]] <- ggplot() + geom_tile(data = d, aes(x, y, fill = cl), width = 0.5, height = 0.5) +
    geom_sf(data = cty, fill = NA, colour = "grey20", linewidth = 0.2) +
    geom_text(data = lab, aes(x, y, label = country), size = 1.55, colour = "grey10", fontface = "bold", check_overlap = TRUE) +
    scale_fill_manual(values = setNames(PAL[seq_along(labs)], labs), limits = labs, drop = FALSE, name = "kg/ha", guide = guide_legend(ncol = 3, byrow = TRUE)) +
    coord_sf(xlim = xlim, ylim = ylim, expand = FALSE) + labs(title = CROP_LAB[[cr]], x = NULL, y = NULL) + theme_void(base_size = 8) +
    theme(plot.title = element_text(face = "bold", size = 9.5, hjust = 0.02), legend.position = "bottom", legend.key.width = unit(0.45, "cm"), legend.key.height = unit(0.25, "cm"),
          legend.text = element_text(size = 6), legend.title = element_text(size = 6.5), panel.border = element_rect(colour = "grey60", fill = NA, linewidth = 0.3),
          plot.margin = margin(2, 2, 2, 2))
}
smt <- do.call(rbind, sm)
utils::write.csv(smt, file.path(OUT, "R1_simulated_mean_all_cells_summary.csv"), row.names = FALSE)
print(smt, row.names = FALSE)
fig <- wrap_plots(plots, ncol = 2)
out <- file.path(fdir, "R1_fig_simulated_mean_all_cells.png")
ggsave(out, fig, width = 6.8, height = 8.6, dpi = 300, device = ragg::agg_png)
file.copy(out, file.path(REPORT_FIGURES, basename(out)), overwrite = TRUE)
log_msg("done")
