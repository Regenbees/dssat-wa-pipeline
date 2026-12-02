# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-26 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/96_build_data_index.R
# =============================================================================
# 96_build_data_index.R - INDEX of all data on the cluster (nothing is copied or combined: every per-run file stays where it is)
# plus an ACCURACY DATABASE of every calibration iteration. (2026-10-26)
#
#   Rscript scripts/96_build_data_index.R <PKG_ROOT> [--parts=validation,accuracy,index] [--crops=Maize,Rice,...]
#           [--index-dir=<PKG_ROOT>/DATA_INDEX] [--acc-dir=<PKG_ROOT>/accuracy_database] [--extra-roots=$WORK_BASE/miroc_weather_clean]
#
# validation  restores the W5E5 validation of ALL crops in results_finalrun/validation (77_final_validation.R; the rice-only final
#             run of 2026-10-24 had rewritten those tables with rice only): grid-year simulated + observed yield per crop (CSV),
#             accuracy by grid, province, country, domain.
# accuracy    accuracy_database/<Crop>/<round>_run_accuracy.csv           one row per calibration run (iteration): accuracy over all
#                                                                         its grids (d, r, MAE, RMSE, nRMSE, PBIAS ...) + coefficients
#             accuracy_database/<Crop>/<round>_run_province_accuracy.csv  one row per run x province + coefficients
#             <round> = the results folder of that round, e.g. results (round 1), results_lit__R3, results_lit_alloc__R3
# index       DATA_INDEX/DATA_INDEX.xlsx   sheet folders: one row per folder TYPE (per-run folders grouped with *), what it contains,
#                                          cluster path, number of files, number of folders, size; sheet top_level: one row per top
#                                          folder; sheet accuracy_database: its files with row counts
#             DATA_INDEX/folders.csv, top_level.csv, accuracy_database_files.csv (same content as the sheets)
#             DATA_INDEX/all_file_paths.csv.gz  every single file under the indexed folders (path, size) = the pathway file

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/96_build_data_index.R <PKG_ROOT> [--parts=validation,accuracy,index]")
getarg <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
PKG <- normalizePath(pos[1])
PARTS <- strsplit(getarg("parts", "validation,accuracy,index"), ",")[[1]]
CROPS <- strsplit(getarg("crops", "Maize,Rice,Cassava,PearlMillet,Sorghum"), ",")[[1]]
IDX <- getarg("index-dir", file.path(PKG, "DATA_INDEX")); ACC <- getarg("acc-dir", file.path(PKG, "accuracy_database"))
EXTRA <- strsplit(getarg("extra-roots", Sys.getenv("CLEAN_OUT", file.path(Sys.getenv("WORK_BASE", ".."), "miroc_weather_clean"))), ",")[[1]]
HAVE_DT <- requireNamespace("data.table", quietly = TRUE)
log_msg <- function(...) { cat(format(Sys.time(), "%H:%M:%S"), sprintf(...), "\n"); flush.console() }
rel <- function(p) sub(paste0("^", PKG, "/"), "", p)
rd <- function(f) {
  x <- tryCatch(if (HAVE_DT) suppressWarnings(data.table::fread(f, showProgress = FALSE, colClasses = list(character = "run_id"))) else
                  utils::read.csv(f, stringsAsFactors = FALSE, check.names = FALSE), error = function(e) NULL)
  if (is.null(x) || !nrow(x)) NULL else as.data.frame(x, stringsAsFactors = FALSE)
}
stack <- function(lst) {
  lst <- Filter(Negate(is.null), lst); if (!length(lst)) return(NULL)
  if (HAVE_DT) return(as.data.frame(data.table::rbindlist(lst, fill = TRUE, use.names = TRUE)))
  cols <- unique(unlist(lapply(lst, names)))
  do.call(rbind, lapply(lst, function(x) { for (k in setdiff(cols, names(x))) x[[k]] <- NA; x[, cols, drop = FALSE] }))
}
wr <- function(x, f) {
  dir.create(dirname(f), recursive = TRUE, showWarnings = FALSE)
  if (HAVE_DT) data.table::fwrite(x, f) else utils::write.csv(x, f, row.names = FALSE)
  log_msg("  wrote %s (%s rows)", rel(f), format(nrow(x), big.mark = ","))
}
log_msg("package %s | parts %s | data.table %s", PKG, paste(PARTS, collapse = ","), HAVE_DT)

# ---- validation (W5E5, all crops) -----------------------------------------------------------------------------------------
if ("validation" %in% PARTS) {
  log_msg("W5E5 validation for %s -> results_finalrun/validation", paste(CROPS, collapse = ","))
  rc <- system2(file.path(R.home("bin"), "Rscript"), c(file.path(PKG, "scripts", "77_final_validation.R"), PKG, paste(CROPS, collapse = ",")))
  log_msg("  exit code %s", rc)
}

# ---- accuracy database -----------------------------------------------------------------------------------------------------
if ("accuracy" %in% PARTS) {
  rdirs <- list.dirs(PKG, recursive = FALSE); rdirs <- rdirs[grepl("^results", basename(rdirs)) & !grepl("^results_scen", basename(rdirs))]
  log_msg("listing the per-run files of %d calibration results folders", length(rdirs))
  allf <- unlist(lapply(rdirs, function(d) list.files(d, pattern = "\\.csv$", recursive = TRUE, full.names = TRUE)), use.names = FALSE)
  log_msg("  %s CSV files", format(length(allf), big.mark = ","))
  for (crop in CROPS) {
    # run definitions (coefficients): round-1 database + design files of this crop under calibration_db/
    cand <- c(file.path(PKG, "calibration_db", sprintf("%s_calibration_db.csv", crop)),
              list.files(file.path(PKG, "calibration_db"), pattern = "\\.csv$", recursive = TRUE, full.names = TRUE))
    cand <- unique(cand[file.exists(cand) & (grepl(sprintf("/%s/", crop), rel(cand)) | basename(cand) == sprintf("%s_calibration_db.csv", crop))])
    pars <- stack(lapply(cand, function(f) { x <- rd(f); if (is.null(x) || !all(c("run_id", "crop") %in% names(x))) return(NULL)
      x <- x[x$crop == crop, , drop = FALSE]; if (!nrow(x)) return(NULL); x$design_file <- rel(f); x }))
    if (!is.null(pars)) {
      pars <- pars[!duplicated(pars$run_id), , drop = FALSE]
      drop <- c("status", "run_dir", "n_grids", "n_obs", "R2", "r", "d", "MAE", "RMSE", "nRMSE", "NSE", "PBIAS", "level", "unit")
      pars <- pars[, setdiff(names(pars), drop), drop = FALSE]
    }
    for (kind in c("summary_task", "subnational")) {
      fs <- allf[grepl(sprintf("/%s/%s/[^/]+\\.csv$", crop, kind), allf)]
      if (!length(fs)) next
      round <- sub(sprintf("/%s/.*$", crop), "", rel(fs))          # path before the first /<Crop>/ = the round's results folder
      for (rn in unique(round)) {
        x <- stack(lapply(fs[round == rn], function(f) { y <- rd(f); if (!is.null(y)) y$source_file <- rel(f); y }))
        if (is.null(x)) next
        x$round_folder <- rn
        if (!is.null(pars) && "run_id" %in% names(x)) x <- merge(x, pars[, c("run_id", setdiff(names(pars), names(x))), drop = FALSE], by = "run_id", all.x = TRUE, sort = FALSE)
        tag <- gsub("/", "__", rn)
        wr(x, file.path(ACC, crop, sprintf("%s_%s.csv", tag, if (kind == "summary_task") "run_accuracy" else "run_province_accuracy")))
      }
    }
  }
}

# ---- index -----------------------------------------------------------------------------------------------------------------
ROUND_LABEL <- function(top, sub2) {
  if (top == "results") return("Calibration round 1 (wide search)")
  if (top %in% c("results2", "results_round2_only")) return("Calibration round 2 (sensitivity-based refinement)")
  if (top == "results_lit") return(sprintf("Calibration %s, literature-constrained refinement", if (grepl("^R[0-9]+$", sub2)) paste("round", sub("R", "", sub2)) else "rounds"))
  if (grepl("^results_lit_", top)) return(sprintf("Rice recalibration variant '%s'%s", sub("^results_lit_", "", top), if (grepl("^R[0-9]+$", sub2)) paste(", round", sub("R", "", sub2)) else ""))
  NULL
}
TOP_DESC <- c(calibration_db = "Calibration databases, run definitions (coefficients) of every round, final run tables, rice practice tables",
  accuracy_database = "Accuracy of every calibration iteration, one CSV per crop and round (built by this script)",
  results_finalrun = "Final W5E5 simulation 1979-2017 with the calibrated sets", final_package = "Package of the last final run",
  results_scen_clean = "MIROC6 standard ensemble (hist-nat, historicalssp245), CO2 from weather; rice here is the OLD rainfed rice",
  results_scen_clean_rice2 = "MIROC6 standard ensemble, rice with the recalibrated water practices",
  inputs = "Model inputs (weather, soil, sowing, observations, lookup, templates)", logs = "SLURM and pipeline logs",
  DATA_INDEX = "This index", miroc_weather_clean = "Cleaned MIROC6 weather files and link trees used by all scenario runs",
  scripts = "Code: R scripts of the pipeline", slurm = "Code: SLURM job and submit scripts", R = "Code: R function library (FileX writer etc.)",
  results_co2_verify = "Short verify run of the CO2 sensitivity", results_adapt_verify = "Short verify run of the adaptation measures")
LEAF_DESC <- c(summary_out = "raw DSSAT Summary.OUT, one folder per run", grid = "accuracy per grid cell, one CSV per run",
  subnational = "accuracy per province, one CSV per run", national = "accuracy per country, one CSV per run",
  summary_task = "accuracy of each run over all its grids (ranking tables, one CSV per worker)",
  validation = "validation: grid-year simulated and observed yield per crop, accuracy by grid/province/country/domain",
  rasters_final = "GeoTIFF rasters of the final W5E5 run", realizations = "GeoTIFF per realization: yearly stack, mean, valid years",
  ensemble = "GeoTIFF ensemble mean and spread over realizations")
describe <- function(pat) {
  s <- strsplit(pat, "/")[[1]]; top <- s[1]; leaf <- s[length(s)]
  sc <- grepl("^results_scen_", top)
  topd <- if (top %in% names(TOP_DESC)) TOP_DESC[[top]] else if (grepl("^results_scen_co2_", top)) sprintf("CO2 sensitivity at %s ppm (W5E5, MIROC6)", sub("^results_scen_co2_", "", top)) else
          if (grepl("^results_scen_adapt_", top)) sprintf("Adaptation measure '%s' (W5E5, MIROC6)", sub("^results_scen_adapt_", "", top)) else
          if (!is.null(ROUND_LABEL(top, if (length(s) > 1) s[2] else ""))) ROUND_LABEL(top, if (length(s) > 1) s[2] else "") else sprintf("Other / test output (%s)", top)
  if (length(s) == 1) return(topd)
  if (leaf %in% names(LEAF_DESC)) return(sprintf("%s: %s", topd, LEAF_DESC[[leaf]]))
  if ("summary_out" %in% s) return(sprintf("%s: %s", topd, LEAF_DESC[["summary_out"]]))
  if ("realizations" %in% s) return(sprintf("%s: %s", topd, LEAF_DESC[["realizations"]]))
  if (sc && length(s) >= 4 && s[length(s)] %in% CROPS) return(sprintf("%s: scenario %s, %s: simulated yield per grid and year, one CSV (csv.gz) per realization", topd, s[2], leaf))
  if (top == "results_finalrun" && leaf %in% CROPS) return(sprintf("%s: %s", topd, leaf))
  if (top == "calibration_db" && leaf %in% CROPS) return(sprintf("Run definitions (coefficients) of %s, %s: one CSV per province", paste(s[-c(1, length(s))], collapse = "/"), leaf))
  if (top == "accuracy_database") return(sprintf("Accuracy database, %s", leaf))
  sprintf("%s: %s", topd, paste(s[-1], collapse = "/"))
}
# folder TYPE of a directory: per-run, per-region and per-realization levels become *
pattern_of <- function(d) {
  s <- strsplit(d, "/")[[1]]
  i <- which(s == "summary_out"); if (length(i)) s <- s[seq_len(i[1])]
  s[grepl("^r[0-9]+i[0-9]+p[0-9]+f[0-9]+$", s)] <- "*"
  if (length(s) >= 3) for (k in seq_len(length(s) - 2)) if (s[k] %in% CROPS && s[k + 2] == s[k] && s[k + 1] != s[k]) s[k + 1] <- "*"
  paste(s, collapse = "/")
}
if ("index" %in% PARTS) {
  dir.create(IDX, recursive = TRUE, showWarnings = FALSE)
  roots <- c(list.dirs(PKG, recursive = FALSE), EXTRA); roots <- roots[dir.exists(roots) & basename(roots) != "DATA_INDEX"]
  roots <- roots[!basename(roots) %in% c("scratch", ".git")]
  gnu <- length(suppressWarnings(tryCatch(system2("find", "--version", stdout = TRUE, stderr = TRUE), error = function(e) character(0)))) > 0 &&
         any(grepl("GNU", suppressWarnings(system2("find", "--version", stdout = TRUE, stderr = TRUE))))
  lst <- tempfile(fileext = ".tsv")
  log_msg("listing all files of %d folders (%s)", length(roots), if (gnu) "find" else "R")
  if (gnu) { system(paste("find", paste(shQuote(roots), collapse = " "), "-type f -printf '%p\\t%s\\n' >", shQuote(lst))) ; fl <- utils::read.delim(lst, header = FALSE, col.names = c("path", "bytes"), quote = "", stringsAsFactors = FALSE)
  } else { p <- unlist(lapply(roots, list.files, recursive = TRUE, full.names = TRUE, all.files = TRUE)); fl <- data.frame(path = p, bytes = file.size(p), stringsAsFactors = FALSE) }
  log_msg("  %s files", format(nrow(fl), big.mark = ","))
  g <- gzfile(file.path(IDX, "all_file_paths.csv.gz"), "w"); utils::write.csv(fl, g, row.names = FALSE); close(g)
  # directory -> folder type (relative to the package; extra roots keep their own name as top folder)
  dirs <- dirname(fl$path)
  key <- ifelse(startsWith(dirs, paste0(PKG, "/")), rel(dirs), vapply(dirs, function(x) { r <- EXTRA[startsWith(x, EXTRA)][1]; file.path(basename(r), sub(paste0("^", r, "/?"), "", x)) }, ""))
  key <- sub("/$", "", key)
  ud <- unique(key); pat_u <- vapply(ud, pattern_of, ""); pat <- pat_u[match(key, ud)]
  agg <- do.call(rbind, lapply(split(seq_along(pat), pat), function(i) data.frame(folder_pattern = pat[i[1]], n_files = length(i),
    n_folders = length(unique(key[i])), size_MB = round(sum(as.numeric(fl$bytes[i])) / 2^20, 1), stringsAsFactors = FALSE)))
  top <- sub("/.*$", "", agg$folder_pattern)
  agg$cluster_path <- ifelse(top %in% basename(EXTRA), file.path(dirname(EXTRA[match(top, basename(EXTRA))]), agg$folder_pattern), file.path(PKG, agg$folder_pattern))
  agg$what_it_contains <- vapply(agg$folder_pattern, describe, "")
  agg <- agg[order(agg$folder_pattern), c("folder_pattern", "what_it_contains", "cluster_path", "n_files", "n_folders", "size_MB")]
  top <- sub("/.*$", "", agg$folder_pattern)
  topl <- do.call(rbind, lapply(split(seq_len(nrow(agg)), top), function(i) { t <- top[i[1]]
    data.frame(top_folder = t, what_it_contains = describe(t), cluster_path = if (t %in% basename(EXTRA)) EXTRA[match(t, basename(EXTRA))] else file.path(PKG, t),
               n_files = sum(agg$n_files[i]), n_folders = sum(agg$n_folders[i]), size_MB = round(sum(agg$size_MB[i]), 1), stringsAsFactors = FALSE) }))
  accf <- list.files(ACC, pattern = "\\.csv$", recursive = TRUE, full.names = TRUE)
  accl <- if (length(accf)) data.frame(file = basename(accf), crop = basename(dirname(accf)), cluster_path = accf,
              rows = vapply(accf, function(f) max(0L, length(readLines(f, warn = FALSE)) - 1L), 1L),
              what_it_contains = ifelse(grepl("province", accf), "accuracy per run and province, with the run's coefficients", "accuracy per run over all its grids, with the run's coefficients"),
              stringsAsFactors = FALSE) else data.frame()
  wr(agg, file.path(IDX, "folders.csv")); wr(topl, file.path(IDX, "top_level.csv")); if (nrow(accl)) wr(accl, file.path(IDX, "accuracy_database_files.csv"))
  if (requireNamespace("writexl", quietly = TRUE)) {
    sh <- list(top_level = topl, folders = agg); if (nrow(accl)) sh$accuracy_database <- accl
    writexl::write_xlsx(sh, file.path(IDX, "DATA_INDEX.xlsx")); log_msg("wrote %s", rel(file.path(IDX, "DATA_INDEX.xlsx")))
  } else log_msg("writexl not installed: Excel skipped (the CSV files have the same content)")
}
log_msg("done")
