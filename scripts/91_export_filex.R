# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-14 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/91_export_filex.R
# =============================================================================
# EXPORT THE DSSAT EXPERIMENT FILES (FileX, .SNX) AND COEFFICIENT FILES (.CUL) OF A SET OF SIMULATIONS (2026-10-14).
# The runs build their FileX in a scratch directory and delete it; this builds them again with the SAME code (prepare_row() of
# hpc_common.R), without running DSSAT, and keeps them. One folder per run (province) holding its FileX chunks and its .CUL.
#
#   Rscript scripts/91_export_filex.R <PKG_ROOT> <Crop> <label> <out_dir> [--db=<run database csv>] [--rows=a:b]
#
#   The weather settings come from the environment, exactly as in the runs:
#     SIM_Y0 / SIM_Y1       first and last simulated sowing year       (default 1979 / 2017 = W5E5 final run)
#     WEATHER_SUFFIX        e.g. 6061 for the MIROC files <GridID>6061.WTH   (default: weather_id of grid_main.csv = <GridID>7941)
#   Output: <out_dir>/<label>/<Crop>/<run_id>/CAL<cr><k>.SNX (chunk k, up to 99 grid cells = treatments), <cultivar file>.CUL,
#           [<species>.SPE for rows with a radiation-use override], and <out_dir>/<label>/<Crop>_FILEX_INDEX.csv
#   FileX does not depend on the realization: the 100 MIROC realizations share one set; only the weather folder differs.

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (length(pos) < 4) stop("usage: Rscript scripts/91_export_filex.R <PKG_ROOT> <Crop> <label> <out_dir> [--db=...] [--rows=a:b]")
getarg <- function(k, default = NA) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
PKG <- normalizePath(pos[1]); CROP <- pos[2]; LABEL <- pos[3]; OUT <- pos[4]
DBF <- getarg("db", file.path(PKG, "calibration_db", sprintf("%s_final_run_db.csv", CROP))); ROWS <- getarg("rows")
if (!file.exists(DBF)) stop("run database not found: ", DBF)
source(file.path(PKG, "scripts", "hpc_common.R"))

db <- utils::read.csv(DBF, stringsAsFactors = FALSE)
pars <- names(db)[(which(names(db) == "cultivar_name") + 1):(which(names(db) == "fert_level") - 1)]
sel <- seq_len(nrow(db))
if (!is.na(ROWS)) { z <- as.integer(strsplit(ROWS, ":")[[1]]); sel <- seq(z[1], min(z[2], nrow(db))) }
od <- file.path(OUT, LABEL, CROP); dir.create(od, recursive = TRUE, showWarnings = FALSE)
scratch <- file.path(tempdir(), "filex_export"); dir.create(scratch, recursive = TRUE, showWarnings = FALSE)
cat(sprintf("%s | %s | %d run(s) of %s | sowing years %d-%d | weather suffix '%s'\n", LABEL, CROP, length(sel), basename(DBF), Y0, Y1, Sys.getenv("WEATHER_SUFFIX", "")))

ntrt_of <- function(f) { ln <- readLines(f, warn = FALSE); it <- grep("^\\*TREATMENTS", ln)[1]; jt <- grep("^\\*", ln); jt <- jt[jt > it][1]
  sum(grepl("^\\s*[0-9]+\\s", ln[(it + 2):(jt - 1)])) }
wsta_of <- function(f) { ln <- readLines(f, warn = FALSE); i <- grep("@L ID_FIELD", ln)[1]; k <- grep("^@L", ln); k <- k[k > i][1]
  w <- vapply(strsplit(trimws(ln[(i + 1):(k - 1)]), "\\s+"), function(x) if (length(x) >= 3) x[3] else NA_character_, ""); unique(stats::na.omit(w)) }
idx <- vector("list", length(sel))
for (n in seq_along(sel)) {
  row <- db[sel[n], ]; rid <- row$run_id
  pr <- prepare_row(row, pars, scratch)
  dest <- file.path(od, rid); dir.create(dest, recursive = TRUE, showWarnings = FALSE)
  snx <- vapply(pr$jobs, function(j) j$snx, ""); cul <- unique(vapply(pr$jobs, function(j) j$cul, ""))
  spe <- unique(unlist(lapply(pr$jobs, function(j) if (is.null(j$spe)) NULL else j$spe)))
  file.copy(c(snx, cul, spe), dest, overwrite = TRUE)
  nt <- vapply(snx, ntrt_of, 0L); ws <- unique(unlist(lapply(snx, wsta_of)))
  idx[[n]] <- data.frame(label = LABEL, crop = CROP, run_id = rid, region = if ("region" %in% names(row)) row$region else NA,
    chunks = length(snx), treatments_total = sum(nt), snx_files = paste(basename(snx), collapse = ";"), cultivar_file = basename(cul[1]),
    cultivar_code_in_filex = "CAL001", sowing_year_first = Y0, years = Y1 - Y0 + 1L, weather_station_example = ws[1], stringsAsFactors = FALSE)
  unlink(file.path(scratch, rid), recursive = TRUE)
  if (n %% 25 == 0 || n == length(sel)) cat(sprintf("  %d/%d runs\n", n, length(sel)))
}
ix <- do.call(rbind, idx); utils::write.csv(ix, file.path(OUT, LABEL, sprintf("%s_FILEX_INDEX.csv", CROP)), row.names = FALSE)
cat(sprintf("-> %s : %d runs, %d FileX files, %d treatments\n", od, nrow(ix), sum(ix$chunks), sum(ix$treatments_total)))
