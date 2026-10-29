# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-08 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/hpc_rasterize_best.R
# =============================================================================
# Build rasters + region/country validation summaries per crop, straight from
# the archived Summary.OUT that hpc_run_iterations.R already saved for every
# iteration (results/<Crop>/summary_out/<run_id>/Summary.OUT) - NO DSSAT
# re-run. That archive already has the full grid x year simulation for its
# run_id (2,359 grids x 41 years), so real per-year rasters come straight out
# of it, not just a collapsed mean.
#
# DEFAULT MODE: best run PER GRID, not one global winner. A single parameter
# set does not fit every grid equally well (different grids' soils/climate
# suit different genetic-coefficient candidates) - iteration 1 might match
# observations best at some grids, iteration 6 at others. So: take every run
# hpc_collect.R marked ELIGIBLE for this crop (min observed years + a
# biophysically plausible phenology, hpc_ranking.R), and for EACH grid, pick
# whichever eligible run scored best AT THAT GRID SPECIFICALLY (its own
# composite_score, ranked only against the other eligible runs that also
# cover that grid) - not the run that scored best pooled across the whole
# domain. The final grid x year table is then a MOSAIC: each grid's rows come
# from its own best run's archived Summary.OUT.
#   --run-id=XXX overrides this entirely and rasterises ONE run across the
#   WHOLE domain instead (useful for spot-checking a single candidate).
#
# 2026-08-14: TWO parallel selections/raster sets, not one, whenever the
# calibration was scored with COMPARE_OBS_FILE set (score_iteration()'s
# "<metric>_compare" grid/region/country columns - see hpc_common.R). Primary
# output paths/filenames are UNCHANGED; the comparison pass writes everything
# under a "_compare" suffix instead, so both a detrended-best and a raw-best
# mosaic exist side by side without disturbing the primary output at all.
#
# GRIDS WITH NO DIRECT OBSERVATION COVERAGE (never appear in the grid-level
# metrics at all, so no run can be scored against them specifically) fall
# back to their NEAREST grid's winning run_id (by lon/lat distance, among
# grids that DO have one) - same nearest-neighbour idiom already used for
# grid -> admin-region assignment in 40_build_validation_lookups.R. Applied
# independently for the primary and comparison selections (they can have
# different coverage/winners).
#
# Written per crop, into results/rasters/<Crop>/ :
#   <Crop>_yield_<year>.tif        41 single-year yield rasters (RAW,
#                                  unfiltered - a map should show what the
#                                  model actually did, outliers included, so
#                                  problems are visible rather than hidden)
#   <Crop>_yield_1979-2019.tif     the same years as one multi-layer stack
#   <Crop>_yield_mean.tif          long-term mean of the years with a valid (positive) yield
#   <Crop>_yield_nvalid_years.tif  number of years kept in that mean, per cell
#   <Crop>_<var>_<year>.tif        phenology, only if --vars is set explicitly
#   <Crop>_grid_year.csv           the tidy grid x year table behind them,
#                                  enriched with region/country (admin
#                                  lookup), which run_id won each grid
#                                  (best_run_id), whether it was nearest-
#                                  neighbour-filled (best_run_filled), and
#                                  outlier/outlier_reason flags
#                                  (flag_outliers(), hpc_common.R)
#   <Crop>_best_per_grid.csv       one row per grid: which eligible run won it
#                                  and its metrics (not written in --run-id mode)
#   <Crop>_best_per_grid.xlsx      sim vs obs PER YEAR for each grid's winning
#                                  run: grid, subnational, national, year,
#                                  best_model, sim_yield, obs_yield (only years
#                                  with a real observation - requires the
#                                  writexl package; skipped with a message if
#                                  it isn't installed)
#   <Crop>_region_year.csv         yield_mean/min/max per admin-1 region per
#   <Crop>_region_summary.csv      year, and collapsed across all years -
#                                  OUTLIER GRID-YEARS EXCLUDED from both
#   <Crop>_country_year.csv        same, per country
#   <Crop>_country_summary.csv
#   (all of the above repeated with a "_compare" filename suffix in the
#   comparison pass, e.g. <Crop>_yield_mean_compare.tif)
#
# --by=region (2026-09-28 request, alongside --by=grid the default): rather
# than each grid picking its OWN best run independently (which can pick a
# DIFFERENT run_id for two neighbouring grids in the same region -
# inconsistent with how this project actually calibrates), every grid uses
# whatever run already won ITS REGION - the same winner table
# 51_regional_validation_report.R / 52_plot_regional_maps.R already use
# (<Crop>_region_validation_top10.csv, rank==1 rows), expanded out to every
# grid in that region via grid_admin_lookup.csv. Everything downstream (the
# raster/aggregate writer, process_and_write()) is unchanged - only how
# `winners` gets built differs. Writes to a SEPARATE rasters_region/
# subfolder and *_best_per_region_raster.csv (not *_best_per_grid.csv), so
# it never collides with a --by=grid run against the same RESULTS_DIR. Only
# a single (primary) pass - the region validation report doesn't currently
# carry "_compare" columns the way the grid-level metrics do.
#
#   Rscript scripts/hpc_rasterize_best.R [crops] [--run-id=XXX] [--by=grid|region]
#                                        [--vars=yield,MDAP,ADAP,EDAP]

args <- commandArgs(trailingOnly = TRUE)
getopt <- function(k, default = NA) {
  m <- grep(sprintf("^--%s=", k), args, value = TRUE)
  if (!length(m)) default else sub(sprintf("^--%s=", k), "", m[1])
}
pos <- args[!startsWith(args, "--")]
CROPS <- if (length(pos)) strsplit(pos[1], ",")[[1]] else
         c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
RUN_ID <- getopt("run-id", NA)
VARS   <- strsplit(getopt("vars", "yield"), ",")[[1]]
BY     <- getopt("by", "grid")
if (!BY %in% c("grid", "region", "final")) stop("--by must be 'grid', 'region' or 'final', got: ", BY)
# --by=final (2026-10-04): each grid uses its REGION's FINAL winner - whichever
# of round 1's or round 2's best actually scored better head-to-head, as
# decided by 56_finalize_round2.R (calibration_db/<Crop>_final_best_per_region
# .csv). Unlike --by=region, the winning runs can live in DIFFERENT results
# trees (round-1 winners under results/<Crop>/summary_out/, round-2 winners
# under results2/<Crop>/<Region>/<Crop>/summary_out/), so that table carries
# each winner's own summary_out folder. Output goes to results_final/ so it
# never mixes with either round's own folders.
BYLABEL    <- c(grid = "grid", region = "region", final = "final")[[BY]]
RASTER_SUB <- c(grid = "rasters", region = "rasters_region", final = "rasters_final")[[BY]]
# FINAL_TABLE (env var, default "final") picks WHICH winner table --by=final reads: calibration_db/<Crop>_<FINAL_TABLE>_best_per_region.csv.
# "litfinal" = the literature-constrained final sets from 75_literature_refine.R; output then goes to results_<FINAL_TABLE>/ instead of results_final/.
FINAL_TABLE <- Sys.getenv("FINAL_TABLE", "final")
FINAL_OUT   <- if (identical(FINAL_TABLE, "final")) "results_final" else paste0("results_", FINAL_TABLE)

PKG <- normalizePath(file.path(dirname(sub("^--file=", "",
        grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."))

# Grid-level winner selection now lives in hpc_ranking.R as the generalised
# pick_unit_winners(umet, id_col="GridID", elig_ids, all_grids_ll, suffix) -
# shared with hpc_collect.R's per-subnational-region selection, so both use
# identical composite-scoring + nearest-neighbour-fallback logic.

for (crop in CROPS) {
  CROP <- crop
  source(file.path(PKG, "scripts", "hpc_common.R"), local = FALSE)
  source(file.path(PKG, "scripts", "hpc_ranking.R"), local = FALSE)
  suppressMessages(library(terra))

  OUT_BASE <- if (BY == "final") FINAL_OUT else RESULTS_DIR
  dir.create(file.path(PKG, OUT_BASE), recursive = TRUE, showWarnings = FALSE)
  db <- utils::read.csv(file.path(PKG, "calibration_db", sprintf("%s_calibration_db.csv", crop)),
                        stringsAsFactors = FALSE)
  yc <- db$yield_col[1]
  ov <- load_obs()   # same cleaned observation set the calibration scores against

  read_summary_out <- function(run_id) {
    sdir <- file.path(PKG, RESULTS_DIR, crop, "summary_out", run_id)
    if (!file.exists(file.path(sdir, "Summary.OUT"))) return(NULL)
    collect_rows(sdir, yc)
  }

  # ---- shared downstream processing: xlsx export, region/country agg, ------
  # rasters - takes the grid x year SIMULATED table (s, with best_run_id
  # attached) and writes everything under file names tagged with `tag`
  # ("" for primary/--run-id mode, "_compare" for the comparison pass).
  process_and_write <- function(s, rid_label, tag) {
    matched <- merge(s, ov, by = c("GridID", "Year"))
    if (nrow(matched) && requireNamespace("writexl", quietly = TRUE)) {
      mi <- match(matched$GridID, adm$GridID)
      xl <- data.frame(grid = matched$GridID, subnational = adm$region[mi],
                       national = adm$country_shp[mi], year = matched$Year,
                       best_model = matched$best_run_id, sim_yield = matched$sim,
                       obs_yield = matched$yield, stringsAsFactors = FALSE)
      xl <- xl[order(xl$grid, xl$year), ]
      writexl::write_xlsx(xl, file.path(PKG, OUT_BASE, sprintf("%s_best_per_%s%s.xlsx", crop, BYLABEL, tag)))
      message(sprintf("  %d grid-years -> %s_best_per_grid%s.xlsx", nrow(xl), crop, tag))
    } else if (!requireNamespace("writexl", quietly = TRUE)) {
      message("  writexl not installed - skipping .xlsx export (install.packages('writexl'); ",
              "results/", crop, "_best_per_grid", tag, ".csv has the grid-level aggregate in the meantime)")
    }

    s$yield <- s$sim
    gm <- utils::read.csv(file.path(IN, "project", crop, "grid_main.csv"), stringsAsFactors = FALSE)
    s$lon <- gm$lon[match(s$GridID, gm$grid_id)]
    s$lat <- gm$lat[match(s$GridID, gm$grid_id)]
    s <- s[is.finite(s$lon) & is.finite(s$lat), ]

    s <- flag_outliers(s, "yield")
    message(sprintf("  outliers flagged: %d sentinel, %d statistical, of %d grid-years",
                    sum(s$outlier_reason == "sentinel", na.rm = TRUE),
                    sum(s$outlier_reason == "statistical", na.rm = TRUE), nrow(s)))

    adm_i <- match(s$GridID, adm$GridID)
    s$region <- adm$region[adm_i]; s$country <- adm$country_shp[adm_i]

    out <- file.path(PKG, OUT_BASE, RASTER_SUB, crop)
    dir.create(out, recursive = TRUE, showWarnings = FALSE)
    utils::write.csv(s, file.path(out, sprintf("%s_grid_year%s.csv", crop, tag)), row.names = FALSE)

    clean <- s[!s$outlier & !is.na(s$region) & !is.na(s$country), ]
    n_no_admin <- sum(!s$outlier) - nrow(clean)
    if (n_no_admin > 0)
      message(sprintf("  %d non-outlier grid-years have no admin match (grid not in lookup) - excluded from region/country aggregation", n_no_admin))

    agg_level <- function(by) {
      if (!nrow(clean)) return(NULL)
      py <- do.call(rbind, lapply(split(clean, list(clean[[by]], clean$Year), drop = TRUE), function(z)
        data.frame(crop = crop, run_id = rid_label, unit = z[[by]][1], Year = z$Year[1],
                   n_grids = length(unique(z$GridID)),
                   yield_mean = round(mean(z$yield), 1), yield_min = round(min(z$yield), 1),
                   yield_max = round(max(z$yield), 1), stringsAsFactors = FALSE)))
      names(py)[names(py) == "unit"] <- by
      ov2 <- do.call(rbind, lapply(split(clean, clean[[by]]), function(z)
        data.frame(crop = crop, run_id = rid_label, unit = z[[by]][1],
                   n_grids = length(unique(z$GridID)), n_years = length(unique(z$Year)),
                   yield_mean = round(mean(z$yield), 1), yield_min = round(min(z$yield), 1),
                   yield_max = round(max(z$yield), 1), stringsAsFactors = FALSE)))
      names(ov2)[names(ov2) == "unit"] <- by
      list(by_year = py[order(py[[by]], py$Year), ], summary = ov2[order(ov2[[by]]), ])
    }

    reg <- agg_level("region"); ctry <- agg_level("country")
    if (!is.null(reg)) {
      utils::write.csv(reg$by_year, file.path(out, sprintf("%s_region_year%s.csv", crop, tag)), row.names = FALSE)
      utils::write.csv(reg$summary, file.path(out, sprintf("%s_region_summary%s.csv", crop, tag)), row.names = FALSE)
      message(sprintf("  region:  %d units, %d region-years -> %s_region_{year,summary}%s.csv",
                      nrow(reg$summary), nrow(reg$by_year), crop, tag))
    }
    if (!is.null(ctry)) {
      utils::write.csv(ctry$by_year, file.path(out, sprintf("%s_country_year%s.csv", crop, tag)), row.names = FALSE)
      utils::write.csv(ctry$summary, file.path(out, sprintf("%s_country_summary%s.csv", crop, tag)), row.names = FALSE)
      message(sprintf("  country: %d units, %d country-years -> %s_country_{year,summary}%s.csv",
                      nrow(ctry$summary), nrow(ctry$by_year), crop, tag))
    }

    tmpl <- terra::rast(terra::ext(min(s$lon) - .25, max(s$lon) + .25,
                                   min(s$lat) - .25, max(s$lat) + .25),
                        resolution = 0.5, crs = "EPSG:4326")
    years <- sort(unique(s$Year))
    # LZW, not DEFLATE: DEFLATE needs zlib, which the GDAL build on some
    # clusters (confirmed on Levante) doesn't have ("Cannot create TIFF file
    # due to missing codec for DEFLATE", GDAL error 1). LZW is built directly
    # into libtiff itself, no external codec dependency.
    for (v in VARS) {
      if (!v %in% names(s)) { message("  skip variable (absent): ", v); next }
      layers <- lapply(years, function(y) {
        z <- s[s$Year == y & is.finite(s[[v]]), c("lon", "lat", v)]
        names(z)[3] <- "val"
        r <- terra::rasterize(terra::vect(z, geom = c("lon", "lat"), crs = "EPSG:4326"),
                              tmpl, field = "val")
        names(r) <- as.character(y)
        terra::writeRaster(r, file.path(out, sprintf("%s_%s_%d%s.tif", crop, v, y, tag)),
                           overwrite = TRUE, gdal = "COMPRESS=LZW", NAflag = -9999)
        r
      })
      st <- terra::rast(layers)
      terra::time(st) <- as.Date(sprintf("%d-01-01", years))
      terra::writeRaster(st, file.path(out, sprintf("%s_%s_%d-%d%s.tif", crop, v, min(years), max(years), tag)),
                         overwrite = TRUE, gdal = "COMPRESS=LZW", NAflag = -9999)
      # 2026-10-08: the yearly layers stay RAW (a failed or missing season shows as DSSAT's -99 or 0), but the
      # long-term MEAN must not average those sentinels in: for yield, values <= 0 are masked first (the project's
      # convention everywhere else: yield <= 0 means missing). <crop>_yield_nvalid_years.tif counts the years kept per cell.
      st_mean <- if (identical(v, "yield")) terra::ifel(st <= 0, NA, st) else st
      terra::writeRaster(terra::app(st_mean, mean, na.rm = TRUE),
                         file.path(out, sprintf("%s_%s_mean%s.tif", crop, v, tag)),
                         overwrite = TRUE, gdal = "COMPRESS=LZW", NAflag = -9999)
      if (identical(v, "yield"))
        terra::writeRaster(terra::app(st_mean, function(x) sum(is.finite(x))),
                           file.path(out, sprintf("%s_%s_nvalid_years%s.tif", crop, v, tag)),
                           overwrite = TRUE, gdal = "COMPRESS=LZW", NAflag = -9999, datatype = "INT2S")
      message(sprintf("  %-6s %d years x %d cells -> %s (tag='%s')", v, length(years),
                      length(unique(s$GridID)), out, tag))
    }
  }

  if (!is.na(RUN_ID)) {
    # ---- override: ONE run across the whole domain, no per-grid selection --
    row <- db[db$run_id == RUN_ID, ][1, ]
    if (!nrow(row) || is.na(row$run_id)) { message("run_id ", RUN_ID, " not in ", crop, " db"); next }
    message(sprintf("\n%s: rasterising run %s (%s, fert x%.2f, sow +%d d) - single-run override",
                    crop, RUN_ID, row$cultivar_code, row$fert_factor, row$sow_offset))
    s <- read_summary_out(RUN_ID)
    if (is.null(s)) {
      message("  no archived Summary.OUT for ", RUN_ID, " under results/", crop,
              "/summary_out/ - this run_id was not computed by hpc_run_iterations.R",
              " (or its archive was already cleaned up)")
      next
    }
    s$best_run_id <- RUN_ID
    process_and_write(s, RUN_ID, "")
    next
  }

  # ---- BY="final": every grid uses its region's FINAL winner (round 1 or -
  # round 2, whichever scored better head-to-head - see 56_finalize_round2.R).
  if (BY == "final") {
    final_f <- file.path(PKG, "calibration_db", sprintf("%s_%s_best_per_region.csv", crop, FINAL_TABLE))
    if (!file.exists(final_f)) final_f <- file.path(PKG, "calibration_db", "lit", sprintf("%s_%s_best_per_region.csv", crop, FINAL_TABLE))   # literature-loop tables live in calibration_db/lit/
    adm_f   <- file.path(IN, "lookup", "grid_admin_lookup.csv")
    if (!file.exists(final_f) || !file.exists(adm_f)) {
      message("no ", basename(final_f), " - run scripts/56_finalize_round2.R first - skipping ", crop)
      next
    }
    fin <- utils::read.csv(final_f, stringsAsFactors = FALSE)
    adm <- utils::read.csv(adm_f, stringsAsFactors = FALSE)
    winners <- merge(adm[, c("GridID", "region")], fin[, c("region", "final_run_id", "final_round", "summary_out_dir")], by = "region")
    names(winners)[names(winners) == "final_run_id"] <- "run_id"
    winners$best_run_filled <- FALSE
    utils::write.csv(winners, file.path(PKG, OUT_BASE, sprintf("%s_best_per_final_raster.csv", crop)), row.names = FALSE)

    key <- paste(winners$run_id, winners$summary_out_dir, sep = "@@")
    by_key <- split(winners$GridID, key)
    message(sprintf("\n%s: FINAL best-per-region selection -> %d grid(s) across %d region(s) (%d from round 1, %d from round 2)",
                    crop, nrow(winners), length(unique(winners$region)),
                    length(unique(winners$region[winners$final_round == "round1"])),
                    length(unique(winners$region[winners$final_round == "round2"]))))
    s <- do.call(rbind, lapply(names(by_key), function(k) {
      parts <- strsplit(k, "@@", fixed = TRUE)[[1]]
      sdir <- file.path(PKG, parts[2], parts[1])
      if (!file.exists(file.path(sdir, "Summary.OUT"))) {
        message("  WARNING: missing archived Summary.OUT at ", sdir, " - its ", length(by_key[[k]]), " grid(s) will be skipped")
        return(NULL)
      }
      sub <- collect_rows(sdir, yc)
      sub <- sub[sub$GridID %in% by_key[[k]], ]
      sub$best_run_id <- parts[1]
      sub$best_run_filled <- FALSE
      sub
    }))
    if (is.null(s) || !nrow(s)) { message("  no output for ", crop, " (final mode)"); next }
    process_and_write(s, "best_per_final", "")
    next
  }

  # ---- BY="region": every grid uses whatever run won ITS REGION ------------
  # (see the --by=region header comment above for why). Single pass only -
  # 51_regional_validation_report.R's output doesn't carry "_compare" columns.
  if (BY == "region") {
    region_f <- file.path(PKG, RESULTS_DIR, sprintf("%s_region_validation_top10.csv", crop))
    adm_f    <- file.path(IN, "lookup", "grid_admin_lookup.csv")
    if (!file.exists(region_f) || !file.exists(adm_f)) {
      message("no ", basename(region_f), " - run scripts/51_regional_validation_report.R --level=region --results-dir=",
              RESULTS_DIR, " first - skipping ", crop)
      next
    }
    rv1 <- utils::read.csv(region_f, stringsAsFactors = FALSE)
    rv1 <- rv1[rv1$rank == 1, c("region", "run_id")]
    adm <- utils::read.csv(adm_f, stringsAsFactors = FALSE)
    winners <- merge(adm[, c("GridID", "region")], rv1, by = "region")
    winners$best_run_filled <- FALSE   # every grid gets a real region winner - no nearest-neighbour fallback needed here
    utils::write.csv(winners, file.path(PKG, RESULTS_DIR, sprintf("%s_best_per_region_raster.csv", crop)), row.names = FALSE)

    by_run <- split(winners$GridID, winners$run_id)
    message(sprintf("\n%s: best-per-REGION selection -> %d grid(s) across %d region(s), won by %d distinct run_id(s)",
                    crop, nrow(winners), length(unique(winners$region)), length(by_run)))

    s <- do.call(rbind, lapply(names(by_run), function(run_id) {
      full <- read_summary_out(run_id)
      if (is.null(full)) {
        message("  WARNING: missing archived Summary.OUT for winning run ", run_id,
                " - its ", length(by_run[[run_id]]), " grid(s) will be skipped")
        return(NULL)
      }
      sub <- full[full$GridID %in% by_run[[run_id]], ]
      sub$best_run_id <- run_id
      sub$best_run_filled <- FALSE
      sub
    }))
    if (is.null(s) || !nrow(s)) { message("  no output for ", crop, " (region mode)"); next }
    process_and_write(s, "best_per_region", "")
    next
  }

  # ---- default (BY="grid"): best run PER GRID, mosaicked from eligible ----
  # runs, TWICE (primary + comparison, if the comparison columns exist)
  rank_f <- file.path(PKG, RESULTS_DIR, sprintf("%s_ranked.csv", crop))
  gm_f   <- file.path(PKG, RESULTS_DIR, sprintf("%s_metrics_grid.csv", crop))
  if (!file.exists(rank_f) || !file.exists(gm_f)) {
    message("no ranked table / grid metrics for ", crop, " - run hpc_collect.R first, or pass --run-id=")
    next
  }
  elig_ids <- utils::read.csv(rank_f, stringsAsFactors = FALSE)$run_id
  gmet <- utils::read.csv(gm_f, stringsAsFactors = FALSE)

  full_gm <- utils::read.csv(file.path(IN, "project", crop, "grid_main.csv"), stringsAsFactors = FALSE)
  all_grids_ll <- data.frame(GridID = full_gm$grid_id, lon = full_gm$lon, lat = full_gm$lat,
                             stringsAsFactors = FALSE)
  all_grids_ll <- all_grids_ll[!duplicated(all_grids_ll$GridID) & is.finite(all_grids_ll$lon) & is.finite(all_grids_ll$lat), ]

  # label from the ACTUAL env var values, not a generic "primary"/"comparison"
  # tag - self-documenting output, no need to cross-check config.env to know
  # which validation a given line refers to.
  passes <- list(list(tag = "", suffix = "",
                      label = sprintf("vs %s", Sys.getenv("OBS_FILE", "observations_dedup.csv"))))
  if (all(paste0(names(COMPOSITE_WEIGHTS), "_compare") %in% names(gmet)))
    passes <- c(passes, list(list(tag = "_compare", suffix = "_compare",
                                  label = sprintf("vs %s", Sys.getenv("COMPARE_OBS_FILE", "COMPARE_OBS_FILE")))))

  for (p in passes) {
    winners <- pick_unit_winners(gmet, "GridID", elig_ids, all_grids_ll, p$suffix)
    if (is.null(winners)) {
      message(sprintf("no eligible grid-level candidates for %s (%s pass) - nothing to rasterise",
                      crop, p$label))
      next
    }
    utils::write.csv(winners, file.path(PKG, RESULTS_DIR, sprintf("%s_best_per_grid%s.csv", crop, p$tag)), row.names = FALSE)

    by_run <- split(winners$GridID, winners$run_id)
    message(sprintf("\n%s (%s): best-per-grid selection across %d eligible run(s) -> %d grids won by %d distinct run_id(s)",
                    crop, p$label, length(unique(gmet$run_id[gmet$run_id %in% elig_ids])), nrow(winners), length(by_run)))

    s <- do.call(rbind, lapply(names(by_run), function(run_id) {
      full <- read_summary_out(run_id)
      if (is.null(full)) {
        message("  WARNING: missing archived Summary.OUT for winning run ", run_id,
                " - its ", length(by_run[[run_id]]), " grid(s) will be skipped")
        return(NULL)
      }
      sub <- full[full$GridID %in% by_run[[run_id]], ]
      sub$best_run_id <- run_id
      sub$best_run_filled <- winners$best_run_filled[match(sub$GridID, winners$GridID)]
      sub
    }))
    if (is.null(s) || !nrow(s)) { message("  no output for ", crop, " (", p$label, " pass)"); next }
    process_and_write(s, "best_per_grid", p$tag)
  }
}
message("\ndone - rasters under ", file.path(PKG, if (BY == "final") FINAL_OUT else RESULTS_DIR, RASTER_SUB))
