# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/52_plot_regional_maps.R
# =============================================================================
# VALIDATION MAPS, region OR country level (2026-08-25, generalized same day
# to add a --level=country mode per request): for each crop, a 6-panel
# figure (2026-08-26: added 2 grid-scale yield panels, was 4) showing the
# TOP-1 iteration's per-unit r, d, MAE, nRMSE as a choropleth, with COUNTRY
# borders drawn THICK (black) always, and (region level only) admin-1
# borders drawn thin (white); plus two GRID-SCALE panels (long-term average
# observed and simulated yield) that are always bordered by COUNTRY (never
# region) with the raw 0.5-degree grid cells outlined in white - "grid
# scale" literally, not aggregated to any admin unit.
#
# Boundary data: shp/westafrica.shp (admin-2 polygons; COUNTRY and NAME_1
# fields match grid_admin_lookup.csv's country_shp/region EXACTLY, confirmed
# directly - no name crosswalk needed) and shp/westafrica_grid.shp (2359
# 0.5-degree grid-cell polygons, field GridID, for the 2 grid-scale panels).
#
# Metric data: <Crop>_<level>_validation_top10.csv (from
# 51_regional_validation_report.R run with the SAME --level), rank==1 rows
# only (the single best run per unit) - read directly from PKG_ROOT/results/,
# same place 51_regional_validation_report.R already wrote it.
#
# Grid-scale yield data: ALWAYS keyed off <Crop>_region_validation_top10.csv
# (region, not whatever --level this script itself was run with) since
# region is the actual calibration unit round-1 optimises against. For each
# region's rank==1 run_id, its per-grid long-term average sim/obs yield
# (sim_mean/obs_mean columns) comes from results/<Crop>/grid/<run_id>.csv,
# written by score_iteration() (hpc/hpc_common.R) for every iteration - one
# small read per DISTINCT winning run_id (usually << total regions, since
# some run_ids win more than one region), not one per grid.
#
# Runs ON THE CLUSTER (2026-08-25: user's choice, rather than pulling the
# CSVs back and running locally) - the admin boundary shapefile is bundled
# into the deployed package by 42_build_hpc_package.R (shp/westafrica.shp,
# ~25MB) specifically so this can run there. Requires sf/ggplot2/patchwork
# to be installed in the cluster's R - if any are missing, install once with
# install.packages(c("sf","ggplot2","patchwork")) under the same R_MODULE
# used everywhere else (matches how terra was installed for
# hpc_rasterize_best.R - see the README's cluster setup steps).
# Copy the resulting PNGs back afterwards, e.g.:
#   scp ponraj@hpc.pik-potsdam.de:'/p/tmp/ponraj/dssat_wa/results/maps/*.png' <local_dir>/
#
#   Rscript scripts/52_plot_regional_maps.R <PKG_ROOT> [crops] [--level=region|country] [--out=results/maps] [--results-dir=results]

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/52_plot_regional_maps.R <PKG_ROOT> [crops] [--level=region|country] [--out=results/maps] [--results-dir=results]")
PKG_ROOT <- normalizePath(pos[1])
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL
# --results-dir (2026-08-28 request): read round-2's results2/ instead of
# round-1's results/ - same convention as 51_regional_validation_report.R
# and hpc_common.R's own RESULTS_DIR env var. --out still defaults relative
# to RESULTS_DIR too, so round-1 and round-2 maps land in separate folders
# without needing to type --out= every time.
rd_arg <- grep("^--results-dir=", args, value = TRUE)
RESULTS_DIR <- if (length(rd_arg)) sub("^--results-dir=", "", rd_arg[1]) else "results"
out_arg <- grep("^--out=", args, value = TRUE)
OUT_DIR <- if (length(out_arg)) sub("^--out=", "", out_arg[1]) else file.path(PKG_ROOT, RESULTS_DIR, "maps")
dir.create(OUT_DIR, recursive = TRUE, showWarnings = FALSE)
level_arg <- grep("^--level=", args, value = TRUE)
LEVEL <- if (length(level_arg)) sub("^--level=", "", level_arg[1]) else "region"
if (!LEVEL %in% c("region", "country")) stop("--level must be 'region' or 'country', got: ", LEVEL)
SHP_FIELD <- if (LEVEL == "region") "NAME_1" else "COUNTRY"

suppressMessages({ library(sf); library(ggplot2); library(patchwork) })
sf::sf_use_s2(TRUE)

CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)

# ---- boundaries (loaded once, reused for every crop) -----------------------
adm2 <- sf::st_make_valid(sf::st_read(file.path(PKG_ROOT, "shp", "westafrica.shp"), quiet = TRUE))

# dissolve admin-2 up to country / region (admin-1) - base sf, no dplyr
# dependency (matches this project's minimal-dependency convention).
dissolve_by <- function(x, field) {
  do.call(rbind, lapply(split(x, x[[field]]), function(z) {
    g <- sf::st_union(sf::st_geometry(z))
    sf::st_sf(setNames(list(z[[field]][1]), field), geometry = g)
  }))
}
country_borders <- dissolve_by(adm2, "COUNTRY")
# the choropleth fill polygon - country level needs no separate dissolve
# (country_borders already IS the country-level polygon); region level
# dissolves to admin-1 (NAME_1) as before.
unit_poly <- if (LEVEL == "region") dissolve_by(adm2, "NAME_1") else country_borders

# raw 0.5-degree grid cells, for the 2 grid-scale yield panels only (always
# country-bordered, never dissolved to region - "grid scale" means grid
# scale regardless of the --level this script was invoked with).
grid_poly <- sf::st_read(file.path(PKG_ROOT, "shp", "westafrica_grid.shp"), quiet = TRUE)

# ---- metric panels -----------------------------------------------------
# lower-is-better metrics get the color scale REVERSED so "brighter/more
# favourable colour = better model performance" is consistent across all
# four panels, not just the ones where higher is better. EXPLICIT, ROUND-
# NUMBER bin edges (2026-08-25 request - "0 to 0.1 one category" etc), and
# EXACTLY 5 of them (2026-08-26 request: "for all maps, keep only 5
# ranges") rather than an automatic break algorithm, which doesn't
# reliably land on clean round numbers: r/d are naturally 0-1, so
# 0.2-wide bins. MAE and nRMSE's real ranges vary a lot by crop, so their
# breaks are computed per-crop at plot time (see breaks = NULL below)
# via nice_breaks_n(), a 5-bin "nice round number" break picker.
METRICS <- list(
  # 2026-08-26 request: NSE dropped, nRMSE added - matches the same swap in
  # COMPOSITE_WEIGHTS (hpc/hpc_ranking.R), so the maps show exactly the 4
  # metrics the ranking itself is now based on.
  r     = list(label = "r", reverse = FALSE, clip = NULL, breaks = seq(0, 1, by = 0.2)),
  d     = list(label = "d", reverse = FALSE, clip = NULL, breaks = seq(0, 1, by = 0.2)),
  MAE   = list(label = "MAE (kg/ha)", reverse = TRUE, clip = NULL, breaks = NULL),
  # nRMSE (%) - real range varies a lot by crop/region, same per-crop
  # nice_breaks_n() treatment as MAE rather than a fixed span.
  nRMSE = list(label = "nRMSE (%)", reverse = TRUE, clip = NULL, breaks = NULL)
)
# the 2 grid-scale yield panels (2026-08-26 addition) - higher yield reads
# as more favourable (greener), same "reverse" convention as the metrics
# above. UNLIKE MAE, obs_mean/sim_mean deliberately do NOT get independent
# per-column breaks - the main loop below computes ONE shared set of breaks
# from the COMBINED obs+sim range so both panels use the exact same
# classification (2026-08-26 request: "same legend for yields... one common
# legend"), which is also what lets patchwork merge their two legends into
# a single shared one (see plot_layout(guides="collect") in the main loop).
YIELD_METRICS <- list(
  obs_mean = list(label = "Observed yield (kg/ha)", legend_name = "Yield (kg/ha)", reverse = FALSE, clip = NULL, breaks = NULL),
  sim_mean = list(label = "Simulated yield (kg/ha)", legend_name = "Yield (kg/ha)", reverse = FALSE, clip = NULL, breaks = NULL)
)

# 2026-08-26 request: a LIGHTER green-to-red scale (green = good, red = not
# good) instead of the earlier blue-based one - RColorBrewer's "RdYlGn"
# diverging palette runs red (low) -> yellow -> green (high); "reverse"
# flips that for lower-is-better metrics (MAE) so red always means "worse"
# regardless of the metric's own direction. lighten() blends each colour
# toward white by a fixed fraction for the "lighter version" request, using
# only grDevices (already a base package) rather than adding a dependency
# just for colour-space manipulation.
lighten <- function(hex, amount = 0.35) {
  m <- grDevices::col2rgb(hex) / 255
  l <- m + (1 - m) * amount
  grDevices::rgb(l[1, ], l[2, ], l[3, ])
}
pal_colors <- function(n, reverse) {
  base <- RColorBrewer::brewer.pal(11, "RdYlGn")
  if (reverse) base <- rev(base)
  lighten(grDevices::colorRampPalette(base)(n))
}

# 5-bin, round-number breaks computed from THIS crop's OWN actual data
# range (2026-08-26 request: MAE and yield should classify into 5
# categories, not 9-10, and the top edge should reflect this crop's real
# max rather than stretching further than the data needs). pretty()'s own
# step-choosing can round the top edge up well past the actual max when
# the range doesn't divide evenly (e.g. a crop whose real max is ~9,000
# kg/ha landing on a 0-18,000 axis) - this picks a "nice" step size (a
# standard 1/2/2.5/5/10 x10^k algorithm) sized for ~5 bins, then anchors
# directly to the data's own floor/ceiling instead of pretty()'s heuristic.
nice_step <- function(raw) {
  mag <- 10 ^ floor(log10(raw))
  norm <- raw / mag
  step <- if (norm <= 1) 1 else if (norm <= 2) 2 else if (norm <= 2.5) 2.5 else if (norm <= 5) 5 else 10
  step * mag
}
nice_breaks_n <- function(rng, n_bins = 5) {
  step <- nice_step(diff(rng) / n_bins)
  lo <- floor(rng[1] / step) * step
  hi <- lo + step * n_bins
  while (hi < rng[2]) hi <- hi + step
  seq(lo, hi, by = step)
}

# 2026-08-26 request: "one outlier at ~60k makes classes not even in the
# data" - a single extreme grid/region value (a genuine calibration
# mismatch, not something flag_outliers() would catch, since that operates
# on per-grid-year sim/obs BEFORE this long-term average is computed, not
# on the resulting means themselves) was dragging range(v) far past where
# the bulk of the data actually sits. Since nice_breaks_n()'s own while()
# loop extends hi to cover the TRUE max no matter how far that is, an
# untrimmed range doesn't just misplace the top bin - it silently produces
# far more than n_bins bins. Trimming to the 2nd-98th percentile before
# picking breaks keeps the classification anchored to where the data
# actually lives; the outlier itself still renders (see the v-clamp in
# plot_choropleth below), just folded into the extreme bin instead of
# stretching every bin to accommodate it.
robust_range <- function(v, trim = 0.02) {
  stats::quantile(v, c(trim, 1 - trim), na.rm = TRUE, names = FALSE, type = 7)
}

# format a numeric break for a legend label - trims trailing zeros beyond
# 1 decimal place (matches how the round-number breaks below are already
# spaced: 0.2 for r/d, whole numbers for MAE/nRMSE).
fmt_break <- function(x) format(round(x, 1), trim = TRUE, scientific = FALSE)

# generalized choropleth panel builder - `fill_sf` carries the values to
# colour (region/country dissolve for the 4 metric panels, raw grid cells
# for the 2 yield panels); `border_sf`/`border_color` draw a thin outline
# UNDER the always-present thick dark country border (white admin-1 lines
# for the region-level metric panels, white grid-cell lines for the yield
# panels, or none at all for country-level metric panels).
plot_choropleth <- function(fill_sf, metric_col, spec, border_sf = NULL, border_color = "white", border_lwd = 0.3, show_legend = TRUE) {
  v <- fill_sf[[metric_col]]
  if (!is.null(spec$clip)) v <- pmax(spec$clip[1], pmin(spec$clip[2], v))
  # MAE/yield: round-number breaks computed from THIS crop's actual range
  # (varies too much crop-to-crop for one fixed set to make sense everywhere)
  # UNLESS the caller already computed shared breaks (see the yield panels
  # in the main loop, which pass the SAME breaks for obs_mean and sim_mean).
  # robust_range(), not range() - a single extreme grid/region value would
  # otherwise stretch every bin to accommodate it (see nice_breaks_n above).
  brks <- if (is.null(spec$breaks)) nice_breaks_n(robust_range(v), 5) else spec$breaks
  # fold anything beyond the classification's own edges into the extreme
  # bin - cut() would otherwise turn an outlier into NA (grey) rather than
  # showing it as "off the charts high/low", which is what it actually is.
  v <- pmax(brks[1], pmin(brks[length(brks)], v))
  bin_labels <- sprintf("%s to %s", fmt_break(brks[-length(brks)]), fmt_break(brks[-1]))
  cols <- pal_colors(length(brks) - 1, spec$reverse)
  names(cols) <- bin_labels
  # TRUE discrete bins (cut(), not a continuous colour-bar with tick marks)
  # so the legend renders as separate labelled swatches ("0 to 0.1", "0.1
  # to 0.2", ...) like a standard choropleth legend, not a gradient bar.
  fill_sf$.val <- cut(v, breaks = brks, include.lowest = TRUE, labels = bin_labels)
  # ggplot2 quirk (confirmed by direct testing): scale_*_manual(drop=FALSE)
  # keeps every level's LABEL in the legend, but a level with ZERO rows in
  # the plotted data gets a blank/uncoloured key - there's no actual row to
  # build that key's glyph from, and override.aes alone doesn't fix it
  # either. Standard workaround: an invisible (alpha=0) dummy layer with
  # exactly one row per bin_label, reusing an arbitrary real geometry, so
  # every level has a row to draw a correctly-coloured key from; the real
  # data layer then draws on top for the actual map.
  dummy_sf <- sf::st_sf(.val = factor(bin_labels, levels = bin_labels),
                        geometry = rep(sf::st_geometry(fill_sf)[1], length(bin_labels)))
  p <- ggplot() +
    geom_sf(data = dummy_sf, ggplot2::aes(fill = .val), color = NA, alpha = 0, show.legend = TRUE) +
    geom_sf(data = fill_sf, ggplot2::aes(fill = .val), color = NA)
  if (!is.null(border_sf)) p <- p + geom_sf(data = border_sf, fill = NA, color = border_color, linewidth = border_lwd)
  # legend_name (defaults to the panel title, spec$label) labels the shared
  # legend for the 2 yield panels (see main loop). patchwork's guides =
  # "collect" turned out NOT to reliably dedup 2 identical scale_fill_manual
  # guides here (confirmed by direct comparison: the trained scales, labels,
  # ranges and limits are byte-identical between the obs/sim panels, yet
  # patchwork still rendered 2 separate legends - an unresolved geom_sf-
  # specific quirk, not a bug in this code) - so instead of depending on
  # that, show_legend=FALSE suppresses the SECOND panel's own legend
  # entirely; since both panels use the exact same breaks/colours, the
  # first panel's legend already represents both, giving the same visual
  # result as a true merge without relying on patchwork's dedup at all.
  legend_name <- if (!is.null(spec$legend_name)) spec$legend_name else spec$label
  p +
    geom_sf(data = country_borders, fill = NA, color = "grey15", linewidth = 1.0) +
    scale_fill_manual(name = legend_name, values = cols, drop = FALSE, na.value = "grey90",
                      # ncol (not nrow) - each legend sits directly under
                      # its OWN panel (~6in wide), and at doubled font size
                      # a 5-across row of swatches no longer fits there;
                      # 2 columns x more rows stays narrow enough per panel.
                      guide = if (show_legend) guide_legend(ncol = 2, byrow = TRUE, title.position = "top",
                                                            override.aes = list(alpha = 1)) else "none") +
    coord_sf(expand = FALSE) +
    labs(title = spec$label) +
    theme_minimal(base_size = 10) +
    theme(axis.text = element_blank(), axis.ticks = element_blank(), panel.grid = element_blank(),
          plot.title = element_text(hjust = 0.5, size = 13, face = "bold"),
          # 2026-08-26 request: double the previous legend size again.
          legend.position = "bottom", legend.text = element_text(size = 22),
          legend.title = element_text(size = 24, face = "bold"), legend.key.size = unit(1.1, "cm"))
}

# a standalone "legend-only" plot for the yield row: same breaks/colours as
# the real yield panels but no map underneath - just a fill scale trained
# on all 9 categories directly (plain data.frame, one row per bin, no
# geom_sf/dummy-layer trick needed since every level already has a row).
# Used with extract_legend() below to pull OUT just the legend grob and
# place it, alone, spanning BOTH observed/simulated yield maps in its own
# row below them - SAME ncol=2 grid style as the r/d/MAE/nRMSE legends above
# (2026-08-26 clarification: "same style of row1 and row2 style", not a
# single 9-wide row).
plot_legend_only <- function(spec, legend_name) {
  brks <- spec$breaks
  bin_labels <- sprintf("%s to %s", fmt_break(brks[-length(brks)]), fmt_break(brks[-1]))
  cols <- pal_colors(length(brks) - 1, spec$reverse)
  names(cols) <- bin_labels
  d <- data.frame(x = 0, y = 0, val = factor(bin_labels, levels = bin_labels))
  ggplot(d, ggplot2::aes(x, y, fill = val)) +
    # shape=22 (filled square): default point shape (19) only responds to
    # `colour`, not `fill`, so the legend key would render as a plain black
    # dot regardless of the fill scale - a fillable shape is required.
    geom_point(shape = 22, size = 8, alpha = 0) +
    scale_fill_manual(name = legend_name, values = cols, drop = FALSE, na.value = "grey90",
                      # the underlying point layer is alpha=0 (invisible on
                      # the plot itself) - override.aes puts the LEGEND
                      # swatches back to full opacity, or they'd be blank.
                      guide = guide_legend(ncol = 2, byrow = TRUE, title.position = "top",
                                          override.aes = list(alpha = 1, size = 8))) +
    theme_void() +
    theme(legend.position = "bottom", legend.text = element_text(size = 22),
          legend.title = element_text(size = 24, face = "bold"), legend.key.size = unit(1.1, "cm"))
}

# pulls just the legend grob out of a built ggplot - standard base-ggplot2
# trick (no extra package like cowplot needed) so it can be placed on its
# own, without the plot's (otherwise blank) panel area around it. A built
# gtable has ONE guide-box slot per possible position (right/left/bottom/
# top/inside) - all but the one matching legend.position are empty
# placeholders, so this must match "guide-box-bottom" specifically, not
# just the first "guide-box*" name (that one silently extracts nothing).
extract_legend <- function(p) {
  g <- ggplot2::ggplotGrob(p)
  i <- which(g$layout$name == "guide-box-bottom")
  g$grobs[[i[1]]]
}

for (crop in CROPS) {
  f <- file.path(PKG_ROOT, RESULTS_DIR, sprintf("%s_%s_validation_top10.csv", crop, LEVEL))
  if (!file.exists(f)) {
    message(sprintf("%-12s no %s - run scripts/51_regional_validation_report.R --level=%s --results-dir=%s first - skipping", crop, basename(f), LEVEL, RESULTS_DIR))
    next
  }
  v <- utils::read.csv(f, stringsAsFactors = FALSE)
  v1 <- v[v$rank == 1, ]
  if (!nrow(v1)) { message(sprintf("%-12s no rank==1 rows in %s - skipping", crop, basename(f))); next }

  us <- merge(unit_poly, v1, by.x = SHP_FIELD, by.y = LEVEL, all.x = TRUE)
  n_matched <- sum(!is.na(us$run_id))
  message(sprintf("%-12s %d/%d %s(s) matched to a top-1 run (unmatched shown grey)", crop, n_matched, nrow(unit_poly), LEVEL))

  present_metrics <- intersect(names(METRICS), names(us))
  if (!length(present_metrics)) { message(sprintf("%-12s none of r/d/MAE/nRMSE present in the CSV - skipping", crop)); next }
  metric_border <- if (LEVEL == "region") unit_poly else NULL
  panels <- lapply(present_metrics, function(m) plot_choropleth(us, m, METRICS[[m]], border_sf = metric_border))

  # ---- grid-scale long-term average yield (obs + sim), ALWAYS keyed off
  # region's own top-1 run and ALWAYS country-bordered - independent of
  # whatever --level this script was invoked with for the 4 panels above.
  region_f <- file.path(PKG_ROOT, RESULTS_DIR, sprintf("%s_region_validation_top10.csv", crop))
  yield_panels <- list()
  if (!file.exists(region_f)) {
    message(sprintf("%-12s no %s - run scripts/51_regional_validation_report.R --level=region --results-dir=%s first - skipping the 2 grid-scale yield panels", crop, basename(region_f), RESULTS_DIR))
  } else {
    rv1 <- utils::read.csv(region_f, stringsAsFactors = FALSE)
    rv1 <- rv1[rv1$rank == 1, ]
    win_runs <- unique(rv1$run_id)
    grid_vals <- do.call(rbind, lapply(win_runs, function(rid) {
      gf <- file.path(PKG_ROOT, RESULTS_DIR, crop, "grid", sprintf("%s.csv", rid))
      if (!file.exists(gf)) return(NULL)
      g <- utils::read.csv(gf, stringsAsFactors = FALSE)
      g[g$region %in% rv1$region[rv1$run_id == rid], intersect(c("GridID", "region", "sim_mean", "obs_mean"), names(g))]
    }))
    if (is.null(grid_vals) || !nrow(grid_vals)) {
      message(sprintf("%-12s no results/%s/grid/<run_id>.csv found for any region's top-1 run - skipping the 2 grid-scale yield panels", crop, crop))
    } else {
      gs <- merge(grid_poly, grid_vals, by = "GridID", all.x = TRUE)
      n_grid_matched <- sum(!is.na(gs$sim_mean))
      message(sprintf("%-12s %d/%d grid(s) matched to their region's top-1 run for the yield panels", crop, n_grid_matched, nrow(grid_poly)))
      present_yield <- intersect(names(YIELD_METRICS), names(gs))
      # ONE shared classification for obs_mean AND sim_mean (2026-08-26
      # request), computed from their COMBINED range so both panels use
      # identical bins/colours and are directly comparable at a glance.
      shared_brks <- nice_breaks_n(robust_range(unlist(sf::st_drop_geometry(gs)[present_yield])), 5)
      yield_specs <- lapply(YIELD_METRICS[present_yield], function(s) { s$breaks <- shared_brks; s })
      # both yield panels drawn WITHOUT their own legend - the one shared
      # legend for this pair is built separately (plot_legend_only, below)
      # and placed in its own column BETWEEN them.
      yield_panels <- lapply(present_yield, function(m)
        plot_choropleth(gs, m, yield_specs[[m]], border_sf = grid_poly, border_lwd = 0.1, show_legend = FALSE))
      yield_legend_grob <- extract_legend(plot_legend_only(yield_specs[[present_yield[1]]], "Yield (kg/ha)"))
    }
  }

  # top 4 metric panels: each keeps its OWN legend directly under itself
  # (plain ncol=2 grid, default guides="keep" - no collecting here).
  top_block <- Reduce(`+`, panels) + patchwork::plot_layout(ncol = 2)

  if (length(yield_panels) == 2) {
    # yield maps side by side, with the ONE shared legend as its own single
    # row spanning both of them underneath (2026-08-26 request: "legend can
    # be single row at bottom" - was a narrow middle column, now a full-
    # width row below the pair, matching guide_legend(nrow=1) above).
    yield_maps <- yield_panels[[1]] + yield_panels[[2]] + patchwork::plot_layout(ncol = 2)
    yield_row <- yield_maps / patchwork::wrap_elements(full = yield_legend_grob) +
      patchwork::plot_layout(heights = c(1, 0.5))
    fig <- (top_block / yield_row) + patchwork::plot_layout(heights = c(2, 1))
  } else {
    fig <- top_block
  }
  # 2026-10-06: the title used to say "round-1" unconditionally, which is wrong
  # for the round-2 (results2 / results_round2_only) and final (results_final)
  # maps this script now also draws - label by which results tree it read.
  round_label <- if (grepl("final", RESULTS_DIR)) "final calibration (round 1 or round 2, whichever scored better)"
                 else if (grepl("round2|results2", RESULTS_DIR)) "best round-2 run"
                 else "best round-1 run"
  fig <- fig + patchwork::plot_annotation(title = sprintf("%s - %s per %s", crop, round_label, LEVEL),
                                          theme = theme(plot.title = element_text(hjust = 0.5, size = 14, face = "bold")))

  out_f <- file.path(OUT_DIR, sprintf("%s_%s_validation_map.png", crop, LEVEL))
  # doubled legend text/title/key sizes need considerably more canvas room
  # than the maps alone - a fixed ggsave size doesn't reflow, it just
  # compresses everything into whatever space is given, which is what was
  # causing legends to overlap/clip earlier.
  ggplot2::ggsave(out_f, fig, width = 15, height = 26, dpi = 300, limitsize = FALSE)
  message(sprintf("  -> %s", out_f))
}
