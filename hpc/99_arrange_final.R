# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-30
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/99_arrange_final.R
# =============================================================================
# FINAL ARRANGEMENT ON THE CLUSTER + PATH DATABASE. Builds one folder, WA_final_cluster/, that presents ALL data of the project in
# the order of the work, with readable names, and a path table that says for every dataset what it is and where it is:
#
#   WA_final_cluster/                    (2026-11-08: two halves, one per sowing type)
#     A_fixed_sowing_date/                 calibrated fixed sowing date per province: sections 1-4 below
#     B_automatic_sowing_date/             automatic sowing per grid cell (best of 18 settings around the FAO date):
#       1_calibration_W5E5/                2026-11-13: the SAME sections as A: 1a every tuning run (18 settings x province, with Summary.OUT),
#                                          1b rasters per setting + chosen setting per cell, 1c accuracy per run, 1d design, 1e best parameters +
#                                          best setting per cell (79_autosow_rasters.R makes 1b, 1c and the W5E5 rasters)
#       2_W5E5_best_parameters/            W5E5 run with the best setting per cell: <Crop>/, rasters_final/, validation/, summary_out/, sowing_check/
#       3_scenarios_MIROC6/<run>/...       standard (incl. w5e5), historicalLowCO2, adapt_irr, adapt_fert_L2, adapt_both_L2,
#                                          adapt_sowing (highest-yield setting per cell); same layout as A
#       4_report_databases/<run>/          report databases of these runs
#     README.txt
#     DATA_PATHS.xlsx / DATA_PATHS.csv     one row per DATASET (folder): level, dataset, description, arranged path, cluster path,
#                                          number of files, size, file name pattern  <- the table to share
#     ALL_FILES.csv.gz                     one row per FILE (every table and raster) with its cluster path
#     BEST_PARAMETERS_all_crops.csv        the best parameter set of every province and crop, out of all calibration rounds
#     1_calibration_W5E5/
#       1a_calibration_csv/<round>/<Crop>/       every calibration run of the round: summary_task*.csv (one row per run with its
#                                                coefficients and accuracy) and the per-run tables grid/, subnational/, national/
#       1b_calibration_rasters/<round>/          rasters of the round (best run per province and the simulated yield)
#       1c_accuracy_database/<Crop>/             accuracy of EVERY run of every round (R2, r, d, NSE, MAE, RMSE, nRMSE, PBIAS),
#                                                overall (<round>_run_accuracy.csv) and per province (<round>_run_province_accuracy.csv)
#       1d_calibration_design/                   the calibration databases (all candidate runs) and the best-per-province tables
#       1e_best_parameters/<Crop>_final_run_db.csv   best set per province, used by every later simulation
#     2_W5E5_best_parameters/                   simulation with the best parameters and W5E5 weather, 1979-2017: validation tables
#                                                (simulated and observed yield, accuracy by cell, province, country) and rasters
#     3_scenarios_MIROC6/<run>/<scenario>/
#       tables/<realization>/<Crop>_simulated_grid_year.csv.gz
#       rasters/realizations/<realization>/     yearly stack, long-term mean, number of valid years
#       rasters/ensemble/                       ensemble mean and spread
#     3_scenarios_MIROC6/<run>/difference_rasters/   historical minus hist-nat
#     4_report_databases/                      one csv.gz per run, crop and scenario + CATALOGUE.xlsx
#
# Runs: standard (factual = historical, counterfactual = hist-nat, W5E5; all five crops, rice = the recalibrated rice),
# historicalLowCO2 (historical weather with CO2 284 ppm), adapt_irr, adapt_fert_L2, adapt_both_L2, sow_m20, sow_m10, sow_p10, sow_p20.
# The tree is made of RELATIVE SYMBOLIC LINKS: nothing is moved, copied or deleted and the tree takes no space; only the path
# tables and BEST_PARAMETERS_all_crops.csv are real files. Rerunning adds what is new.
#
#   Rscript scripts/99_arrange_final.R <PKG_ROOT> [--out=WA_final_cluster] [--extra-rounds=results_x,...] [--dry-run]
suppressMessages(library(data.table))
args <- commandArgs(trailingOnly = TRUE); pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/99_arrange_final.R <PKG_ROOT> [--out=WA_final_cluster] [--dry-run]")
getarg <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
PKG <- normalizePath(pos[1]); OUT <- file.path(PKG, getarg("out", "WA_final_cluster")); DRY <- "--dry-run" %in% args
FX <- file.path(OUT, "A_fixed_sowing_date"); AU <- file.path(OUT, "B_automatic_sowing_date")    # 2026-11-08: one half per sowing type
AUTOSET <- getarg("autosow-set", "window_fao")                                                  # window tuning set of the automatic sowing
CROPS <- c("Maize", "Rice", "Sorghum", "PearlMillet", "Cassava")
log_msg <- function(...) { cat(format(Sys.time(), "%H:%M:%S"), sprintf(...), "\n"); flush.console() }
links <- list(); L <- function(target, link) if (file.exists(target)) links[[length(links) + 1L]] <<- data.table(target = target, link = link)
ds <- list()                                   # one row per dataset (folder) for DATA_PATHS
D <- function(level, dataset, description, link, target, pattern = "", crops = "") ds[[length(ds) + 1L]] <<- data.table(level, dataset, description, arranged_path = link, cluster_path = target, file_pattern = pattern, crops = crops)   # crops: only these crops of the folder are shown

# every file under a folder: path and size (GNU find is fast for millions of files; R as fallback)
list_files <- function(d) {
  if (!dir.exists(d)) return(data.table(path = character(0), bytes = numeric(0)))
  out <- tryCatch(suppressWarnings(system2("find", c(shQuote(d), "-type", "f", "-printf", shQuote("%p\t%s\n")), stdout = TRUE, stderr = FALSE)), error = function(e) character(0))
  if (length(out) && grepl("\t", out[1])) { x <- tstrsplit(out, "\t", fixed = TRUE); return(data.table(path = x[[1]], bytes = as.numeric(x[[2]]))) }
  f <- list.files(d, recursive = TRUE, full.names = TRUE); data.table(path = f, bytes = file.size(f))
}

# ---- 1 calibration ----------------------------------------------------------------------------------------------------------
# calibration rounds: explicit list of the round folders of this project (test and diagnostic folders are left out)
ROUNDS <- c(results = "round1_all_runs", results2 = "round2_refinement", results_final = "round2_best_per_province",
            results_lit = "round3plus_literature_range", results_literature = "literature_screen",
            results_lit_irr = "rice_irrigated", results_lit_irr_160mm = "rice_irrigated_160mm",
            results_lit_allbundsupp = "rice_all_bunds_supplement", results_lit_alloc = "rice_practice_allocated",
            results_lit_old_20261007_123153 = "superseded_literature_20261007")
ROUND_TXT <- c(round1_all_runs = "round 1: every candidate run of the calibration database (full sweep)",
               round2_refinement = "round 2: refinement around the best round-1 runs of each province",
               round2_best_per_province = "round 2: best run per province (finalized)",
               round3plus_literature_range = "rounds 3 and later: refinement with every coefficient inside the published range",
               literature_screen = "screen of the runs against the published coefficient ranges",
               rice_irrigated = "rice: recalibration with supplemental irrigation", rice_irrigated_160mm = "rice: recalibration with 160 mm supplemental irrigation",
               rice_all_bunds_supplement = "rice: recalibration with field bunds and supplement in every province",
               rice_practice_allocated = "rice: recalibration with the water practice allocated per province (used for the final rice)",
               superseded_literature_20261007 = "SUPERSEDED: earlier literature rounds, replaced by round3plus_literature_range")
extra <- trimws(strsplit(getarg("extra-rounds", ""), ",")[[1]]); extra <- extra[nzchar(extra)]          # --extra-rounds=folder1,folder2
for (e in extra) if (!e %in% names(ROUNDS)) ROUNDS[[e]] <- sub("^results_?", "", e)
ROUNDS <- ROUNDS[dir.exists(file.path(PKG, names(ROUNDS)))]
log_msg("calibration round folders: %s", paste(sprintf("%s (%s)", names(ROUNDS), ROUNDS), collapse = ", "))
C1 <- file.path(FX, "1_calibration_W5E5")
for (rdn in names(ROUNDS)) { d <- file.path(PKG, rdn); rl <- ROUNDS[[rdn]]; txt <- if (rl %in% names(ROUND_TXT)) ROUND_TXT[[rl]] else rl
  lvl <- if (grepl("^superseded", rl)) "1 calibration (W5E5), superseded" else "1 calibration (W5E5)"
  crop_dirs <- intersect(CROPS, list.dirs(d, recursive = FALSE, full.names = FALSE))
  if (length(crop_dirs)) {
    for (cr in crop_dirs) { lk <- file.path(C1, "1a_calibration_csv", rl, cr); L(file.path(d, cr), lk)
      D(lvl, sprintf("calibration runs, %s, %s", rl, cr),
        paste0(txt, ". Per run: coefficients and accuracy (R2, r, d, NSE, MAE, RMSE, nRMSE, PBIAS) in summary_task*.csv; simulated and observed yield per run in grid/, subnational/, national/"),
        lk, file.path(d, cr), "summary_task*.csv; grid/; subnational/; national/") }
    for (x in setdiff(list.dirs(d, recursive = FALSE, full.names = FALSE), c(crop_dirs, grep("^rasters", list.dirs(d, recursive = FALSE, full.names = FALSE), value = TRUE)))) {
      lk <- file.path(C1, "1a_calibration_csv", rl, x); L(file.path(d, x), lk)
      D(lvl, sprintf("calibration runs, %s, %s", rl, x), paste0(txt, ". Sub-folder ", x), lk, file.path(d, x), "") }
  } else {                                                          # rounds stored in their own sub-structure: link the whole folder
    lk <- file.path(C1, "1a_calibration_csv", rl); L(d, lk)
    D(lvl, sprintf("calibration runs, %s", rl), paste0(txt, ". Per run: coefficients, accuracy and simulated yield (sub-folders by round and crop)"), lk, d, "") }
  for (rr in list.dirs(d, recursive = FALSE, full.names = TRUE)) if (grepl("^rasters", basename(rr))) {
    lk <- file.path(C1, "1b_calibration_rasters", rl, basename(rr)); L(rr, lk)
    D(lvl, sprintf("calibration rasters, %s (%s)", rl, basename(rr)), paste0(txt, ". GeoTIFF: yield of the best run per province by year and its mean"), lk, rr, "<Crop>/<Crop>_*.tif") }
}
if (dir.exists(file.path(PKG, "accuracy_database"))) for (cr in CROPS) if (dir.exists(file.path(PKG, "accuracy_database", cr))) {
  lk <- file.path(C1, "1c_accuracy_database", cr); L(file.path(PKG, "accuracy_database", cr), lk)
  D("1 calibration (W5E5)", sprintf("accuracy of every calibration run, %s", cr),
    "one row per run of every round with its coefficients and accuracy over all grids (R2, r, d, NSE, MAE, RMSE, nRMSE, PBIAS), and one row per run and province",
    lk, file.path(PKG, "accuracy_database", cr), "<round>_run_accuracy.csv; <round>_run_province_accuracy.csv") }
if (dir.exists(file.path(PKG, "calibration_db"))) {      # 2026-11-13: item by item, without autoplant/ (that belongs to B_automatic_sowing_date)
  for (x in setdiff(list.files(file.path(PKG, "calibration_db")), "autoplant")) L(file.path(PKG, "calibration_db", x), file.path(C1, "1d_calibration_design", x))
  D("1 calibration (W5E5)", "calibration databases and best-per-province tables", "candidate runs of each crop (coefficients, fertiliser, sowing offset), rice practice allocation, best set per province of each round",
    file.path(C1, "1d_calibration_design"), file.path(PKG, "calibration_db"), "<Crop>_calibration_db.csv; lit*/<Crop>_*_best_per_region.csv") }
best <- list()
for (cr in CROPS) { f <- file.path(PKG, "calibration_db", sprintf("%s_final_run_db.csv", cr)); if (!file.exists(f)) next
  lk <- file.path(C1, "1e_best_parameters", basename(f)); L(f, lk)
  D("1 calibration (W5E5)", sprintf("best parameters, %s", cr), "best parameter set of each province out of all rounds (one row per province), used by every later simulation", lk, f, basename(f))
  b <- fread(f, colClasses = list(character = "run_id")); b[, crop := cr]; best[[cr]] <- b }

# ---- 2 W5E5 with the best parameters --------------------------------------------------------------------------------------------
F2 <- file.path(PKG, "results_finalrun")
if (dir.exists(F2)) { for (x in list.dirs(F2, recursive = FALSE, full.names = TRUE)) { lk <- file.path(FX, "2_W5E5_best_parameters", basename(x)); L(x, lk)
    D("2 W5E5 with best parameters", sprintf("W5E5 final run: %s", basename(x)),
      if (grepl("valid", basename(x))) "simulated and observed yield per cell and year (<Crop>_grid_year_sim_obs.csv) and accuracy by cell, province, country and domain" else "GeoTIFF per crop: yield by year and long-term mean",
      lk, x, if (grepl("valid", basename(x))) "<Crop>_grid_year_sim_obs.csv; validation_<scale>_<actual|detrended>.csv" else "<Crop>/<Crop>_*.tif") } }

# ---- 3 scenarios ------------------------------------------------------------------------------------------------------------------
# 2026-11-08: ONE folder per run with all five crops together, as in the final calibration. The fixed-date standard run takes its rice
# from the recalibrated rice run (results_scen_clean_rice2; the rice of results_scen_clean is the old one and is left out). Cassava keeps
# its fixed planting date in every run; an automatic-sowing run without cassava (adapt_sowing) shows the cassava of its fixed-date run.
# When all crops of a scenario come from one folder the whole folder is linked; otherwise each crop (tables) or file (rasters) is linked.
RUNS <- c(results_scen_clean = "standard", results_scen_co2_284 = "historicalLowCO2",
          results_scen_adapt_irr = "adapt_irr", results_scen_adapt_fert_L2 = "adapt_fert_L2", results_scen_adapt_both_L2 = "adapt_both_L2",
          results_scen_sow_m20 = "sow_m20", results_scen_sow_m10 = "sow_m10", results_scen_sow_p10 = "sow_p10", results_scen_sow_p20 = "sow_p20")
RUNS <- RUNS[dir.exists(file.path(PKG, names(RUNS)))]
RUNS_AUTO <- c(results_scen_autosow_std = "standard", results_scen_autosow_co2_284 = "historicalLowCO2", results_scen_autosow_adapt_irr = "adapt_irr",
               results_scen_autosow_adapt_fert_L2 = "adapt_fert_L2", results_scen_autosow_adapt_both_L2 = "adapt_both_L2", results_scen_adapt_autosow = "adapt_sowing")
RUNS_AUTO <- RUNS_AUTO[dir.exists(file.path(PKG, names(RUNS_AUTO)))]
RICE2 <- file.path(PKG, "results_scen_clean_rice2")
FIXED_OF <- c(standard = "results_scen_clean", historicalLowCO2 = "results_scen_co2_284", adapt_irr = "results_scen_adapt_irr",
              adapt_fert_L2 = "results_scen_adapt_fert_L2", adapt_both_L2 = "results_scen_adapt_both_L2", adapt_sowing = "results_scen_clean")
SL <- function(run, sc) { s <- c(historicalssp245 = "historical_factual", `hist-nat` = "hist-nat_counterfactual", w5e5 = "w5e5")[[sc]]
  if (run == "historicalLowCO2" && sc == "historicalssp245") "historicalLowCO2" else s }
RUN_TXT <- c(standard = "calibrated management (rice: recalibrated rice)", historicalLowCO2 = "historical weather with CO2 fixed at 284 ppm",
             adapt_irr = "adaptation: supplemental irrigation", adapt_fert_L2 = "adaptation: nitrogen L2",
             adapt_both_L2 = "adaptation: irrigation + nitrogen", sow_m20 = "sowing 20 days earlier", sow_m10 = "sowing 10 days earlier", sow_p10 = "sowing 10 days later", sow_p20 = "sowing 20 days later",
             adapt_sowing = "adaptation: automatic sowing with the highest-yield setting of each cell")
has_crop <- function(root, sc, cr) length(Sys.glob(file.path(root, sc, "*", cr))) > 0
src_of <- function(side, rn, root, sc, cr) {          # folder that gives crop cr in scenario sc of run rn (NA = none)
  if (side == "A" && rn == "standard" && cr == "Rice" && dir.exists(RICE2)) return(if (has_crop(RICE2, sc, cr)) RICE2 else NA_character_)
  if (has_crop(root, sc, cr)) return(root)
  if (side == "B" && cr == "Cassava" && rn %in% names(FIXED_OF)) { f <- file.path(PKG, FIXED_OF[[rn]]); if (has_crop(f, sc, cr)) return(f) }
  NA_character_ }
crop_items <- function(d, cr) { if (!dir.exists(d)) return(character(0))   # files or folders of crop cr in a raster folder
  x <- list.files(d, full.names = TRUE); x[basename(x) == cr | startsWith(basename(x), paste0(cr, "_"))] }
SIDES <- list(list(id = "A", base = FX, runs = RUNS, txt = "fixed sowing date"), list(id = "B", base = AU, runs = RUNS_AUTO, txt = "automatic sowing per grid cell"))
for (SD in SIDES) { C3 <- file.path(SD$base, "3_scenarios_MIROC6")
for (rd in names(SD$runs)) { rn <- SD$runs[[rd]]; root <- file.path(PKG, rd); RT <- sprintf("%s (%s)", RUN_TXT[[rn]], SD$txt)
  for (sc in c("historicalssp245", "hist-nat")) { sl <- SL(rn, sc)          # 2026-11-13: only the MIROC6 scenarios here; W5E5 below, without realization levels
    src <- vapply(CROPS, function(cr) src_of(SD$id, rn, root, sc, cr), ""); src <- src[!is.na(src)]; if (!length(src)) next
    present <- CROPS[vapply(CROPS, function(cr) has_crop(root, sc, cr), TRUE)]
    whole <- all(src == root) && setequal(names(src), present)
    lt <- file.path(C3, rn, sl, "tables")
    if (whole) { L(file.path(root, sc), lt)
      for (kind in c("realizations", "ensemble")) L(file.path(root, "rasters", kind, sc), file.path(C3, rn, sl, "rasters", kind))
    } else for (cr in names(src)) { s0 <- src[[cr]]
      for (re in list.dirs(file.path(s0, sc), recursive = FALSE, full.names = FALSE)) L(file.path(s0, sc, re, cr), file.path(lt, re, cr))
      rr <- file.path(s0, "rasters", "realizations", sc)
      for (re in list.dirs(rr, recursive = FALSE, full.names = FALSE)) for (f in crop_items(file.path(rr, re), cr)) L(f, file.path(C3, rn, sl, "rasters", "realizations", re, basename(f)))
      for (f in crop_items(file.path(s0, "rasters", "ensemble", sc), cr)) L(f, file.path(C3, rn, sl, "rasters", "ensemble", basename(f))) }
    for (s0 in unique(src)) { crs <- names(src)[src == s0]; note <- if (whole) "" else sprintf(" [%s from %s]", paste(crs, collapse = ", "), basename(s0))
      D("3 scenarios", sprintf("%s, %s, %s: simulation tables%s", SD$txt, rn, sl, note), sprintf("%s; one table per realization and crop (GridID, Year, simulated yield, phenology)", RT),
        lt, file.path(s0, sc), "<realization>/<Crop>/<Crop>_simulated_grid_year.csv.gz", if (whole) "" else paste(crs, collapse = ","))
      for (kind in c("realizations", "ensemble")) { rr <- file.path(s0, "rasters", kind, sc); if (!dir.exists(rr)) next
        D("3 scenarios", sprintf("%s, %s, %s: rasters per %s%s", SD$txt, rn, sl, if (kind == "ensemble") "ensemble" else "realization", note),
          sprintf("%s; %s", RT, if (kind == "ensemble") "ensemble mean and spread by year, long-term ensemble mean" else "per realization: yearly stack, long-term mean, number of valid years"),
          file.path(C3, rn, sl, "rasters", kind), rr, if (kind == "ensemble") "<Crop>_ens_mean_<years>.tif; <Crop>_ens_sd_<years>.tif; <Crop>_ens_mean_longterm.tif" else "<realization>/<Crop>_yield_<years>.tif; <Crop>_yield_mean.tif",
          if (whole) "" else paste(crs, collapse = ",")) } } }
  # W5E5 (observed weather, one simulation, no realizations): the standard run's W5E5 is section 2 (2_W5E5_best_parameters); the other runs
  # get w5e5_observed_weather/tables/<Crop>/ and w5e5_observed_weather/rasters/<Crop>_yield_*.tif (2026-11-13: no realization or ensemble level)
  if (rn != "standard") { lw <- file.path(C3, rn, "w5e5_observed_weather")
    src <- vapply(CROPS, function(cr) src_of(SD$id, rn, root, "w5e5", cr), ""); src <- src[!is.na(src)]
    for (cr in names(src)) { s0 <- src[[cr]]
      L(file.path(s0, "w5e5", "w5e5", cr), file.path(lw, "tables", cr))
      for (f in crop_items(file.path(s0, "rasters", "realizations", "w5e5", "w5e5"), cr)) L(f, file.path(lw, "rasters", basename(f))) }
    for (s0 in unique(src)) { crs <- names(src)[src == s0]
      D("3 scenarios", sprintf("%s, %s, W5E5 observed weather%s", SD$txt, rn, if (all(src == root)) "" else sprintf(" [%s from %s]", paste(crs, collapse = ", "), basename(s0))),
        paste0(RT, "; W5E5 1979-2017, one simulation: tables per crop and rasters (yearly stack, long-term mean, valid years)"), lw, file.path(s0, "w5e5", "w5e5"),
        "tables/<Crop>/<Crop>_simulated_grid_year.csv.gz; rasters/<Crop>_yield_*.tif", paste(crs, collapse = ",")) } }
  # historical minus hist-nat: per crop from the folder that gives the historical tables
  src <- vapply(CROPS, function(cr) src_of(SD$id, rn, root, "historicalssp245", cr), ""); src <- src[!is.na(src)]
  dd <- file.path(root, "rasters", "ensemble", "difference"); ld <- file.path(C3, rn, "difference_rasters")
  if (length(src)) { present <- CROPS[vapply(CROPS, function(cr) has_crop(root, "historicalssp245", cr), TRUE)]
    whole <- all(src == root) && setequal(names(src), present)
    if (whole) L(dd, ld) else for (cr in names(src)) for (f in crop_items(file.path(src[[cr]], "rasters", "ensemble", "difference"), cr)) L(f, file.path(ld, basename(f)))
    for (s0 in unique(src)) { d0 <- file.path(s0, "rasters", "ensemble", "difference"); if (!dir.exists(d0)) next; crs <- names(src)[src == s0]
      D("3 scenarios", sprintf("%s, %s: historical minus hist-nat rasters%s", SD$txt, rn, if (whole) "" else sprintf(" [%s from %s]", paste(crs, collapse = ", "), basename(s0))),
        paste0(RT, "; ensemble-mean difference by year and long-term (kg/ha and %)"), ld, d0, "<Crop>_diff_*.tif", if (whole) "" else paste(crs, collapse = ",")) } }
}
}   # sides

# ---- 4 report databases, split by sowing type (2026-11-08) ---------------------------------------------------------------------------
# database_reports/<run>/<Crop>/: the fixed-date standard database already holds the recalibrated rice (98_build_report_database.R).
# An automatic-sowing database without cassava shows the cassava of its fixed-date run.
DBR <- file.path(PKG, "database_reports")
if (dir.exists(DBR)) {
  auto_db <- sub("^results_scen_", "", names(RUNS_AUTO))                           # autosow_std, autosow_co2_284, ..., adapt_autosow
  FIXED_DB <- c(autosow_std = "standard", autosow_co2_284 = "co2_284", autosow_adapt_irr = "adapt_irr", autosow_adapt_fert_L2 = "adapt_fert_L2",
                autosow_adapt_both_L2 = "adapt_both_L2", adapt_autosow = "standard")
  DBNAME <- c(autosow_std = "standard", autosow_co2_284 = "co2_284", autosow_adapt_irr = "adapt_irr", autosow_adapt_fert_L2 = "adapt_fert_L2",   # 2026-11-13: same names as in A
              autosow_adapt_both_L2 = "adapt_both_L2", adapt_autosow = "adapt_sowing")
  for (x in list.dirs(DBR, recursive = FALSE, full.names = FALSE)) { if (grepl("_old", x) || x %in% c("clean_rice2", "combined")) next
    au <- x %in% auto_db || grepl("autosow", x); lk <- file.path(if (au) AU else FX, "4_report_databases", if (au && x %in% names(DBNAME)) DBNAME[[x]] else x)
    have <- intersect(CROPS, list.dirs(file.path(DBR, x), recursive = FALSE, full.names = FALSE))
    fb <- if (au && !"Cassava" %in% have && x %in% names(FIXED_DB)) file.path(DBR, FIXED_DB[[x]], "Cassava") else ""
    if (nzchar(fb) && dir.exists(fb)) { for (cr in have) L(file.path(DBR, x, cr), file.path(lk, cr)); L(fb, file.path(lk, "Cassava"))
      D("4 report databases", sprintf("report database, run %s (automatic sowing) [Cassava from %s]", x, FIXED_DB[[x]]),
        "Cassava: fixed planting date, from the fixed-date database of the same run", lk, fb, "<Crop>_grid_year_<scenario>.csv.gz", "Cassava") }
    else L(file.path(DBR, x), lk)
    D("4 report databases", sprintf("report database, run %s (%s)", x, if (au) "automatic sowing" else "fixed sowing date"),
      "one csv.gz per crop and scenario: GridID, Yield (kg/ha), scenario, gcm, crop, year", lk, file.path(DBR, x), "<Crop>/<Crop>_grid_year_<scenario>.csv.gz") }
  if (dir.exists(file.path(DBR, "combined"))) {    # 2026-11-13: one database of all runs, scenarios and BOTH sowing types (98b): once, at the top
    lk <- file.path(OUT, "ALL_SIMULATIONS_database"); L(file.path(DBR, "combined"), lk)
    D("4 report databases", "ONE database of all simulations (both sowing types, all runs and scenarios)",
      "columns sowing_type, run, adaptation, irrigation, nitrogen, sowing_rule, sowing_shift_days, co2, scenario, forcing, gcm, realization, crop, country, province, GridID, lon, lat, year, yield_kg_ha, sowing_doy; per realization, ensemble statistics per cell, and per country (COLUMNS.csv)",
      lk, file.path(DBR, "combined"), "ALL_SIMULATIONS_grid_year_realization.csv.gz; ALL_SIMULATIONS_grid_year_ensemble.csv.gz; ALL_SIMULATIONS_country_year.csv") }
  for (f in c("CATALOGUE.xlsx", "CATALOGUE.csv", "database_summary.csv")) if (file.exists(file.path(DBR, f))) for (b in c(FX, AU)) {
    lk <- file.path(b, "4_report_databases", f); L(file.path(DBR, f), lk)
    D("4 report databases", sprintf("%s (all runs, both sowing types)", f), "catalogue of every simulation table and raster folder of all runs", lk, file.path(DBR, f), f) }
}

# ---- B 1 calibration of the automatic sowing: SAME sections as A (2026-11-13) ------------------------------------------------------------
# The crop parameters are those of A; only the sowing is calibrated: every province run with each of the 18 settings (depth 5/10 cm x soil
# water 10/20/40 % x window +/-10/20/25 days around the FAO date) on W5E5, and the setting with the highest R2 chosen per grid cell.
B1 <- file.path(AU, "1_calibration_W5E5"); TRL <- sprintf("%s_18_settings", AUTOSET); TR <- file.path(PKG, "results_autoplant", AUTOSET)
TTXT <- "sowing-window tuning on W5E5 1979-2017: every province with each of the 18 settings (depth 5/10 cm x soil water 10/20/40 % x window +/-10/20/25 days around the FAO date)"
for (cr in setdiff(CROPS, "Cassava")) { d <- file.path(TR, cr); if (!dir.exists(d)) next
  lk <- file.path(B1, "1a_calibration_csv", TRL, cr); L(d, lk)
  D("1 calibration (automatic sowing)", sprintf("calibration runs, %s, %s", TRL, cr),
    paste0(TTXT, ". Run name WIN_<province>_d<depth>_t<soil water>_h<half window>_p<shift>. Per run: accuracy in summary_task*.csv; simulated and observed yield in grid/, subnational/, national/; DSSAT Summary.OUT of every run in summary_out/<run>/; cell/ = choice per grid cell (CELL_AUTOSOW_<Crop>.csv, CELL_WINDOW_SUMMARY.txt, cross-validation)"),
    lk, d, "summary_task*.csv; grid/; subnational/; national/; summary_out/WIN_*/Summary.OUT; cell/") }
d <- file.path(TR, "rasters")                                                    # scripts/79_autosow_rasters.R --parts=tuning
if (dir.exists(d)) { lk <- file.path(B1, "1b_calibration_rasters", TRL); L(d, lk)
  D("1 calibration (automatic sowing)", sprintf("calibration rasters, %s", TRL), paste0(TTXT, ". GeoTIFF per crop and setting: yearly stack, long-term mean, number of valid years; chosen_setting/ = the setting chosen for every cell"),
    lk, d, "<Crop>/<setting>/<Crop>_yield_*.tif; <Crop>/chosen_setting/<Crop>_chosen_*.tif") }
d <- file.path(TR, "accuracy")                                                   # scripts/79_autosow_rasters.R --parts=accuracy
if (dir.exists(d)) for (cr in setdiff(CROPS, "Cassava")) { fs <- list.files(d, pattern = sprintf("^%s_run_", cr), full.names = TRUE); if (!length(fs)) next
  for (f in fs) L(f, file.path(B1, "1c_accuracy_database", cr, basename(f)))
  D("1 calibration (automatic sowing)", sprintf("accuracy of every tuning run, %s", cr), "one row per province x setting run with its accuracy (R2, r, d, NSE, MAE, RMSE, nRMSE, PBIAS) and the setting (depth_cm, soil_water_pct, window_half_days, window_shift_days), overall and per province",
    file.path(B1, "1c_accuracy_database", cr), d, sprintf("%s_run_accuracy.csv; %s_run_province_accuracy.csv", cr, cr), cr) }
d <- file.path(PKG, "calibration_db", "autoplant")
if (dir.exists(d)) { lk <- file.path(B1, "1d_calibration_design"); L(d, lk)
  D("1 calibration (automatic sowing)", "calibration design of the automatic sowing", "run databases of the window tuning (<Crop>_<set>_db.csv: one row per province and setting) and of the earlier automatic-sowing tests, per-cell settings files",
    lk, d, "<Crop>_window_fao_db.csv; <Crop>_autosow_*_cells.csv") }
for (cr in CROPS) { f <- file.path(PKG, "calibration_db", sprintf("%s_final_run_db.csv", cr)); if (!file.exists(f)) next
  lk <- file.path(B1, "1e_best_parameters", basename(f)); L(f, lk)
  D("1 calibration (automatic sowing)", sprintf("best parameters, %s", cr), "best crop parameter set per province, the same as for the fixed sowing date (only the sowing differs)", lk, f, basename(f)) }
for (cr in setdiff(CROPS, "Cassava")) for (k in c(sprintf("%s_autosow_calib_cells.csv", cr), sprintf("%s_autosow_adapt_cells.csv", cr))) {
  f <- file.path(PKG, "calibration_db", "autoplant", k); if (!file.exists(f)) next
  lk <- file.path(B1, "1e_best_parameters", k); L(f, lk)
  D("1 calibration (automatic sowing)", sprintf("best sowing setting per cell, %s", k),
    if (grepl("_calib_", k)) "best sowing setting of every grid cell (highest R2), used by all automatic-sowing runs: GridID, depth ph2od, soil water ph2ol, window_half, win_shift, center"
    else "highest-yield sowing setting of every grid cell, used by the sowing adaptation run (adapt_sowing)", lk, f, k) }

# ---- B 2 W5E5 with the best parameters and the best setting per cell: SAME sections as A (2026-11-13) --------------------------------
# A takes these from results_finalrun; for B they come from the W5E5 part of the automatic-sowing standard run.
B2 <- file.path(AU, "2_W5E5_best_parameters"); W0 <- file.path(PKG, "results_scen_autosow_std")
for (cr in CROPS) { d <- file.path(W0, "w5e5", "w5e5", cr); if (!dir.exists(d)) next
  lk <- file.path(B2, cr); L(d, lk)
  D("2 W5E5 with best parameters (automatic sowing)", sprintf("W5E5 run with the best setting per cell: %s", cr),
    if (cr == "Cassava") "simulated yield per cell and year (cassava: fixed planting date)" else "simulated yield and phenology per cell and year, sown automatically with the best setting of each cell",
    lk, d, "<Crop>_simulated_grid_year.csv.gz") }
for (x in c("rasters_final", "validation")) { d <- file.path(W0, x); if (!dir.exists(d)) next      # rasters_final: scripts/79_autosow_rasters.R --parts=w5e5
  lk <- file.path(B2, x); L(d, lk)
  D("2 W5E5 with best parameters (automatic sowing)", sprintf("W5E5 run with the best setting per cell: %s", x),
    if (x == "validation") "simulated and observed yield per cell and year (<Crop>_grid_year_sim_obs.csv) and accuracy by cell, province, country and domain; compare_with_fixed_date.csv puts both sowing types side by side (all crops)"
    else "GeoTIFF per crop: yield by year (one file per year and the stack), long-term mean, number of valid years; <Crop>_grid_year.csv",
    lk, d, if (x == "validation") "<Crop>_grid_year_sim_obs.csv; validation_<scale>_<actual|detrended>.csv" else "<Crop>/<Crop>_yield_*.tif") }
for (sx in list(c("results_scen_autosow_std", "summary_out", "best-fit setting per cell (highest R2)"), c("results_scen_adapt_autosow", "summary_out_adapt_sowing", "highest-yield setting per cell"))) {
  d <- file.path(PKG, sx[1], "summary_out_best_setting"); if (!dir.exists(d)) next          # scripts/79_autosow_rasters.R --parts=summary
  lk <- file.path(B2, sx[2]); L(d, lk)
  D("2 W5E5 with best parameters (automatic sowing)", sprintf("DSSAT Summary.OUT of the W5E5 run, %s", sx[3]),
    "every Summary.OUT column for each grid cell and year with its chosen setting, taken from the tuning run of its province and setting; CHECK_against_W5E5_table.csv compares the yield with the W5E5 table of the run",
    lk, d, "<Crop>_best_setting_Summary.csv.gz; CHECK_against_W5E5_table.csv") }
d <- file.path(PKG, "results_autoplant", "sowing_check", basename(W0))
if (dir.exists(d)) { lk <- file.path(B2, "sowing_check"); L(d, lk)
  D("2 W5E5 with best parameters (automatic sowing)", "sowing check", "where in the window each W5E5 season was sown (first day, inside, last day = forced), by crop, setting and country", lk, d, "SOWING_CHECK.txt; sowing_check_*.csv") }
d <- file.path(PKG, "results_scen_adapt_autosow", "validation")
if (dir.exists(d)) { lk <- file.path(B2, "validation_adapt_sowing"); L(d, lk)
  D("2 W5E5 with best parameters (automatic sowing)", "W5E5 validation of the highest-yield setting (adapt_sowing)", "the same validation tables for the sowing adaptation run", lk, d, "<Crop>_grid_year_sim_obs.csv; validation_*.csv") }

DS <- rbindlist(ds); LK <- rbindlist(links)
log_msg("%d datasets, %d links", nrow(DS), nrow(LK))

# ---- counts per dataset and the file list ------------------------------------------------------------------------------------------
allf <- list()
for (i in seq_len(nrow(DS))) { t <- DS$cluster_path[i]
  x <- if (dir.exists(t)) list_files(t) else data.table(path = t, bytes = file.size(t))
  if (nzchar(DS$crops[i]) && nrow(x)) { cc <- strsplit(DS$crops[i], ",")[[1]]
    x <- x[grepl(paste0("(/(", paste(cc, collapse = "|"), ")/)|(/(", paste(cc, collapse = "|"), ")_[^/]*$)"), path)] }
  DS[i, `:=`(files = nrow(x), size_GB = round(sum(x$bytes, na.rm = TRUE) / 1e9, 3))]
  if (nrow(x)) allf[[i]] <- data.table(level = DS$level[i], dataset = DS$dataset[i], cluster_path = x$path,
                                       arranged_path = if (dir.exists(t)) paste0(DS$arranged_path[i], substring(x$path, nchar(t) + 1L)) else DS$arranged_path[i], size_MB = round(x$bytes / 1e6, 3))
  if (i %% 25 == 0) log_msg("  counted %d of %d datasets", i, nrow(DS)) }
AF <- rbindlist(allf)
DS[, sowing := fifelse(startsWith(arranged_path, AU), "automatic sowing date", "fixed sowing date")]
DS[, no := seq_len(.N)]; setcolorder(DS, c("no", "sowing", "level", "dataset", "description", "arranged_path", "cluster_path", "files", "size_GB", "file_pattern", "crops"))
log_msg("%s files, %.1f GB", format(nrow(AF), big.mark = ","), sum(DS$size_GB))
if (DRY) { print(DS[, .(no, dataset, files, size_GB)], nrows = 500); log_msg("(dry run) nothing written"); quit(save = "no") }

# ---- write the link tree (relative links), path tables, best parameters ---------------------------------------------------------
rel_target <- function(target, link) {
  a <- strsplit(normalizePath(dirname(link), mustWork = FALSE), "/")[[1]]; b <- strsplit(normalizePath(target), "/")[[1]]
  k <- 0; while (k < min(length(a), length(b)) && a[k + 1] == b[k + 1]) k <- k + 1
  paste(c(rep("..", length(a) - k), b[-seq_len(k)]), collapse = "/") }
dir.create(OUT, showWarnings = FALSE); n_new <- 0
through_link <- function(p) { while (nchar(p) > nchar(OUT)) { rl <- Sys.readlink(p); if (!is.na(rl) && nzchar(rl)) return(TRUE); p <- dirname(p) }; FALSE }
n_skip <- 0
for (i in seq_len(nrow(LK))) { lk <- LK$link[i]
  if (through_link(dirname(lk))) { n_skip <- n_skip + 1; next }       # an earlier tree linked the whole folder: never write into the results
  dir.create(dirname(lk), recursive = TRUE, showWarnings = FALSE)
  rl <- Sys.readlink(lk); if (file.exists(lk) || (!is.na(rl) && nzchar(rl))) next
  if (file.symlink(rel_target(LK$target[i], lk), lk)) n_new <- n_new + 1 }
log_msg("%d new links under %s", n_new, OUT)
if (n_skip) log_msg("WARNING: %d links skipped because a folder above them is a link from an earlier build: move the old %s aside and rerun", n_skip, OUT)
if (length(best)) { B <- rbindlist(best, fill = TRUE); setcolorder(B, c("crop", intersect(c("region", "country"), names(B))))
  fwrite(B, file.path(OUT, "BEST_PARAMETERS_all_crops.csv")); log_msg("BEST_PARAMETERS_all_crops.csv: %d provinces x crops", nrow(B))
  DS <- rbind(DS, data.table(no = nrow(DS) + 1L, sowing = "fixed sowing date", level = "1 calibration (W5E5)", dataset = "best parameters, all crops in one table",
    description = "best parameter set of every province and crop out of all calibration rounds (copy of the five <Crop>_final_run_db.csv)",
    arranged_path = file.path(OUT, "BEST_PARAMETERS_all_crops.csv"), cluster_path = file.path(OUT, "BEST_PARAMETERS_all_crops.csv"),
    files = 1L, size_GB = round(file.size(file.path(OUT, "BEST_PARAMETERS_all_crops.csv")) / 1e9, 4), file_pattern = "BEST_PARAMETERS_all_crops.csv", crops = ""), fill = TRUE) }
fwrite(DS, file.path(OUT, "DATA_PATHS.csv")); fwrite(AF, file.path(OUT, "ALL_FILES.csv.gz"))
if (requireNamespace("writexl", quietly = TRUE)) {
  LV <- DS[, .(datasets = .N, files = sum(files), size_GB = round(sum(size_GB), 2)), by = .(sowing, level)]
  writexl::write_xlsx(list(levels = LV, data_paths = DS), file.path(OUT, "DATA_PATHS.xlsx")) }
writeLines(c(
  "WA_final_cluster - West Africa DSSAT calibration and climate-scenario data (created by Ponraj, 2026-10-30; two sowing types 2026-11-08)",
  "",
  "DATA_PATHS.xlsx (or .csv): one row per dataset: what it is, its path in this tree (arranged_path) and on the cluster (cluster_path),",
  "number of files, size and the file name pattern. ALL_FILES.csv.gz lists every single file.",
  "ALL_SIMULATIONS_database/: ONE database of every simulation (both sowing types, all runs, adaptations and scenarios), per realization,",
  "as ensemble statistics per grid cell, and per country (small, opens in Excel); COLUMNS.csv explains every column.",
  "",
  "A_fixed_sowing_date/       calibrated fixed sowing date per province (sections 1-4 below)",
  "B_automatic_sowing_date/   automatic sowing per grid cell: the best of 18 settings (depth 5/10 cm, soil water 10/20/40 %, window",
  "                           +/-10/20/25 days around the FAO date) by R2 against the grid observations; sown on the first day in the window",
  "                           meeting the soil condition, else on the last day. Rice irrigated cells and cassava keep the fixed date;",
  "                           every run holds all five crops (adapt_sowing: cassava from the fixed-date standard run).",
  "  The same sections as A (below). 1_calibration_W5E5: 1a every tuning run (18 settings x province, with Summary.OUT),",
  "  1b rasters per setting and the chosen setting per cell, 1c accuracy, 1d design, 1e best parameters + best setting per cell.",
  "  2_W5E5_best_parameters: W5E5 run with the best setting per cell (<Crop>/, rasters_final/, validation/, summary_out/, sowing_check/).",
  "  3_scenarios_MIROC6/<run>   standard (incl. w5e5), historicalLowCO2, adapt_irr, adapt_fert_L2, adapt_both_L2, adapt_sowing",
  "  4_report_databases/<run>",
  "",
  "Inside A_fixed_sowing_date:",
  "1_calibration_W5E5/1a_calibration_csv/<round>/<Crop>   every calibration run: summary_task*.csv (coefficients + accuracy) and per-run tables",
  "1_calibration_W5E5/1b_calibration_rasters/<round>      rasters of each round",
  "1_calibration_W5E5/1c_accuracy_database/<Crop>         accuracy of every run of every round (R2, r, d, NSE, MAE, RMSE, nRMSE, PBIAS)",
  "1_calibration_W5E5/1d_calibration_design               calibration databases (candidate runs) and best-per-province tables",
  "1_calibration_W5E5/1e_best_parameters                  best parameter set per province, used by all later runs",
  "BEST_PARAMETERS_all_crops.csv                           the same, all crops in one table",
  "2_W5E5_best_parameters                                 simulation with the best parameters and W5E5 weather: validation tables and rasters",
  "3_scenarios_MIROC6/<run>/<scenario>/tables|rasters     historical_factual, hist-nat_counterfactual, historicalLowCO2, w5e5;",
  "                                                       runs standard (rice = recalibrated rice), historicalLowCO2, adapt_*, sow_*",
  "4_report_databases                                     one csv.gz per run, crop and scenario + CATALOGUE.xlsx",
  "",
  "Rasters: 0.5 degree, EPSG:4326, yield kg/ha (cassava fresh roots), NA = -9999. Realizations r1i1p1f1 to r50i1p1f1.",
  "The folders are links to the original result folders. /p/tmp is scratch storage (not backed up, cleaned after long inactivity)."),
  file.path(OUT, "README.txt"))
print(DS[, .(no, dataset, files, size_GB)], nrows = 500)
log_msg("done: %s (README.txt, DATA_PATHS.xlsx/.csv, ALL_FILES.csv.gz, BEST_PARAMETERS_all_crops.csv)", OUT)
