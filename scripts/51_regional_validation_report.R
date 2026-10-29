# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-08-31 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/51_regional_validation_report.R
# =============================================================================
# VALIDATION REPORT, region OR country level (2026-08-25, generalized same
# day to add a --level=country mode per request): for each spatial unit, the
# top N (default 10) round-1 runs ranked by THAT UNIT'S OWN composite score
# (not the domain-wide one), with accuracy metrics (R/R2/NSE/RMSE/d/etc) AND
# the observed-data year range/coverage for that unit - a diagnostic view to
# inform second-round calibration decisions, complementary to (not a
# replacement for) 48_second_round_refinement.R's automated per-region design.
#
# Per-run metrics come from score_iteration()'s agg("region")/agg("country")
# (hpc_common.R), written per iteration to results/<Crop>/subnational/ or
# .../national/<run_id>.csv - already POOLED WITHIN each unit (not mixed
# across units), same "no spatial pooling artifact" property throughout.
#
# The observed year range/coverage is NOT in those per-run files (agg() only
# tracks a COUNT of years, not which ones) and does not depend on which run
# you're looking at - it's a property of what observed data exists for that
# unit, so it's computed once, directly from the observations file.
#
#   Rscript scripts/51_regional_validation_report.R <PKG_ROOT> [crops] [--top=10] [--level=region|country] [--results-dir=results]

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/51_regional_validation_report.R <PKG_ROOT> [crops] [--top=10] [--level=region|country] [--results-dir=results]")
PKG_ROOT <- normalizePath(pos[1])
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL
top_arg <- grep("^--top=", args, value = TRUE)
TOP_N <- if (length(top_arg)) as.integer(sub("^--top=", "", top_arg[1])) else 10L
level_arg <- grep("^--level=", args, value = TRUE)
LEVEL <- if (length(level_arg)) sub("^--level=", "", level_arg[1]) else "region"
if (!LEVEL %in% c("region", "country")) stop("--level must be 'region' or 'country', got: ", LEVEL)
# region -> subnational/ files, unit = admin-1 (adm$region); country -> national/
# files, unit = admin-0 (adm$country_shp, matching the shapefile's COUNTRY field).
SUBDIR   <- if (LEVEL == "region") "subnational" else "national"
ADM_COL  <- if (LEVEL == "region") "region" else "country_shp"
# --results-dir (2026-08-28 request): read from round-2's results2/ instead
# of round-1's results/ - RELATIVE to PKG_ROOT, same convention as the
# RESULTS_DIR env var hpc_common.R itself uses. Output also lands under
# this same directory, so round-1 and round-2 reports never collide.
rd_arg <- grep("^--results-dir=", args, value = TRUE)
RESULTS_DIR <- if (length(rd_arg)) sub("^--results-dir=", "", rd_arg[1]) else "results"

source(file.path(PKG_ROOT, "scripts", "hpc_ranking.R"))
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)
OBS_CROP <- c(Maize = "Maize", Rice = "Rice", Cassava = "Cassava", PearlMillet = "Millet", Sorghum = "Sorghum")
Y0 <- 1979L; Y1 <- 2019L

adm <- utils::read.csv(file.path(PKG_ROOT, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE)
obs_file <- Sys.getenv("OBS_FILE", "observations_dedup.csv")
obs_all <- utils::read.csv(file.path(PKG_ROOT, "inputs", "obs", obs_file), stringsAsFactors = FALSE)

OUT_DIR <- file.path(PKG_ROOT, RESULTS_DIR)

for (crop in CROPS) {
  # ---- observed year coverage per unit - independent of any run -----------
  # is.finite() alone does NOT exclude a literal 0 (or -99/-999) - this
  # codebase's convention (flag_outliers(), hpc_common.R) treats yield <= 0
  # as a MISSING-DATA SENTINEL, not a genuine zero-yield observation, so a
  # grid-year using 0 as a placeholder must be excluded from the year-
  # coverage count here too (2026-08-25 request).
  o <- obs_all[obs_all$Year >= Y0 & obs_all$Year <= Y1 & is.finite(obs_all$yield) & obs_all$yield > 0 &
              obs_all$Crop == OBS_CROP[[crop]], ]
  o$unit <- adm[[ADM_COL]][match(o$GridID, adm$GridID)]
  o <- o[!is.na(o$unit), ]
  if (!nrow(o)) { message(sprintf("%-12s no observations found - skipping", crop)); next }
  cov <- do.call(rbind, lapply(split(o, o$unit), function(z) data.frame(
    unit = z$unit[1], obs_year_from = min(z$Year), obs_year_to = max(z$Year),
    obs_n_years = length(unique(z$Year)), obs_n_grids = length(unique(z$GridID)), stringsAsFactors = FALSE)))
  names(cov)[names(cov) == "unit"] <- LEVEL

  # ---- domain-wide eligibility gate (unchanged - years + phenology) -------
  d <- file.path(PKG_ROOT, RESULTS_DIR, crop)
  dom <- read_all(file.path(d, "summary_task"), "^summary_task[0-9]+_core[0-9]+[.]csv$")
  if (is.null(dom)) { message(sprintf("%-12s no %s/%s/summary_task/ yet - skipping", crop, RESULTS_DIR, crop)); next }
  dom <- eligible_runs(dom, crop)
  if (!nrow(dom)) { message(sprintf("%-12s 0 runs eligible - skipping", crop)); next }

  # ---- per-unit, per-run metrics (already pooled WITHIN each unit) --------
  sub <- read_all(file.path(d, SUBDIR), "[.]csv$")
  if (is.null(sub)) { message(sprintf("%-12s no %s/%s/%s/ files yet - skipping", crop, RESULTS_DIR, crop, SUBDIR)); next }
  names(sub)[names(sub) == "unit"] <- LEVEL
  sub <- sub[sub$run_id %in% dom$run_id, ]
  keep <- Reduce(`&`, lapply(names(COMPOSITE_WEIGHTS), function(m) is.finite(sub[[m]])))
  sub <- sub[keep, ]
  if (!nrow(sub)) { message(sprintf("%-12s no %s-run has all 7 metrics finite - skipping", crop, LEVEL)); next }

  top_rows <- do.call(rbind, lapply(split(sub, sub[[LEVEL]]), function(z) {
    tmp <- z[, names(COMPOSITE_WEIGHTS), drop = FALSE]
    z$composite_score <- round(composite_score(tmp), 4)
    z <- z[order(z$composite_score), ]
    z[seq_len(min(TOP_N, nrow(z))), ]
  }))
  top_rows$rank <- ave(top_rows$composite_score, top_rows[[LEVEL]], FUN = function(x) seq_along(x))
  top_rows <- merge(top_rows, cov, by = LEVEL, all.x = TRUE)
  top_rows <- top_rows[order(top_rows[[LEVEL]], top_rows$rank), ]

  out_cols <- c(LEVEL, "rank", "run_id", "composite_score", "obs_year_from", "obs_year_to", "obs_n_years",
               "obs_n_grids", "n", "n_years", "R2", "r", "d", "RMSE", "MAE", "nRMSE", "NSE", "PBIAS", "pct_within_30")
  top_rows <- top_rows[, intersect(out_cols, names(top_rows))]
  out_f <- file.path(OUT_DIR, sprintf("%s_%s_validation_top%d.csv", crop, LEVEL, TOP_N))
  utils::write.csv(top_rows, out_f, row.names = FALSE)

  # concise console view: just each unit's #1 (full top-N detail is in the CSV)
  best <- top_rows[top_rows$rank == 1, ]
  best <- best[order(best$composite_score), ]
  cat(sprintf("\n=== %s: %d %s(s), best run per %s (full top %d -> %s) ===\n", crop, nrow(best), LEVEL, LEVEL, TOP_N, out_f))
  print(best[, intersect(c(LEVEL, "obs_year_from", "obs_year_to", "obs_n_years", "run_id",
                          "R2", "r", "d", "RMSE", "NSE", "pct_within_30"), names(best))], row.names = FALSE)
}
