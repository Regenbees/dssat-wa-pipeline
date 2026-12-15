# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-12-14 (last updated: study area by country, all cells filled)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/96_generate_inputs.R
# =============================================================================
# INPUT GENERATION (step 1 of the menu). Writes, for every row of a run database, one folder that DSSAT can run as it is:
#   <out>/<Crop>/<run_id>/  CAL<cr><k>.SNX (FileX, up to 99 grid cells each), <cultivar>.CUL, [<species>.SPE], WA.SOL,
#                           <station>.WTH (links to the weather folder), DSSATPRO + MODEL.ERR, DSSBatch.v48 (every treatment)
#   <out>/<Crop>/RUN_LIST.txt         one run folder per line (what the batch jobs of slurm/generate_inputs.sh read)
#   <out>/<Crop>_INPUT_INDEX.csv      one row per run: region, countries, cells, FileX chunks, treatments, weather stations
#   <out>/<Crop>_INPUT_CELLS.csv      one row per cell: GridID, country, region of the cell, run_id, province of the set, filled
# The files are made by the SAME code the runs use (prepare_row() and stage_iteration() of hpc_common.R), so a folder holds
# exactly what a calibration or final run would simulate. Nothing is run here: DSSAT is started by the batch files.
#
#   Rscript scripts/96_generate_inputs.R <PKG_ROOT> <Crop> <out_dir> [--db=<run database csv>] [--rows=a:b] [--cores=N]
#
#   --db         default calibration_db/<Crop>_final_run_db.csv (the final coefficients, one row per province)
#   --rows       a:b of the database (default all)
#   --countries  study area: country numbers or names, comma-separated, e.g. 1,4,13 or Ghana,Togo (default all); the numbers are
#                those of --list-countries. Each run keeps only its cells in these countries; runs with none left are dropped.
#   --fill       nearest (default) | none. Rows with target_grid_ids (the final database: each province on its own cells) leave the
#                cells of provinces without a calibrated set uncovered; nearest gives each such cell the set of the NEAREST covered
#                cell (by lon/lat, as hpc/autoplant_validation_build.R), so all 2,359 cells are simulated. none: province cells only.
#   --cores      rows written side by side (default 1)
#   --count-only print the number of runs and of cells after --rows, --countries and --fill, write nothing
#   --write-cells=FILE  write only the GridIDs of the study area (comma-separated, one line), e.g. for SENS_GRID_IDS
#   --write-db=FILE     write only the run database of the study area (the rows kept, target_grid_ids = their cells there)
#   Rscript scripts/96_generate_inputs.R --list-countries <PKG_ROOT>   numbered list of the countries (number, name, cells)
#   Weather, years and sowing come from the environment, as in the runs: WEATHER_DIR, WEATHER_SUFFIX, SIM_Y0, SIM_Y1
#   (default W5E5 1979-2017, fixed sowing dates). A folder that already has its DSSBatch.v48 is skipped (generation resumes);
#   its CELLS.txt must list the same cells, so another study area needs a new <out_dir>.
args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
country_list <- function(pkg) {                       # the numbered study-area list (byte order, same as LC_ALL=C sort in the menu)
  a <- utils::read.csv(file.path(pkg, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE, encoding = "UTF-8")
  n <- table(a$country_shp); k <- sort(names(n), method = "radix"); data.frame(no = seq_along(k), country = k, cells = as.integer(n[k]))
}
if ("--list-countries" %in% args) {
  cl <- country_list(if (length(pos)) pos[1] else ".")
  w <- max(nchar(cl$country)) + 2
  writeLines(sprintf("%2d  %s%s%4d cells", cl$no, cl$country, strrep(" ", w - nchar(cl$country)), cl$cells), useBytes = TRUE); quit(status = 0)
}
if (length(pos) < 3) stop("usage: Rscript scripts/96_generate_inputs.R <PKG_ROOT> <Crop> <out_dir> [--db=...] [--rows=a:b] [--cores=N]")
getarg <- function(k, default = NA) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
PKG <- normalizePath(pos[1]); CROP <- pos[2]; OUT <- pos[3]
DBF <- getarg("db", file.path(PKG, "calibration_db", sprintf("%s_final_run_db.csv", CROP))); ROWS <- getarg("rows")
if (!file.exists(DBF) && file.exists(file.path(PKG, DBF))) DBF <- file.path(PKG, DBF)
if (!file.exists(DBF)) stop("run database not found: ", DBF)
NC <- suppressWarnings(as.integer(getarg("cores", "1"))); if (!is.finite(NC) || NC < 1) NC <- 1L
FILL <- getarg("fill", "nearest"); if (!FILL %in% c("nearest", "none")) stop("--fill is nearest or none (got '", FILL, "')", call. = FALSE)
CL <- country_list(PKG); CSEL <- CL$country
plain <- function(x) tolower(chartr("\u00f4\u00e9\u00e8\u00ea\u00e0\u00e7", "oeeeac", enc2utf8(x)))   # Cote d'Ivoire = C\u00f4te d'Ivoire
if (!is.na(getarg("countries"))) {
  w <- trimws(strsplit(getarg("countries"), ",")[[1]]); w <- w[nzchar(w)]
  CSEL <- unique(vapply(w, function(x) {
    if (grepl("^[0-9]+$", x)) { i <- as.integer(x); if (i < 1 || i > nrow(CL)) stop(sprintf("country number %s: the list has 1-%d (--list-countries)", x, nrow(CL)), call. = FALSE); return(CL$country[i]) }
    m <- CL$country[plain(CL$country) == plain(x)]; if (!length(m)) stop("unknown country '", x, "' (see --list-countries)", call. = FALSE); m }, ""))
}
db <- utils::read.csv(DBF, stringsAsFactors = FALSE)
pars <- names(db)[(which(names(db) == "cultivar_name") + 1):(which(names(db) == "fert_level") - 1)]
adm_all <- utils::read.csv(file.path(PKG, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE, encoding = "UTF-8")
sel <- seq_len(nrow(db))
if (!is.na(ROWS)) { z <- as.integer(strsplit(ROWS, ":")[[1]]); sel <- seq(z[1], min(z[2], nrow(db))) }

# the cells of every run. Rows WITH target_grid_ids (final database: each province on its own cells) -> one table row per cell,
# with the uncovered cells filled from the nearest covered cell (--fill=nearest). Rows WITHOUT (calibration database: every
# run on the whole domain) -> the same cells for every run, kept once.
has_ids <- "target_grid_ids" %in% names(db) && any(!is.na(db$target_grid_ids) & nzchar(as.character(db$target_grid_ids)))
if (has_ids) {
  ids_of <- function(v) { v <- if (is.na(v)) "" else trimws(as.character(v)); if (nzchar(v)) strsplit(v, ",")[[1]] else adm_all$GridID }
  cells <- do.call(rbind, lapply(seq_len(nrow(db)), function(i) data.frame(GridID = ids_of(db$target_grid_ids[i]), row = i, filled = FALSE, stringsAsFactors = FALSE)))
  if (FILL == "nearest") {                            # cells no province set covers: the set of the nearest covered cell
    cov <- cells[!duplicated(cells$GridID), ]; miss <- setdiff(adm_all$GridID, cov$GridID)
    if (length(miss)) {
      a <- adm_all[match(cov$GridID, adm_all$GridID), c("lon", "lat")]; b <- adm_all[match(miss, adm_all$GridID), c("lon", "lat")]
      nn <- vapply(seq_len(nrow(b)), function(k) which.min((a$lon - b$lon[k])^2 + (a$lat - b$lat[k])^2), 1L)
      cells <- rbind(cells, data.frame(GridID = miss, row = cov$row[nn], filled = TRUE, stringsAsFactors = FALSE))
    }
  }
  cells$country <- adm_all$country_shp[match(cells$GridID, adm_all$GridID)]
  cells <- cells[cells$row %in% sel & cells$country %in% CSEL, ]
  sel <- sel[sel %in% cells$row]                      # rows with no cell in the study area are dropped
  ncell <- nrow(cells)
} else {
  cells <- data.frame(GridID = adm_all$GridID, row = NA_integer_, filled = FALSE, country = adm_all$country_shp, stringsAsFactors = FALSE)
  cells <- cells[cells$country %in% CSEL, ]
  ncell <- nrow(cells) * length(sel)
}
if ("--count-only" %in% args) {                       # runs, cells summed over the runs, the countries (for the plan of the shell)
  writeLines(sprintf("%d %d %s", length(sel), ncell, if (length(CSEL) == nrow(CL)) "all countries" else paste(CSEL, collapse = ", ")), useBytes = TRUE)
  quit(status = 0)
}
if (!length(sel)) stop("no run of ", basename(DBF), " has cells in ", paste(CSEL, collapse = ", "), call. = FALSE)
cells$region_cell <- adm_all$region[match(cells$GridID, adm_all$GridID)]
if (has_ids) {
  cells$run_id <- db$run_id[cells$row]; cells$region_set <- if ("region" %in% names(db)) db$region[cells$row] else NA
  by_run <- split(cells, cells$run_id)
  db$target_grid_ids[sel] <- vapply(db$run_id[sel], function(r) paste(by_run[[r]]$GridID, collapse = ","), "")
} else {
  cells$run_id <- "every run"; cells$region_set <- NA
  if (length(CSEL) < nrow(CL)) { if (!"target_grid_ids" %in% names(db)) db$target_grid_ids <- NA_character_; db$target_grid_ids[sel] <- paste(cells$GridID, collapse = ",") }
}
cells_of <- function(rid) if (has_ids) by_run[[rid]] else cells
if (!is.na(getarg("write-cells"))) {                  # the GridIDs of the study area, comma-separated (SENS_GRID_IDS of the calibration)
  writeLines(paste(unique(cells$GridID), collapse = ","), getarg("write-cells"))
  cat(sprintf("%s: %d cells of the study area -> %s\n", CROP, length(unique(cells$GridID)), getarg("write-cells"))); quit(status = 0)
}
if (!is.na(getarg("write-db"))) {                     # the run database of the study area: its rows, each on its cells there (filled)
  utils::write.csv(db[sel, , drop = FALSE], getarg("write-db"), row.names = FALSE)
  cat(sprintf("%s: %d run(s), %d cells (%d filled from the nearest covered cell) -> %s\n", CROP, length(sel),
    sum(!duplicated(cells$GridID)), sum(cells$filled), getarg("write-db"))); quit(status = 0)
}
source(file.path(PKG, "scripts", "hpc_common.R"))
dir.create(OUT, recursive = TRUE, showWarnings = FALSE); OUT <- normalizePath(OUT)
od <- file.path(OUT, CROP); dir.create(od, recursive = TRUE, showWarnings = FALSE)
cat(sprintf("%s | %d run(s) of %s | sowing years %d-%d | weather %s | %d core(s)\n", CROP, length(sel), basename(DBF), Y0, Y1,
  Sys.getenv("WEATHER_DIR", file.path(IN, "weather", "W5E5")), NC))
cat(sprintf("  study area: %s | %d cells (%d filled from the nearest covered cell)\n",
  if (length(CSEL) == nrow(CL)) sprintf("all %d countries", nrow(CL)) else paste(CSEL, collapse = ", "), sum(!duplicated(cells$GridID)), sum(cells$filled)))
utils::write.csv(cells[order(cells$run_id, cells$GridID), c("GridID", "country", "region_cell", "run_id", "region_set", "filled")],
  file.path(OUT, sprintf("%s_INPUT_CELLS.csv", CROP)), row.names = FALSE)
cinfo <- function(rid) { z <- cells_of(rid); list(n = nrow(z), filled = sum(z$filled), countries = paste(sort(unique(z$country), method = "radix"), collapse = "; ")) }

one <- function(n) {
  row <- db[sel[n], ]; rid <- row$run_id; d <- file.path(od, rid)
  want <- paste(cells_of(rid)$GridID, collapse = ",")
  if (file.exists(file.path(d, "DSSBatch.v48"))) {                                     # done before: only index it again
    had <- if (file.exists(file.path(d, "CELLS.txt"))) readLines(file.path(d, "CELLS.txt"), warn = FALSE)[1] else ""
    if (!identical(had, want)) stop(sprintf("%s was written before for other cells (another study area or --fill): write to a new --out folder", d))
    snx <- list.files(d, "\\.SNX$"); bl <- readLines(file.path(d, "DSSBatch.v48"))
    ci <- cinfo(rid)
    return(data.frame(crop = CROP, run_id = rid, region = if ("region" %in% names(row)) row$region else NA, countries = ci$countries,
      cells = ci$n, cells_filled = ci$filled, folder = d, chunks = length(snx), treatments = length(bl) - 3L, weather_stations = length(list.files(d, "\\.WTH$")), stringsAsFactors = FALSE))
  }
  pr <- prepare_row(row, pars, od)
  st <- stage_iteration(pr)
  writeLines(want, file.path(st$dir, "CELLS.txt"))                                    # the cells of this folder (checked on a resume)
  ci <- cinfo(rid)
  data.frame(crop = CROP, run_id = rid, region = if ("region" %in% names(row)) row$region else NA, countries = ci$countries,
    cells = ci$n, cells_filled = ci$filled, folder = st$dir,
    chunks = length(pr$jobs), treatments = st$treatments, weather_stations = st$stations, stringsAsFactors = FALSE)
}
res <- if (NC > 1) parallel::mclapply(seq_along(sel), one, mc.cores = NC, mc.preschedule = FALSE) else lapply(seq_along(sel), function(n) {
  r <- one(n); if (n %% 25 == 0 || n == length(sel)) cat(sprintf("  %d/%d runs\n", n, length(sel))); r })
bad <- vapply(res, function(r) inherits(r, "try-error") || is.null(r), TRUE)
if (any(bad)) { cat(sprintf("ERROR: %d run(s) failed, e.g. row %d: %s\n", sum(bad), sel[which(bad)[1]], as.character(res[[which(bad)[1]]]))); quit(status = 1) }
ix <- do.call(rbind, res)
utils::write.csv(ix, file.path(OUT, sprintf("%s_INPUT_INDEX.csv", CROP)), row.names = FALSE)
writeLines(ix$folder, file.path(od, "RUN_LIST.txt"))
cat(sprintf("-> %s : %d run folders, %d cells, %d FileX files, %d treatments\n", od, nrow(ix), sum(ix$cells), sum(ix$chunks), sum(ix$treatments)))
