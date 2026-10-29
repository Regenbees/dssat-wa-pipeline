# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-14 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/88_scenario_yield_range.R
# =============================================================================
# YIELD RANGE OF THE MIROC SCENARIO SIMULATIONS (2026-10-14): per scenario and crop, how many seasons are valid, and the
# range of the yields (min, percentiles, median, mean, max), from the grid-year tables of every realization; then the
# range of the ensemble-mean rasters, the historical vs hist-nat contrast, and where the products are stored.
#
#   Rscript scripts/88_scenario_yield_range.R <PKG_ROOT> [results_root=results_scen_clean] [crops=all] [--first=N]
#
# Needs only base R for the tables; the raster part needs terra and is skipped when terra or the rasters are missing.
# Writes <results_root>/scenario_yield_range_by_realization.csv and <results_root>/scenario_yield_range_summary.csv

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 1) stop("usage: Rscript scripts/88_scenario_yield_range.R <PKG_ROOT> [results_root] [crops] [--first=N]")
flags <- grep("^--", args, value = TRUE); pos <- setdiff(args, flags)
FIRST <- { m <- sub("^--first=", "", grep("^--first=", flags, value = TRUE)); if (length(m)) as.integer(m[1]) else NA_integer_ }
PKG <- normalizePath(pos[1]); ROOT <- file.path(PKG, if (length(pos) >= 2) pos[2] else "results_scen_clean")
CROPS <- if (length(pos) >= 3 && nzchar(pos[3]) && pos[3] != "all") strsplit(pos[3], ",")[[1]] else NULL
if (!dir.exists(ROOT)) stop("no such folder: ", ROOT)

# ---- 1. tables: one summary row per (scenario, realization, crop) ----
fs <- list.files(ROOT, pattern = "_simulated_grid_year[.]csv[.]gz$", recursive = TRUE, full.names = TRUE)
fs <- fs[!grepl("/rasters/", fs, fixed = TRUE)]
if (!length(fs)) stop("no *_simulated_grid_year.csv.gz under ", ROOT, " (are the simulations finished? squeue -u $USER)")
parts <- strsplit(substring(fs, nchar(ROOT) + 2L), "/")   # <scenario>/<realization>/<Crop>/<file>
parts <- lapply(parts, function(p) p[seq_len(3)])
info <- data.frame(file = fs, scenario = vapply(parts, `[`, "", 1), realization = vapply(parts, `[`, "", 2), crop = vapply(parts, `[`, "", 3), stringsAsFactors = FALSE)
if (!is.null(CROPS)) info <- info[info$crop %in% CROPS, ]
if (!is.na(FIRST)) info <- info[as.integer(sub("^r([0-9]+)i.*", "\\1", info$realization)) <= FIRST, ]
cat(sprintf("%d tables found under %s: scenarios %s | crops %s | realizations %d\n\n", nrow(info), ROOT, paste(sort(unique(info$scenario)), collapse = ", "),
            paste(sort(unique(info$crop)), collapse = ", "), length(unique(info$realization))))
ok <- function(x) is.finite(x) & x > 0
one <- function(i) {
  d <- tryCatch(utils::read.csv(gzfile(info$file[i]), stringsAsFactors = FALSE), error = function(e) NULL)
  if (is.null(d) || !"sim" %in% names(d)) return(NULL)
  v <- d$sim[ok(d$sim)]
  q <- if (length(v)) stats::quantile(v, c(.01, .05, .5, .95, .99), names = FALSE) else rep(NA_real_, 5)
  data.frame(scenario = info$scenario[i], realization = info$realization[i], crop = info$crop[i], grids = length(unique(d$GridID)),
             years = length(unique(d$Year)), grid_years = nrow(d), valid_pct = round(100 * mean(ok(d$sim)), 1),
             min = if (length(v)) min(v) else NA_real_, p1 = q[1], p5 = q[2], median = q[3], p95 = q[4], p99 = q[5],
             max = if (length(v)) max(v) else NA_real_, mean = if (length(v)) mean(v) else NA_real_, zero_pct = round(100 * mean(is.finite(d$sim) & d$sim == 0), 1),
             stringsAsFactors = FALSE)
}
by_real <- do.call(rbind, lapply(seq_len(nrow(info)), one))
utils::write.csv(by_real, file.path(ROOT, "scenario_yield_range_by_realization.csv"), row.names = FALSE)

agg <- do.call(rbind, lapply(split(by_real, list(by_real$scenario, by_real$crop), drop = TRUE), function(z) data.frame(
  scenario = z$scenario[1], crop = z$crop[1], realizations = nrow(z), grids = max(z$grids), years = max(z$years),
  valid_pct = round(mean(z$valid_pct), 1), valid_pct_min = min(z$valid_pct), zero_pct = round(mean(z$zero_pct), 1),
  yield_min = round(min(z$min)), p5 = round(mean(z$p5)), median = round(mean(z$median)), p95 = round(mean(z$p95)), yield_max = round(max(z$max)),
  mean = round(mean(z$mean)), mean_real_min = round(min(z$mean)), mean_real_max = round(max(z$mean)), stringsAsFactors = FALSE)))
rownames(agg) <- NULL; agg <- agg[order(agg$crop, agg$scenario), ]
utils::write.csv(agg, file.path(ROOT, "scenario_yield_range_summary.csv"), row.names = FALSE)
cat("1. VALID SEASONS AND YIELD RANGE (kg/ha, valid seasons only, i.e. yield > 0; pooled over all realizations)\n")
cat("   valid_pct = share of grid-years with yield > 0 | p5/median/p95 = mean over realizations | mean_real_min/max = lowest and highest realization mean\n\n")
print(agg, row.names = FALSE)
if (any(agg$valid_pct < 90)) cat("\n   WARNING: valid_pct below 90 for:", paste(unique(paste(agg$scenario, agg$crop)[agg$valid_pct < 90]), collapse = "; "), "\n")

# ---- 2. contrast ----
sc <- sort(unique(agg$scenario))
if (all(c("hist-nat", "historicalssp245") %in% sc)) {
  a <- agg[agg$scenario == "historicalssp245", ]; b <- agg[agg$scenario == "hist-nat", ]; m <- merge(a, b, by = "crop", suffixes = c("_hist", "_nat"))
  cat("\n2. CONTRAST historicalssp245 vs hist-nat (mean valid yield, kg/ha)\n")
  print(data.frame(crop = m$crop, hist = m$mean_hist, histnat = m$mean_nat, diff = m$mean_hist - m$mean_nat, diff_pct_of_histnat = round(100 * (m$mean_hist - m$mean_nat) / m$mean_nat, 1),
                   valid_hist = m$valid_pct_hist, valid_histnat = m$valid_pct_nat), row.names = FALSE)
}

# ---- 3. rasters ----
RS <- file.path(ROOT, "rasters")
cat("\n3. RASTERS\n")
if (!dir.exists(RS)) cat("   no rasters folder yet:", RS, "(the raster job runs after the simulation array; check squeue and logs/miroc_rasters_*.out)\n") else {
  tf <- list.files(RS, pattern = "[.]tif$", recursive = TRUE)
  cat(sprintf("   folder: %s | %d GeoTIFFs\n", RS, length(tf)))
  cnt <- function(sub) length(list.files(file.path(RS, sub), pattern = "[.]tif$", recursive = TRUE))
  cat(sprintf("   %-34s %5d files   (per realization: stack, mean, number of valid years)\n", "rasters/realizations/<scen>/<real>", cnt("realizations")))
  cat(sprintf("   %-34s %5d files   (ensemble mean and spread per scenario)\n", "rasters/ensemble/<scen>", cnt("ensemble") - cnt("ensemble/difference")))
  cat(sprintf("   %-34s %5d files   (historical minus hist-nat)\n", "rasters/ensemble/difference", cnt("ensemble/difference")))
  if (file.exists(file.path(RS, "domain_mean_by_year.csv"))) cat("   domain_mean_by_year.csv present\n")
  if (requireNamespace("terra", quietly = TRUE)) {
    rows <- list()
    for (f in list.files(RS, pattern = "(_ens_mean_longterm|_diff_longterm|_diff_pct_longterm)[.]tif$", recursive = TRUE, full.names = TRUE)) {
      r <- terra::rast(f); v <- terra::values(r, mat = FALSE); v <- v[is.finite(v)]
      rows[[length(rows) + 1L]] <- data.frame(file = substring(f, nchar(RS) + 2L), cells_with_data = length(v), min = round(min(v), 1), p5 = round(stats::quantile(v, .05, names = FALSE), 1),
                                              mean = round(mean(v), 1), p95 = round(stats::quantile(v, .95, names = FALSE), 1), max = round(max(v), 1), stringsAsFactors = FALSE) }
    if (length(rows)) { cat("\n   long-term ensemble-mean rasters (kg/ha; difference rasters in kg/ha or %):\n"); print(do.call(rbind, rows), row.names = FALSE) }
  } else cat("   (terra not available: raster ranges skipped; load GDAL/PROJ modules with R, or run on the PC)\n")
}
cat(sprintf("\nTables written: %s/scenario_yield_range_{by_realization,summary}.csv\n", ROOT))
