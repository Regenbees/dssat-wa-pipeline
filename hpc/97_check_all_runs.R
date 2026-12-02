# 97_check_all_runs.R - ONE CHECK OF ALL SCENARIO OUTCOMES (2026-10-26): are all tables there, are they complete and plausible,
# are the rasters there, and what are the effects of the adaptation measures and of the 284 ppm CO2 run.
#
#   Rscript scripts/97_check_all_runs.R <PKG_ROOT> [--out=<PKG_ROOT>/run_checks] [--first=50] [--reuse]
#   --reuse: take the per-table results from an earlier run_checks/tables.csv instead of reading all tables again (seconds)
#
# Runs checked (each only if its folder exists):
#   results_scen_clean          standard MIROC6 ensemble (rice there is the OLD rainfed rice)
#   results_scen_clean_rice2    standard MIROC6 ensemble, recalibrated rice
#   results_scen_co2_<ppm>      CO2 sensitivity
#   results_scen_adapt_<m>      adaptation measures (incl. w5e5)
#   results_scen_sow_<m|p><d>   sowing date shifted by -/+ d days from the calibrated date (incl. w5e5)
#   results_scen_autosow_*      the same runs with automatic sowing per grid cell (std, co2_284, adapt_irr, adapt_fert_L2, adapt_both_L2; incl. w5e5)
#   results_scen_adapt_autosow  automatic sowing with each cell's highest-yield setting (incl. w5e5)
# Writes under --out:
#   tables.csv          one row per expected table: found, rows, grids, years, share of valid seasons, mean yield, flag
#   summary.csv         one row per run x scenario x crop: expected, found, flagged, median grids, years, mean yield
#   effects.csv         adaptation measures and CO2 run against the standard run: mean yield and % change per crop and scenario
#   rasters.csv         realization rasters found per run, scenario and crop
# and prints a short report. Flags: MISSING (no table), EMPTY, FEW_GRIDS (< 90 % of the usual grid count of that crop and run),
# LOW_VALID (< 80 % of grid-years with yield > 0), YEARS (year range differs from the usual one of that crop and run).

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/97_check_all_runs.R <PKG_ROOT> [--out=...] [--first=50]")
getarg <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
PKG <- normalizePath(pos[1]); OUT <- getarg("out", file.path(PKG, "run_checks")); FIRST <- as.integer(getarg("first", "50"))
dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
REALS <- sprintf("r%di1p1f1", seq_len(FIRST))
HAVE_DT <- requireNamespace("data.table", quietly = TRUE); options(width = 220)
log_msg <- function(...) { cat(format(Sys.time(), "%H:%M:%S"), sprintf(...), "\n"); flush.console() }
rd <- function(f) tryCatch(if (HAVE_DT) as.data.frame(data.table::fread(f, select = c("GridID", "Year", "sim"), showProgress = FALSE))
                           else utils::read.csv(gzfile(f), stringsAsFactors = FALSE)[, c("GridID", "Year", "sim")], error = function(e) NULL)

# runs and the tables each one should have
runs <- list()
add_run <- function(dir, scen, crops, w5 = FALSE) if (dir.exists(file.path(PKG, dir))) runs[[dir]] <<- list(scen = scen, crops = crops, w5 = w5)
add_run("results_scen_clean", c("hist-nat", "historicalssp245"), CROPS)
add_run("results_scen_clean_rice2", c("hist-nat", "historicalssp245"), "Rice")
for (d in list.files(PKG, pattern = "^results_scen_(autosow_)?co2_[0-9]+$")) {   # also the automatic-sowing CO2 run (2026-11-05)
  sc <- intersect(c("hist-nat", "historicalssp245"), list.files(file.path(PKG, d)))
  add_run(d, if (length(sc)) sc else "historicalssp245", CROPS, dir.exists(file.path(PKG, d, "w5e5")))
}
for (d in list.files(PKG, pattern = "^results_scen_adapt_")) add_run(d, c("hist-nat", "historicalssp245"), CROPS, TRUE)
# automatic sowing per grid cell (2026-11-05): standard and adaptation runs, each with its own w5e5 folder
for (d in grep("_co2_", list.files(PKG, pattern = "^results_scen_autosow_"), value = TRUE, invert = TRUE)) add_run(d, c("hist-nat", "historicalssp245"), CROPS, TRUE)
for (d in list.files(PKG, pattern = "^results_scen_sow_[mp][0-9]+$")) add_run(d, c("hist-nat", "historicalssp245"), CROPS, TRUE)   # sowing-date shifts
runs <- runs[!grepl("_old", names(runs))]            # folders set aside (e.g. *_old_jan1start) are not checked (2026-11-05)
if (!length(runs)) stop("no results_scen_* folders found under ", PKG)
log_msg("runs: %s", paste(names(runs), collapse = ", "))

rows <- list()
REUSE <- any(args == "--reuse") && file.exists(file.path(OUT, "tables.csv"))
if (REUSE) log_msg("--reuse: per-table results from %s", file.path(OUT, "tables.csv"))
for (rn in if (REUSE) character(0) else names(runs)) {
  r <- runs[[rn]]
  exp <- expand.grid(realization = REALS, scenario = r$scen, crop = r$crops, stringsAsFactors = FALSE)
  if (r$w5) exp <- rbind(exp, data.frame(realization = "w5e5", scenario = "w5e5", crop = r$crops, stringsAsFactors = FALSE))
  log_msg("%s: %d tables expected", rn, nrow(exp))
  for (i in seq_len(nrow(exp))) {
    e <- exp[i, ]; f <- file.path(PKG, rn, e$scenario, e$realization, e$crop, sprintf("%s_simulated_grid_year.csv.gz", e$crop))
    x <- if (file.exists(f)) rd(f) else NULL
    ok <- if (!is.null(x)) is.finite(x$sim) & x$sim > 0 else logical(0)
    rows[[length(rows) + 1L]] <- data.frame(run = rn, scenario = e$scenario, realization = e$realization, crop = e$crop, found = file.exists(f),
      rows = if (is.null(x)) 0L else nrow(x), grids = if (is.null(x)) 0L else length(unique(x$GridID)),
      year_min = if (is.null(x) || !nrow(x)) NA else min(x$Year), year_max = if (is.null(x) || !nrow(x)) NA else max(x$Year),
      share_valid = if (length(ok)) round(mean(ok), 3) else NA, mean_yield = if (any(ok)) round(mean(x$sim[ok])) else NA, stringsAsFactors = FALSE)
  }
}
tab <- if (REUSE) { t0 <- utils::read.csv(file.path(OUT, "tables.csv"), stringsAsFactors = FALSE); t0$flag <- NULL; t0 } else do.call(rbind, rows)
# flags relative to the usual value of the same run and crop (W5E5 judged separately: other years)
key <- paste(tab$run, tab$crop, tab$scenario == "w5e5")
medg <- ave(tab$grids, key, FUN = function(v) stats::median(v[v > 0]))
mode_rng <- ave(paste(tab$year_min, tab$year_max), key, FUN = function(v) { v2 <- v[v != "NA NA"]; if (!length(v2)) "" else names(sort(table(v2), decreasing = TRUE))[1] })
tab$flag <- ifelse(!tab$found, "MISSING", ifelse(tab$rows == 0, "EMPTY", ifelse(tab$grids < 0.9 * medg, "FEW_GRIDS",
            ifelse(!is.na(tab$share_valid) & tab$share_valid < 0.8, "LOW_VALID", ifelse(paste(tab$year_min, tab$year_max) != mode_rng, "YEARS", "")))))
utils::write.csv(tab, file.path(OUT, "tables.csv"), row.names = FALSE)

summ <- do.call(rbind, lapply(split(tab, list(tab$run, tab$scenario, tab$crop), drop = TRUE), function(z) data.frame(run = z$run[1], scenario = z$scenario[1],
  crop = z$crop[1], expected = nrow(z), found = sum(z$found), flagged = sum(nzchar(z$flag)), flags = paste(unique(z$flag[nzchar(z$flag)]), collapse = " "),
  median_grids = stats::median(z$grids[z$grids > 0]), years = paste(stats::na.omit(unique(paste(z$year_min, z$year_max, sep = "-")))[1]),
  mean_valid = round(mean(z$share_valid, na.rm = TRUE), 3), mean_yield = round(mean(z$mean_yield, na.rm = TRUE)), stringsAsFactors = FALSE)))
summ <- summ[order(summ$run, summ$scenario, summ$crop), ]
utils::write.csv(summ, file.path(OUT, "summary.csv"), row.names = FALSE)

# rasters per realization
ras <- do.call(rbind, lapply(names(runs), function(rn) { rd0 <- file.path(PKG, rn, "rasters", "realizations"); if (!dir.exists(rd0)) return(NULL)
  f <- list.files(rd0, pattern = "_yield_mean\\.tif$", recursive = TRUE); if (!length(f)) return(NULL)
  p <- strsplit(f, "/"); d <- data.frame(scenario = vapply(p, `[`, "", 1), crop = sub("_yield_mean\\.tif$", "", vapply(p, function(v) v[length(v)], "")))
  a <- stats::aggregate(list(realizations_with_raster = rep(1L, nrow(d))), d, sum); cbind(run = rn, a) }))
if (!is.null(ras)) utils::write.csv(ras, file.path(OUT, "rasters.csv"), row.names = FALSE)

# effects against the standard run (standard: results_scen_clean, rice from results_scen_clean_rice2 when complete; W5E5: final run)
agg_mean <- function(d) { d <- d[is.finite(d$mean_yield), , drop = FALSE]                 # NULL when nothing finished yet
  if (!nrow(d)) NULL else stats::aggregate(mean_yield ~ scenario + crop, d, mean) }
stdm <- tab[tab$run == "results_scen_clean" & tab$crop != "Rice", ]
if ("results_scen_clean_rice2" %in% names(runs)) stdm <- rbind(stdm, tab[tab$run == "results_scen_clean_rice2", ])
std_mean <- agg_mean(stdm)
w5 <- do.call(rbind, lapply(CROPS, function(cr) { f <- file.path(PKG, "results_finalrun", "validation", sprintf("%s_grid_year_sim_obs.csv", cr))
  if (!file.exists(f)) return(NULL); x <- rd(f); if (is.null(x)) return(NULL); ok <- is.finite(x$sim) & x$sim > 0
  data.frame(scenario = "w5e5", crop = cr, mean_yield = mean(x$sim[ok])) }))
if (!is.null(w5)) std_mean <- rbind(std_mean, w5)
if (is.null(std_mean)) std_mean <- data.frame(scenario = character(0), crop = character(0), mean_yield = numeric(0))
eff <- do.call(rbind, lapply(setdiff(names(runs), c("results_scen_clean", "results_scen_clean_rice2")), function(rn) {
  m <- agg_mean(tab[tab$run == rn & tab$found, ]); if (is.null(m)) { log_msg("%s: no finished tables yet - no effects", rn); return(NULL) }
  m <- merge(m, std_mean, by = c("scenario", "crop"), suffixes = c("_run", "_standard")); if (!nrow(m)) return(NULL)
  data.frame(run = rn, m, change_pct = round(100 * (m$mean_yield_run / m$mean_yield_standard - 1), 1)) }))
if (!is.null(eff)) { eff$mean_yield_run <- round(eff$mean_yield_run); eff$mean_yield_standard <- round(eff$mean_yield_standard)
  eff <- eff[order(eff$run, eff$crop, eff$scenario), ]; utils::write.csv(eff, file.path(OUT, "effects.csv"), row.names = FALSE) }

# ---- report ----------------------------------------------------------------------------------------------------------------
cat("\n================ COMPLETENESS (tables found / expected; flagged tables) ================\n")
for (rn in names(runs)) { z <- summ[summ$run == rn, ]
  cat(sprintf("%-30s %4d / %4d tables   flagged %d%s\n", rn, sum(z$found), sum(z$expected), sum(z$flagged),
              if (any(nzchar(z$flags))) paste0("   (", paste(unique(unlist(strsplit(z$flags[nzchar(z$flags)], " "))), collapse = ", "), ")") else "")) }
bad <- tab[nzchar(tab$flag), ]
if (nrow(bad)) { cat(sprintf("\nflagged tables (first 25 of %d; all in %s):\n", nrow(bad), file.path(OUT, "tables.csv")))
  print(utils::head(bad[, c("run", "scenario", "realization", "crop", "flag", "grids", "share_valid", "year_min", "year_max")], 25), row.names = FALSE) }
cat("\n================ PER RUN, SCENARIO AND CROP ================\n")
print(summ[, c("run", "scenario", "crop", "found", "expected", "median_grids", "years", "mean_valid", "mean_yield")], row.names = FALSE)
if (!is.null(ras)) { cat("\n================ RASTERS PER REALIZATION (expected", FIRST, "per scenario and crop) ================\n"); print(ras, row.names = FALSE) }
if (!is.null(eff)) { cat("\n================ EFFECTS AGAINST THE STANDARD RUN (mean yield kg/ha, % change) ================\n")
  print(eff[, c("run", "crop", "scenario", "mean_yield_standard", "mean_yield_run", "change_pct")], row.names = FALSE) }
cat("\nfiles:", OUT, "\n")
