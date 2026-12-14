# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-12-14
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/96_generate_inputs.R
# =============================================================================
# INPUT GENERATION (step 1 of the menu). Writes, for every row of a run database, one folder that DSSAT can run as it is:
#   <out>/<Crop>/<run_id>/  CAL<cr><k>.SNX (FileX, up to 99 grid cells each), <cultivar>.CUL, [<species>.SPE], WA.SOL,
#                           <station>.WTH (links to the weather folder), DSSATPRO + MODEL.ERR, DSSBatch.v48 (every treatment)
#   <out>/<Crop>/RUN_LIST.txt         one run folder per line (what the batch jobs of slurm/generate_inputs.sh read)
#   <out>/<Crop>_INPUT_INDEX.csv      one row per run: region, FileX chunks, treatments, weather stations
# The files are made by the SAME code the runs use (prepare_row() and stage_iteration() of hpc_common.R), so a folder holds
# exactly what a calibration or final run would simulate. Nothing is run here: DSSAT is started by the batch files.
#
#   Rscript scripts/96_generate_inputs.R <PKG_ROOT> <Crop> <out_dir> [--db=<run database csv>] [--rows=a:b] [--cores=N]
#
#   --db     default calibration_db/<Crop>_final_run_db.csv (the final coefficients, one row per province)
#   --rows   a:b of the database (default all)
#   --cores  rows written side by side (default 1)
#   Weather, years and sowing come from the environment, as in the runs: WEATHER_DIR, WEATHER_SUFFIX, SIM_Y0, SIM_Y1
#   (default W5E5 1979-2017, fixed sowing dates). A folder that already has its DSSBatch.v48 is skipped (generation resumes).
args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (length(pos) < 3) stop("usage: Rscript scripts/96_generate_inputs.R <PKG_ROOT> <Crop> <out_dir> [--db=...] [--rows=a:b] [--cores=N]")
getarg <- function(k, default = NA) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
PKG <- normalizePath(pos[1]); CROP <- pos[2]; OUT <- pos[3]
DBF <- getarg("db", file.path(PKG, "calibration_db", sprintf("%s_final_run_db.csv", CROP))); ROWS <- getarg("rows")
if (!file.exists(DBF) && file.exists(file.path(PKG, DBF))) DBF <- file.path(PKG, DBF)
if (!file.exists(DBF)) stop("run database not found: ", DBF)
NC <- suppressWarnings(as.integer(getarg("cores", "1"))); if (!is.finite(NC) || NC < 1) NC <- 1L
source(file.path(PKG, "scripts", "hpc_common.R"))
db <- utils::read.csv(DBF, stringsAsFactors = FALSE)
pars <- names(db)[(which(names(db) == "cultivar_name") + 1):(which(names(db) == "fert_level") - 1)]
sel <- seq_len(nrow(db))
if (!is.na(ROWS)) { z <- as.integer(strsplit(ROWS, ":")[[1]]); sel <- seq(z[1], min(z[2], nrow(db))) }
dir.create(OUT, recursive = TRUE, showWarnings = FALSE); OUT <- normalizePath(OUT)
od <- file.path(OUT, CROP); dir.create(od, recursive = TRUE, showWarnings = FALSE)
cat(sprintf("%s | %d run(s) of %s | sowing years %d-%d | weather %s | %d core(s)\n", CROP, length(sel), basename(DBF), Y0, Y1,
  Sys.getenv("WEATHER_DIR", file.path(IN, "weather", "W5E5")), NC))

one <- function(n) {
  row <- db[sel[n], ]; rid <- row$run_id; d <- file.path(od, rid)
  if (file.exists(file.path(d, "DSSBatch.v48"))) {                                     # done before: only index it again
    snx <- list.files(d, "\\.SNX$"); bl <- readLines(file.path(d, "DSSBatch.v48"))
    return(data.frame(crop = CROP, run_id = rid, region = if ("region" %in% names(row)) row$region else NA, folder = d,
      chunks = length(snx), treatments = length(bl) - 3L, weather_stations = length(list.files(d, "\\.WTH$")), stringsAsFactors = FALSE))
  }
  pr <- prepare_row(row, pars, od)
  st <- stage_iteration(pr)
  data.frame(crop = CROP, run_id = rid, region = if ("region" %in% names(row)) row$region else NA, folder = st$dir,
    chunks = length(pr$jobs), treatments = st$treatments, weather_stations = st$stations, stringsAsFactors = FALSE)
}
res <- if (NC > 1) parallel::mclapply(seq_along(sel), one, mc.cores = NC, mc.preschedule = FALSE) else lapply(seq_along(sel), function(n) {
  r <- one(n); if (n %% 25 == 0 || n == length(sel)) cat(sprintf("  %d/%d runs\n", n, length(sel))); r })
bad <- vapply(res, function(r) inherits(r, "try-error") || is.null(r), TRUE)
if (any(bad)) { cat(sprintf("ERROR: %d run(s) failed, e.g. row %d: %s\n", sum(bad), sel[which(bad)[1]], as.character(res[[which(bad)[1]]]))); quit(status = 1) }
ix <- do.call(rbind, res)
utils::write.csv(ix, file.path(OUT, sprintf("%s_INPUT_INDEX.csv", CROP)), row.names = FALSE)
writeLines(ix$folder, file.path(od, "RUN_LIST.txt"))
cat(sprintf("-> %s : %d run folders, %d FileX files, %d treatments\n", od, nrow(ix), sum(ix$chunks), sum(ix$treatments)))
