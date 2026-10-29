# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/57_plot_round_comparison_maps.R
# =============================================================================
# ROUND 1 vs ROUND 2 COMPARISON MAPS (2026-10-06 request: "where can I get the
# comparison map between round 1 and round 2"). Reads what
# 56_finalize_round2.R already computed - results_final/<Crop>_region_round1_vs_
# round2.csv - and draws, per crop, one PNG with 6 panels at province
# (admin-1) level:
#   1. WHICH ROUND IS FINAL: round 2 better / round 1 better (kept) / no
#      round-2 candidate (round 1 kept) - grey where there was no data
#   2-5. IMPROVEMENT from round 1 to round 2 in d, r, MAE and nRMSE, always
#      signed so GREEN = round 2 better and RED = round 2 worse (for MAE and
#      nRMSE that is the sign-flipped difference, since lower error is
#      better). Grey = province with no round-2 candidate, so nothing to
#      compare.
#   6. a small text box with the counts.
# Plus one all-crops figure of panel 1, for a one-look summary.
#
# Same look as 52_plot_regional_maps.R: EXACTLY 5 round-number bins per
# continuous panel (here symmetric around 0, the middle bin meaning "no real
# change"), the same lightened green-to-red scale, white province lines under
# thick dark country borders.
#
#   Rscript scripts/57_plot_round_comparison_maps.R <PKG_ROOT> [crops]
#           [--in-dir=results_final] [--out=<PKG_ROOT>/<in-dir>/maps] [--dpi=200]
#
#   PKG_ROOT   needs shp/westafrica.shp (province polygons) and
#              <in-dir>/<Crop>_region_round1_vs_round2.csv
# Output: <out>/<Crop>_round1_vs_round2.png and <out>/all_crops_final_round.png
# Runs anywhere sf/ggplot2/patchwork/RColorBrewer are installed (the cluster
# needs sf built; locally it just works).

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/57_plot_round_comparison_maps.R <PKG_ROOT> [crops] [--in-dir=results_final] [--out=<dir>] [--dpi=200]")
PKG_ROOT <- normalizePath(pos[1])
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
IN_DIR  <- getarg("in-dir", "results_final")
OUT_DIR <- getarg("out", file.path(PKG_ROOT, IN_DIR, "maps"))
DPI     <- as.integer(getarg("dpi", "200"))
dir.create(OUT_DIR, recursive = TRUE, showWarnings = FALSE)

suppressMessages({ library(sf); library(ggplot2); library(patchwork) })
sf::sf_use_s2(TRUE)
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)

adm2 <- sf::st_make_valid(sf::st_read(file.path(PKG_ROOT, "shp", "westafrica.shp"), quiet = TRUE))
dissolve_by <- function(x, field) {
  do.call(rbind, lapply(split(x, x[[field]]), function(z) {
    sf::st_sf(setNames(list(z[[field]][1]), field), geometry = sf::st_union(sf::st_geometry(z)))
  }))
}
country_borders <- dissolve_by(adm2, "COUNTRY")
unit_poly <- dissolve_by(adm2, "NAME_1")

lighten <- function(hex, amount = 0.35) { m <- grDevices::col2rgb(hex) / 255; l <- m + (1 - m) * amount; grDevices::rgb(l[1, ], l[2, ], l[3, ]) }
pal5 <- lighten(grDevices::colorRampPalette(RColorBrewer::brewer.pal(11, "RdYlGn"))(5))   # red (worse) -> green (better)
nice_step <- function(raw) { mag <- 10 ^ floor(log10(raw)); n <- raw / mag; (if (n <= 1) 1 else if (n <= 2) 2 else if (n <= 2.5) 2.5 else if (n <= 5) 5 else 10) * mag }
fmt <- function(x) format(signif(x, 3), trim = TRUE, scientific = FALSE)

# 5 symmetric bins around 0 sized from the data's own robust range: the
# middle bin [-0.5s, +0.5s] is "no real change".
sym_breaks <- function(v) {
  v <- v[is.finite(v)]
  if (!length(v) || all(v == 0)) return(c(-2.5, -1.5, -0.5, 0.5, 1.5, 2.5))
  lim <- stats::quantile(abs(v), 0.98, names = FALSE); if (!is.finite(lim) || lim == 0) lim <- max(abs(v))
  step <- nice_step(lim / 2.5)
  step * c(-2.5, -1.5, -0.5, 0.5, 1.5, 2.5)
}

base_theme <- function() theme_minimal(base_size = 11) +
  theme(axis.text = element_blank(), axis.ticks = element_blank(), panel.grid = element_blank(),
        plot.title = element_text(hjust = 0.5, size = 14, face = "bold"),
        legend.position = "bottom", legend.text = element_text(size = 13), legend.title = element_text(size = 14, face = "bold"),
        legend.key.size = unit(0.8, "cm"))
add_borders <- function(p) p + geom_sf(data = country_borders, fill = NA, color = "grey15", linewidth = 0.9) + coord_sf(expand = FALSE)

plot_delta <- function(us, col, title, legend_name) {
  v <- us[[col]]; brks <- sym_breaks(v)
  v2 <- pmax(brks[1], pmin(brks[6], v))                 # fold outliers into the extreme bins rather than dropping them
  labs5 <- sprintf("%s to %s", fmt(brks[-6]), fmt(brks[-1])); names(pal5) <- labs5
  us$.val <- cut(v2, breaks = brks, include.lowest = TRUE, labels = labs5)
  dummy <- sf::st_sf(.val = factor(labs5, levels = labs5), geometry = rep(sf::st_geometry(us)[1], 5))
  p <- ggplot() +
    geom_sf(data = dummy, aes(fill = .val), color = NA, alpha = 0, show.legend = TRUE) +   # keeps all 5 legend keys even if a bin is empty
    geom_sf(data = us, aes(fill = .val), color = "white", linewidth = 0.15) +
    scale_fill_manual(name = legend_name, values = pal5, drop = FALSE, na.value = "grey88", na.translate = FALSE,
                      guide = guide_legend(ncol = 2, byrow = TRUE, title.position = "top", override.aes = list(alpha = 1))) +
    labs(title = title) + base_theme()
  add_borders(p)
}

STATUS_COL <- c("Round 2 better" = lighten("#1a9850", 0.30), "Round 1 better (kept)" = lighten("#d73027", 0.40),
                "No round-2 candidate (round 1 kept)" = "grey85", "No data" = "grey60")
plot_status <- function(us, title) {
  us$status <- factor(us$status, levels = names(STATUS_COL))
  dummy <- sf::st_sf(status = factor(names(STATUS_COL), levels = names(STATUS_COL)), geometry = rep(sf::st_geometry(us)[1], length(STATUS_COL)))
  p <- ggplot() +
    geom_sf(data = dummy, aes(fill = status), color = NA, alpha = 0, show.legend = TRUE) +
    geom_sf(data = us, aes(fill = status), color = "white", linewidth = 0.15) +
    scale_fill_manual(name = "Final calibration", values = STATUS_COL, drop = FALSE,
                      guide = guide_legend(ncol = 1, title.position = "top", override.aes = list(alpha = 1))) +
    labs(title = title) + base_theme()
  add_borders(p)
}

status_all <- list()
for (crop in CROPS) {
  f <- file.path(PKG_ROOT, IN_DIR, sprintf("%s_region_round1_vs_round2.csv", crop))
  if (!file.exists(f)) { message(sprintf("%-12s no %s - run 56_finalize_round2.R first - skipping", crop, basename(f))); next }
  cmp <- utils::read.csv(f, stringsAsFactors = FALSE, encoding = "UTF-8")
  has2 <- is.finite(cmp$d_delta)
  cmp$status <- ifelse(!has2, "No round-2 candidate (round 1 kept)", ifelse(cmp$winner == "round2", "Round 2 better", "Round 1 better (kept)"))
  cmp$imp_d <- cmp$d_delta; cmp$imp_r <- cmp$r_delta
  cmp$imp_MAE <- -cmp$MAE_delta; cmp$imp_nRMSE <- -cmp$nRMSE_delta        # flipped: positive = lower error = better
  us <- merge(unit_poly, cmp[, c("region", "status", "imp_d", "imp_r", "imp_MAE", "imp_nRMSE")], by.x = "NAME_1", by.y = "region", all.x = TRUE)
  us$status[is.na(us$status)] <- "No data"
  n <- nrow(cmp); n2 <- sum(cmp$status == "Round 2 better"); n1 <- sum(cmp$status == "Round 1 better (kept)"); nn <- sum(!has2)
  message(sprintf("%-12s %d provinces: round 2 better %d | round 1 better %d | no round-2 candidate %d | %d of %d map polygons matched",
                  crop, n, n2, n1, nn, sum(us$status != "No data"), nrow(us)))
  status_all[[crop]] <- us

  txt <- sprintf("%s\n\nProvinces compared: %d\nRound 2 better: %d (%.0f%%)\nRound 1 better: %d\nNo round-2 candidate: %d\n\nMedian change where compared:\n  d      %+.3f\n  r      %+.3f\n  MAE    %+.1f\n  nRMSE  %+.3f\n\n(change shown as improvement:\n green = round 2 better,\n grey = no round-2 candidate)",
                 crop, sum(has2), n2, 100 * n2 / max(1, sum(has2)), n1, nn,
                 stats::median(cmp$imp_d, na.rm = TRUE), stats::median(cmp$imp_r, na.rm = TRUE),
                 stats::median(cmp$imp_MAE, na.rm = TRUE), stats::median(cmp$imp_nRMSE, na.rm = TRUE))
  p_txt <- ggplot() + annotate("text", x = 0, y = 1, label = txt, hjust = 0, vjust = 1, size = 5.2, lineheight = 1.05) +
    xlim(0, 1) + ylim(0, 1) + theme_void()
  panels <- list(plot_status(us, "Final calibration by province"),
                 plot_delta(us, "imp_d", "Change in d", "d: round 2 minus round 1"),
                 plot_delta(us, "imp_r", "Change in r", "r: round 2 minus round 1"),
                 plot_delta(us, "imp_MAE", "Change in MAE (kg/ha)", "MAE improvement (positive = lower error)"),
                 plot_delta(us, "imp_nRMSE", "Change in nRMSE", "nRMSE improvement (positive = lower error)"),
                 p_txt)
  fig <- patchwork::wrap_plots(panels, ncol = 3) +
    patchwork::plot_annotation(title = sprintf("%s: round 1 vs round 2", crop), theme = theme(plot.title = element_text(size = 20, face = "bold", hjust = 0.5)))
  out <- file.path(OUT_DIR, sprintf("%s_round1_vs_round2.png", crop))
  ggsave(out, fig, width = 21, height = 15, dpi = DPI, bg = "white")
  message("  -> ", out)
}

if (length(status_all)) {
  # one status map per crop; the first panel carries the single shared legend
  ps <- lapply(names(status_all), function(cr) plot_status(status_all[[cr]], cr))
  fig <- patchwork::wrap_plots(c(ps, list(guide_area())), ncol = 3) + patchwork::plot_layout(guides = "collect") +
    patchwork::plot_annotation(title = "Which calibration is final, by province",
                               theme = theme(plot.title = element_text(size = 20, face = "bold", hjust = 0.5))) &
    theme(legend.position = "right")
  out <- file.path(OUT_DIR, "all_crops_final_round.png")
  ggsave(out, fig, width = 20, height = 13, dpi = DPI, bg = "white")
  message("all crops -> ", out)
}
