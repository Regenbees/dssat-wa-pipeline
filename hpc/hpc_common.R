# Shared machinery for the HPC scripts. Sourced by hpc_run_iterations.R and
# hpc_rasterize_best.R, so both build and run a simulation in exactly the same
# way - the rasters therefore correspond to the calibration exactly.
#
# The caller must define CROP before sourcing, and PKG (the package root).

suppressMessages(library(parallel))

source(file.path(PKG, "R", "pipeline.R")); load_autocal(file.path(PKG, "R"))
registry <- load_crops(file.path(PKG, "config", "crops.csv"))

# INPUTS_DIR overrides the whole inputs/ tree (default: $PKG_ROOT/inputs).
# Needed on Levante specifically: the package's own bundled inputs/ (rsynced
# to $HOME by 02_rsync_to_levante.sh) turned out to have MULTIPLE files
# silently truncated to 0 bytes on that mount (found first in weather/W5E5,
# 2,359 files; then inputs/soil/WAF.SOL too) - not a code bug, something about
# writes to this account's /home silently failing/committing empty content.
# /scratch has no such issue (confirmed via 'lfs quota', unlimited), so the
# whole inputs/ tree was re-copied there directly instead of chasing every
# individual corrupted file as DSSAT happens to hit it.
IN  <- Sys.getenv("INPUTS_DIR", file.path(PKG, "inputs"))
EXE <- Sys.getenv("DSSAT_EXE", file.path(PKG, "dssat", "dscsm048"))
# RESULTS_DIR overrides where output lands (default: $PKG_ROOT/results) -
# lets a second calibration round write to e.g. "results2" so its output
# never mixes with round 1's (2026-08-24 request). Read by both load_obs()
# below (obs_outliers.csv) and hpc_run_iterations.R (grid/subnational/
# national/summary_out/summary_task).
RESULTS_DIR <- Sys.getenv("RESULTS_DIR", "results")
# DSSAT_VERBOSE (2026-09-28 request: "print the process, the dssat simulation
# outcomes, it is not printing anything") - DSSAT's own console output was
# unconditionally discarded (system2(..., stdout=FALSE, stderr=FALSE) in
# run_chunk()/run_iteration_batch() below), which is deliberately quiet at
# FULL PRODUCTION SCALE (100+ concurrent workers all streaming DSSAT's raw
# per-treatment console output at once would flood the SLURM log into
# uselessness) but means a single-core smoke test (run_sowing_test.sh,
# --cores=1) looked completely silent for the run's whole duration - nothing
# printed between the "START <run_id>" line and "DONE <run_id>" potentially
# 10s of minutes later. Set DSSAT_VERBOSE=1 (run_sowing_test.sh does this) to
# let DSSAT's own stdout/stderr stream straight through instead - leave unset
# for any real multi-core production array job.
DSSAT_VERBOSE <- Sys.getenv("DSSAT_VERBOSE", "") %in% c("1", "TRUE", "T", "true", "yes", "YES")
# DSSAT looks for its DSSATPRO config (and MODEL.ERR) in the directory it is
# actually RUN FROM, not relative to the executable - confirmed empirically on
# a from-source Levante build (a pre-built Windows DSSCM048.EXE appears to use
# different default search behaviour and never needed this, but every real
# DSSAT install keeps these files sitting right next to the executable
# regardless - C:\DSSAT48\DSSATPRO.v48+MODEL.ERR, .../dssat485/DSSATPRO.L48+
# MODEL.ERR - so picking them up from dirname(EXE) and copying them into every
# scratch directory is correct, and harmless, on both platforms). The exact
# filename varies (.L48 vs .v48 across DSSAT versions), so match by pattern
# rather than a hardcoded name.
# NOTE: kept as a REAL COPY, not symlinked like weather/soil below - confirmed
# empirically that symlinking DSSATPRO.L48 breaks DSSAT's own internal path
# handling for it specifically (it treats this file specially, since it's
# what establishes DSSAT's OWN search paths for everything else): garbled
# "DSSATPRO.L48" filename with embedded NUL bytes and "Error key: PATH" at
# runtime when it was a symlink. These files are only a few KB each, so
# there's no real efficiency reason to symlink them anyway - unlike weather
# (1.3 GB) or soil, duplicating them per iteration costs nothing meaningful.
SUPPORT_FILES <- list.files(dirname(EXE), pattern = "^DSSATPRO\\.|^MODEL\\.ERR$", full.names = TRUE)
# Y1 reduced from 2019 to 2017 (2026-08-19): weather data ends 2019-12-31,
# and a long-cycle crop's LAST simulated season (starting in Y1) can run
# past that boundary into the following year, which DSSAT does not treat as
# a per-treatment failure - it's a FATAL "Weather record not found" error
# that terminates the ENTIRE remaining batch (confirmed: Cassava's
# harvest_dap=360/420 structurally cannot fit sowing_doy+harvest_dap <= 365
# for realistic mid-year Sahelian planting dates, so almost every such
# treatment was crashing the whole run; PearlMillet hit the same crash via
# a since-fixed planting-density bug). A 2-year buffer covers the longest
# realistic cycle (Cassava's 420-day harvest_dap) regardless of specific
# sowing date. Shortens the study period for ALL crops (1979-2017, 39
# years, not just Cassava) - confirmed as the necessary tradeoff.
# SIM_Y0 / SIM_Y1 (2026-10-11) override the simulated years for runs on a DIFFERENT weather record (the MIROC
# ensemble covers 1960-2020; keep the same 2-year buffer, so SIM_Y1 = last weather year - 2). Unset: unchanged.
Y0  <- as.integer(Sys.getenv("SIM_Y0", "1979")); Y1 <- as.integer(Sys.getenv("SIM_Y1", "2017"))
CHUNK <- { v <- suppressWarnings(as.integer(Sys.getenv("CHUNK_GRIDS", "99"))); if (is.finite(v) && v >= 1L) v else 99L }   # grid cells per DSSAT process
# CHUNK_GRIDS (2026-10-14): a crash of one DSSAT process loses every later treatment of its chunk. A few Cassava runs of the
# MIROC ensemble crash on one hyperarid cell; CHUNK_GRIDS=1 with --chunk-cores=N isolates every cell in its own process.
# Default unchanged (99). Needs at most 999 chunks per run (3-digit FileX name).
NGRID <- 2359L

# Generic "link, don't copy" helper for any STATIC file every iteration reads
# but never writes (weather, soil, DSSAT support files): a SYMLINK costs a few
# hundred bytes regardless of the target's real size, versus a full copy
# multiplying to terabytes once many iterations run concurrently (e.g. 128
# cores/node x 20 nodes = up to 2,560 at once) - DSSAT just opens the file by
# name in its working directory either way, so this is transparent to it.
# Falls back to a real copy if symlinking isn't available (e.g. Windows
# without Developer Mode enabled). `dest` can be a directory (one entry per
# src, named by basename(src) - the weather/support-file case) or a full file
# path the same length as src (the WA.SOL rename case, one file at a time).
link_or_copy <- function(src, dest) {
  is_dir <- length(dest) == 1L && (length(src) > 1L || dir.exists(dest))
  dest_path <- if (is_dir) file.path(dest, basename(src)) else dest
  # ALWAYS clear any pre-existing dest_path first (2026-09-29 fix, after the
  # shared master WAF.SOL was found TRUNCATED TO 0 BYTES on the cluster).
  # Root cause: scratch directories are named after the run_id and get REUSED
  # on a retry of the same run_id, so dest_path can already exist as a
  # symlink left over from an earlier attempt. When it does, file.symlink()
  # below fails (can't create a link where one exists) and silently fell
  # through to the file.copy(overwrite=TRUE) fallback - but dest_path was
  # ALREADY a symlink pointing straight at src, so that copy's destination
  # resolved (through the symlink) to the exact same file as its source.
  # Opening that for writing while reading it as the source is the classic
  # "cp a a" self-destruction bug. unlink() first (silently a no-op if
  # nothing is there) makes this class of corruption structurally
  # impossible, regardless of whether this is the only way it can happen.
  unlink(dest_path)
  ok <- rep(FALSE, length(src))
  if (.Platform$OS.type == "unix") ok <- suppressWarnings(file.symlink(src, dest_path))
  if (any(!ok)) file.copy(src[!ok], if (is_dir) dest else dest_path[!ok], overwrite = TRUE)
}
copy_support_files <- function(dest) if (length(SUPPORT_FILES)) file.copy(SUPPORT_FILES, dest, overwrite = TRUE)

meta <- crop_meta(registry, CROP)
meta$cultivar_file <- file.path(IN, "genotype", basename(meta$cultivar_file))
meta$template      <- file.path(IN, "templates", basename(meta$template))
meta$species_file  <- sub("\\.CUL$", ".SPE", meta$cultivar_file, ignore.case = TRUE)

ic   <- utils::read.csv(file.path(IN, "soil", "initial_conditions_layers.csv"), stringsAsFactors = FALSE)
# SOWING_FILE (2026-09-28 request: updated FAO_sowing_dates.csv calendar)
# overrides which sowing-window file to read - same non-destructive
# override pattern as OBS_FILE/RESULTS_DIR/DB_OVERRIDE above. Defaults to
# sowing_window_fao_2026.csv (32_apply_fao_sowing_calendar.R's output: the
# FAO calendar merged over the original ISIMIP+World Bank
# sowing_window_combined.csv, FAO's value winning wherever it has an entry
# for that grid+crop, the old value kept as a fallback everywhere else) -
# set to "sowing_window_combined.csv" to go back to the pre-FAO calendar.
sowing_file <- Sys.getenv("SOWING_FILE", "sowing_window_fao_2026.csv")
win  <- utils::read.csv(file.path(IN, "sowing", sowing_file), stringsAsFactors = FALSE)
adm  <- utils::read.csv(file.path(IN, "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE)
sol  <- file.path(IN, "soil", "WAF.SOL")
# weather is the one bulky input; WEATHER_DIR lets it live on /work rather than
# inside the package (and lets the smoke test point at an existing copy)
wdir <- Sys.getenv("WEATHER_DIR", file.path(IN, "weather", "W5E5"))
wv   <- win[win$crop == CROP, ]

OBS_CROP <- c(Maize = "Maize", Rice = "Rice", Cassava = "Cassava",
              PearlMillet = "Millet", Sorghum = "Sorghum")

# ---- flag outliers: sentinel (0/-99/-999) + per-grid statistical IQR fence ---
# "sentinel": DSSAT missing/failure codes and exact-zero yields (e.g. the
# earlier cassava PLANT=F issue that produced systematic 0-yield runs) - never
# a genuine value, on either the observed or the simulated side.
# "statistical": per-GRID Tukey/IQR fence (Q1-1.5*IQR, Q3+1.5*IQR) on the
# sentinel-clean remainder - absolute yield levels vary hugely by location, so
# a value only counts as an outlier relative to that cell's own typical range.
# Skipped for a grid with fewer than 8 valid points (IQR unstable on tiny
# samples) - all of that grid's sentinel-clean points are kept as-is.
# Adds outlier/outlier_reason columns; does NOT drop rows - callers decide
# whether and when to filter, so nothing is silently discarded.
flag_outliers <- function(df, val_col, grid_col = "GridID") {
  v <- df[[val_col]]
  outlier <- rep(FALSE, nrow(df)); reason <- rep(NA_character_, nrow(df))
  sentinel <- !is.finite(v) | v <= 0 | v %in% c(-99, -999)
  outlier[sentinel] <- TRUE; reason[sentinel] <- "sentinel"
  iqr_flag <- function(y) {
    z <- y[is.finite(y)]
    if (length(z) < 8) return(rep(FALSE, length(y)))
    q <- stats::quantile(z, c(.25, .75), na.rm = TRUE); iqr <- q[2] - q[1]
    lo <- q[1] - 1.5 * iqr; hi <- q[2] + 1.5 * iqr
    y < lo | y > hi
  }
  for (g in unique(df[[grid_col]][!outlier])) {
    i <- which(df[[grid_col]] == g & !outlier)
    fl <- iqr_flag(v[i])
    outlier[i[fl]] <- TRUE; reason[i[fl]] <- "statistical"
  }
  df$outlier <- outlier; df$outlier_reason <- reason
  df
}

# Observations don't change across the many iterations one worker scores, so
# outliers are flagged and dropped ONCE here (at load time), not per iteration.
# Whatever gets dropped is written to results/<Crop>/obs_outliers.csv so the
# cleaning is auditable rather than silent.
# OBS_FILE overrides which observed-yield file to validate against (default:
# inputs/obs/observations_dedup.csv). Set to a filename under inputs/obs/ (e.g.
# "observations_dedup_detrended.csv", built by 48_detrend_observations.R) to
# validate against detrended yields without permanently replacing the default
# - same non-destructive override pattern as SENS_GRID_IDS/INPUTS_DIR/DB_OVERRIDE.
# `file` lets load_obs() be called more than once against DIFFERENT files (see
# load_obs_pair() below, for scoring against both raw and detrended yields in
# the same run) - defaults to OBS_FILE so every existing single-file caller
# (hpc_run_iterations.R, hpc_benchmark_maize.R, hpc_rasterize_best.R) is
# unaffected.
load_obs <- function(file = Sys.getenv("OBS_FILE", "observations_dedup.csv")) {
  o <- utils::read.csv(file.path(IN, "obs", file), stringsAsFactors = FALSE)
  o <- o[o$Year >= Y0 & o$Year <= Y1 & is.finite(o$yield), ]
  o <- o[o$Crop == OBS_CROP[[CROP]], c("GridID", "Year", "yield", "country")]
  o <- flag_outliers(o, "yield")
  if (any(o$outlier)) {
    out_dir <- file.path(PKG, RESULTS_DIR, CROP); dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
    utils::write.csv(o[o$outlier, ], file.path(out_dir, sprintf("obs_outliers_%s.csv", tools::file_path_sans_ext(file))), row.names = FALSE)
  }
  o[!o$outlier, c("GridID", "Year", "yield", "country")]
}

# 2026-08-14: load BOTH the primary (OBS_FILE) and a comparison observed-yield
# file, so score_iteration() can report validation metrics against each
# side by side in one run (requested: "comparison, actual yields as well as
# detrended yields, two comparison metrics") instead of needing two full
# separate calibration runs to compare. COMPARE_OBS_FILE names the second
# file (default: "observations_dedup.csv", the raw/non-detrended file - the
# natural comparison partner when OBS_FILE is the detrended one). Returns
# list(primary=<data.frame>, compare=<data.frame or NULL if same file/unset>).
load_obs_pair <- function() {
  primary_file <- Sys.getenv("OBS_FILE", "observations_dedup.csv")
  compare_file <- Sys.getenv("COMPARE_OBS_FILE", "observations_dedup.csv")
  primary <- load_obs(primary_file)
  compare <- if (nzchar(compare_file) && compare_file != primary_file) load_obs(compare_file) else NULL
  list(primary = primary, compare = compare, compare_file = compare_file)
}

# ---- run ONE grid chunk: stage a private directory, then call DSSAT ---------
# Everything DSSAT needs is copied in (FileX, .CUL, soil as WA.SOL because DSSAT
# derives the soil filename from the first two characters of the soil ID, and
# only the weather stations this chunk actually references).
run_chunk <- function(j) {
  d <- j$dir; dir.create(d, recursive = TRUE, showWarnings = FALSE)
  unlink(list.files(d, full.names = TRUE))
  file.copy(c(j$snx, j$cul), d)
  if (!is.null(j$spe)) file.copy(j$spe, d)   # per-run RUE/PARSR override, if this row set one
  link_or_copy(j$sol, file.path(d, "WA.SOL"))
  copy_support_files(d)
  ln <- readLines(j$snx, warn = FALSE)
  i <- grep("@L ID_FIELD", ln)[1]
  k <- grep("^@L", ln); k <- k[k > i][1]
  ws <- unique(stats::na.omit(vapply(strsplit(trimws(ln[(i + 1):(k - 1)]), "\\s+"),
    function(x) if (length(x) >= 3) x[3] else NA_character_, "")))
  link_or_copy(file.path(j$wdir, paste0(ws, ".WTH")), d)
  it <- grep("^\\*TREATMENTS", ln)[1]; jt <- grep("^\\*", ln); jt <- jt[jt > it][1]
  ntrt <- sum(grepl("^\\s*[0-9]+\\s", ln[(it + 2):(jt - 1)]))
  bl <- c("$BATCH", "", paste0("@FILEX", strrep(" ", 88), "TRTNO     RP     SQ     OP     CO"))
  for (t in seq_len(ntrt)) bl <- c(bl, sprintf("%-89s%7d%7d%7d%7d%7d", basename(j$snx), t, 1L, 0L, 0L, 0L))
  writeLines(bl, file.path(d, "DSSBatch.v48"))
  old <- setwd(d); on.exit(setwd(old), add = TRUE)
  system2(j$exe, c("N", "DSSBatch.v48"),
         stdout = if (DSSAT_VERBOSE) "" else FALSE, stderr = if (DSSAT_VERBOSE) "" else FALSE)
  if (!file.exists("Summary.OUT")) return(NULL)
  d
}

# ---- run a WHOLE iteration (all its FileX chunks) in ONE DSSAT process -----
# DSSAT's batch format allows a DIFFERENT FileX name on every row (@FILEX is
# a per-row field, not a per-file setting), so every chunk's treatments can
# be listed in ONE combined DSSBatch.v48 and run as a single process instead
# of launching DSSAT once per chunk. Confirmed by direct test: 198 treatments
# (2 chunks) combined finished in 86.2s, versus an implied ~100s for a SINGLE
# 99-treatment chunk alone (0.44 vs 1.01 s/treatment) - each DSSAT launch has
# real, fixed startup cost, and this pays it once per iteration instead of
# once per chunk (24x fewer launches). The chunk FileX files themselves are
# unchanged (still built by prepare_row, still capped near 99 grids each,
# well under any per-file treatment-numbering limit) - only how they are RUN
# changes. Runs directly in the iteration's own directory (pr$rd), so there
# is no longer a need for the per-chunk c01/c02/... subdirectories at all.
# stage_iteration (2026-12-14): everything run_iteration_batch does BEFORE it starts DSSAT (weather links, WA.SOL, DSSATPRO and
# MODEL.ERR, the combined DSSBatch.v48), so the input generator (scripts/93_generate_inputs.R) writes folders that are exactly
# what a run sees. Returns the folder and its treatment count.
stage_iteration <- function(pr) {
  d <- pr$rd
  wdir <- pr$jobs[[1]]$wdir; sol <- pr$jobs[[1]]$sol

  ws <- character(0)
  bl <- c("$BATCH", "", paste0("@FILEX", strrep(" ", 88), "TRTNO     RP     SQ     OP     CO"))
  for (j in pr$jobs) {
    ln <- readLines(j$snx, warn = FALSE)
    i <- grep("@L ID_FIELD", ln)[1]; k <- grep("^@L", ln); k <- k[k > i][1]
    ws <- c(ws, vapply(strsplit(trimws(ln[(i + 1):(k - 1)]), "\\s+"),
      function(x) if (length(x) >= 3) x[3] else NA_character_, ""))
    it <- grep("^\\*TREATMENTS", ln)[1]; jt <- grep("^\\*", ln); jt <- jt[jt > it][1]
    ntrt <- sum(grepl("^\\s*[0-9]+\\s", ln[(it + 2):(jt - 1)]))
    for (t in seq_len(ntrt))
      bl <- c(bl, sprintf("%-89s%7d%7d%7d%7d%7d", basename(j$snx), t, 1L, 0L, 0L, 0L))
  }
  ws <- unique(stats::na.omit(ws))
  link_or_copy(file.path(wdir, paste0(ws, ".WTH")), d)
  link_or_copy(sol, file.path(d, "WA.SOL"))
  copy_support_files(d)
  writeLines(bl, file.path(d, "DSSBatch.v48"))
  list(dir = d, treatments = length(bl) - 3L, stations = length(ws))
}
run_iteration_batch <- function(pr) {
  d <- stage_iteration(pr)$dir; exe <- pr$jobs[[1]]$exe
  old <- setwd(d); on.exit(setwd(old), add = TRUE)
  if (DSSAT_VERBOSE) cat(sprintf("  -> running DSSAT (%d treatment(s) across %d chunk(s))...\n", length(readLines("DSSBatch.v48")) - 3L, length(pr$jobs)))
  system2(exe, c("N", "DSSBatch.v48"),
         stdout = if (DSSAT_VERBOSE) "" else FALSE, stderr = if (DSSAT_VERBOSE) "" else FALSE)
  if (!file.exists("Summary.OUT")) return(NULL)
  d
}

# ---- CHUNK-PARALLEL variant of run_iteration_batch (2026-09-30 request) -----
# Runs this iteration's chunks as SEPARATE, CONCURRENT DSSAT processes (one
# core per chunk, via run_chunk() - unchanged, reused exactly as-is) instead
# of combining them into ONE single-core batch. This is the OPPOSITE tradeoff
# from why run_iteration_batch() above was built: for a cereal, DSSAT's fixed
# per-LAUNCH startup cost dominates a short per-treatment compute cost, so
# combining chunks into one launch wins (measured: 0.44 vs 1.01 s/treatment,
# combined vs alone). For a crop whose bottleneck is per-treatment COMPUTE
# time instead - Cassava's ~360-day cycle vs a cereal's ~120 - the compute
# cost dominates the (same, ~2.3x) per-launch overhead, so running chunks
# truly IN PARALLEL gives a near-linear wall-clock speedup with core count,
# at the cost of using that many more cores for this one iteration (fewer
# OTHER iterations can run concurrently on the same node while this is
# using them). Only worth it for a crop like Cassava; NOT a general
# replacement for run_iteration_batch() - the caller decides which to use.
#
# Merging chunk output (2026-09-30, REVISED after an empirical failure): the
# FIRST version concatenated every chunk's own header+data verbatim, relying
# on read_fw_table()'s existing support for multiple "@"-headed blocks in one
# file (the same mechanism DSSAT itself uses when a run re-emits a header per
# treatment). That hit a reproducible "undefined columns selected" error in
# read_fw_table()'s block-reconciliation code on a REAL 24-chunk Cassava run -
# confirmed, exhaustively, that every one of the 24 chunks' headers were
# byte-identical (same 100 columns, no within-header duplicates, no
# cross-block differences) and the row counts per block were all sane, yet
# the merge still failed. The exact root cause inside that pre-existing
# function was never fully isolated (only reliably reproduced) - it appears
# to be a latent bug only ever exercised now that chunks are genuinely
# separate DSSAT invocations rather than one continuous run.
# Sidestepped entirely rather than chased further: every chunk of the SAME
# iteration shares the SAME DSSAT model/experiment configuration, so their
# headers are guaranteed identical in practice (verified explicitly below,
# not just assumed) - so only ONE header is written (from the first chunk),
# followed by every chunk's DATA rows only (their own repeated header lines
# are dropped before writing). The result has exactly one "@" block, which
# read_fw_table() takes its simple length(blocks)==1L path for - the SAME
# path every other crop's ordinary (non-chunk-parallel) Summary.OUT already
# uses successfully, so this is provably not exposed to the buggy branch at
# all, rather than a smaller chance of hitting it.
run_iteration_batch_parallel <- function(pr, cores) {
  n <- length(pr$jobs)
  nproc <- max(1L, min(cores, n))
  cl <- parallel::makeForkCluster(nproc)
  on.exit(try(parallel::stopCluster(cl), silent = TRUE), add = TRUE)
  if (DSSAT_VERBOSE) cat(sprintf("  -> running DSSAT (%d chunk(s) across %d parallel core(s))...\n", n, nproc))
  dirs <- parallel::parLapply(cl, pr$jobs, function(j) tryCatch(run_chunk(j), error = function(e) NULL))
  ok <- vapply(dirs, function(d) !is.null(d) && file.exists(file.path(d, "Summary.OUT")), logical(1))
  if (!any(ok)) return(NULL)

  chunk_lines <- lapply(dirs[ok], function(d) readLines(file.path(d, "Summary.OUT"), warn = FALSE))
  is_hdr <- lapply(chunk_lines, function(ln) startsWith(trimws(ln), "@"))
  headers <- mapply(function(ln, h) ln[h], chunk_lines, is_hdr, SIMPLIFY = FALSE)
  if (!all(vapply(headers, identical, logical(1), headers[[1]])))
    stop("run_iteration_batch_parallel: chunks produced DIFFERING Summary.OUT headers (", pr$rid,
        ") - cannot merge safely; inspect each chunk's own Summary.OUT under the pre-merge scratch dirs")

  out_path <- file.path(pr$rd, "Summary.OUT")
  con <- file(out_path, "w"); on.exit(close(con), add = TRUE)
  for (i in seq_along(chunk_lines)) {
    if (i == 1L) writeLines(chunk_lines[[i]], con)                  # first chunk: header + data, as-is
    else writeLines(chunk_lines[[i]][!is_hdr[[i]]], con)            # later chunks: data only, own header dropped
  }
  for (d in dirs[ok]) unlink(d, recursive = TRUE)   # per-chunk dirs cleaned up now that the merge is on disk
  pr$rd
}

# ---- write a scaled SPECIES-file parameter (e.g. PARSR) into a private .SPE -
# Used for the "radiation use efficiency" sensitivity: CERES models have no
# coefficient literally named RUE, so PARSR (conversion of solar radiation to
# PAR) is the closest available lever - see scripts/43_smoke_test_new_params.R
# for the reasoning and which crops actually have it (Rice/Cassava do not).
# Unlike .CUL (a rigid fixed-width table), most .SPE parameters are simple
# "KEYWORD value !comment" lines that DSSAT's reader parses freely, so the
# value is replaced textually rather than needing exact column positions.
write_spe_param <- function(src_spe, param, scale, out_spe) {
  ln <- readLines(src_spe, warn = FALSE)
  i <- grep(sprintf("^\\s*%s\\b", param), ln)[1]
  if (is.na(i)) stop("SPE parameter ", param, " not found in ", src_spe)
  m <- regmatches(ln[i], regexec(sprintf("^(\\s*%s\\s+)([-0-9.]+)(.*)$", param), ln[i]))[[1]]
  if (length(m) != 4) stop("could not parse ", param, "'s value in ", src_spe)
  ln[i] <- paste0(m[2], formatC(as.numeric(m[3]) * scale, format = "f", digits = 4), m[4])
  writeLines(ln, out_spe)
}

# ---- IRRIGATION AND NITROGEN MANAGEMENT of a run (2026-10-20) ----------------
# Two sources, both optional and both OFF by default (a run without them is simulated exactly as before):
#  (a) COLUMNS OF THE RUN ROW (the calibration/final database): irr_mode ("rainfed" | "supplemental" | "flood" | "bund" | "flooddrain" | "automatic"), irr_events
#      ("DAP:mm;DAP:mm;..."), irr_irop (IR001 furrow / IR003 flood), fert_dap2 + fert_frac1 (split nitrogen). Used for the rice
#      recalibration (each province is rainfed or irrigated according to its accuracy) and carried into every later run of that province.
#  (b) ADAPTATION SWITCHES (environment): ADAPT_IRR=1 gives every RAINFED run a supplemental irrigation schedule (rice: bunds + 250 mm, see apply_management); ADAPT_N=L1|L2|L3|N<kg> (ADAPT_N_SPLIT=basal: all at sowing) sets the
#      total nitrogen of every grid to the crop's level of the work report (kg N/ha) with the stated split. Runs that are already
#      irrigated by their row (rice) are not irrigated again.
# Event days come from the province's simulated phenology (inputs/adaptation/phenology_by_run.csv: crop, region, EDAP, ADAP, MDAP from the
# W5E5 final run; "ALL" rows are crop-wide fallbacks). The proposed schedule (work report 1, Table 1) is in ADAPT_SCHEDULE.
PHEN <- local({ f <- file.path(IN, "adaptation", "phenology_by_run.csv"); if (file.exists(f)) utils::read.csv(f, stringsAsFactors = FALSE) else NULL })
ADAPT_N_LEVELS <- list(L1 = c(Maize = 8, Sorghum = 8, PearlMillet = 8, Rice = NA, Cassava = NA),
                       L2 = c(Maize = 45, Sorghum = 40, PearlMillet = 40, Rice = 60, Cassava = 60),
                       L3 = c(Maize = 90, Sorghum = 60, PearlMillet = 46, Rice = 90, Cassava = 90))
# split of the nitrogen: share at sowing and day of the second application (days after planting); L1 (micro-dose) is a single application
ADAPT_N_SPLIT <- list(cereal = c(frac1 = 1 / 3, dap2 = 30), Cassava = c(frac1 = 0.5, dap2 = 60))
phen_of <- function(crop, region) {
  z <- if (is.null(PHEN)) NULL else PHEN[PHEN$crop == crop & PHEN$region == region, ]
  if (is.null(z) || !nrow(z)) z <- if (is.null(PHEN)) NULL else PHEN[PHEN$crop == crop, ]
  if (is.null(z) || !nrow(z)) return(c(ADAP = NA_real_, MDAP = NA_real_))
  c(ADAP = stats::median(suppressWarnings(as.numeric(z$ADAP)), na.rm = TRUE), MDAP = stats::median(suppressWarnings(as.numeric(z$MDAP)), na.rm = TRUE))
}
# the supplemental schedule of a crop: returns list(events = "DAP:mm;...", irop = code)
SUPP_RICE_TOTAL_MM <- suppressWarnings(as.numeric(Sys.getenv("SUPP_RICE_TOTAL_MM", "250"))); if (!is.finite(SUPP_RICE_TOTAL_MM) || SUPP_RICE_TOTAL_MM < 50) SUPP_RICE_TOTAL_MM <- 250
supp_schedule <- function(crop, ph, total = SUPP_RICE_TOTAL_MM) {
  adap <- ph[["ADAP"]]; mdap <- ph[["MDAP"]]
  if (crop %in% c("Maize", "Sorghum", "PearlMillet")) {
    a <- if (is.finite(adap) && adap > 0) adap else if (is.finite(mdap)) 0.55 * mdap else 60
    d <- round(a + c(-7, 7, 21)); mm <- c(40, 40, 40); irop <- "IR001"          # around anthesis and early grain filling
  } else if (crop == "Rice") {
    m <- if (is.finite(mdap) && mdap > 0) mdap else 120
    ne <- max(1L, as.integer(round(total / 50)))                       # events of 50 mm; SUPP_RICE_TOTAL_MM (env, default 250 = 5 events; was 4 x 40 = 160 until 2026-10-20)
    d <- round(m * (if (ne == 1L) 0.5 else seq(0.25, 0.85, length.out = ne))); mm <- rep(50, ne); irop <- "IR003"   # tillering to grain filling, flood depth in mm
  } else {                                                                      # Cassava: establishment and the start of the dry season
    d <- c(14, 35, 180, 210, 240); mm <- rep(30, 5); irop <- "IR001"
  }
  keep <- d >= 1 & (!is.finite(mdap) | crop == "Cassava" | d < mdap - 2)
  list(events = paste0(d[keep], ":", mm[keep], collapse = ";"), irop = irop)
}
# PADDY FLOOD of rice (2026-10-20, "basal irrigation 50 mm flood"): a standing flood kept at FLOOD_DEPTH_MM from the planting day, held by field bunds.
# DSSAT's own paddy examples (Rice/IRPL8501.RIX, IRMZ8601.RIX) use the four operations written here on the planting day: IR010 puddling (0 = not
# puddled), IR008 percolation rate (2 mm/day), IR009 bund height (mm), IR011 constant flood depth (mm). The model tops the flood up whenever
# percolation or evaporation lowers it, so the irrigation total (IRCM) is an RESULT of the run (several hundred mm), not an input. Without the
# bund and percolation operations DSSAT stops with "Invalid combination of flooded field parameters". Rice only.
FLOOD_DEPTH_MM <- suppressWarnings(as.numeric(Sys.getenv("FLOOD_DEPTH_MM", "30"))); if (!is.finite(FLOOD_DEPTH_MM) || FLOOD_DEPTH_MM <= 0) FLOOD_DEPTH_MM <- 30
# Kinds (irr_mode): "flood" = bunds + constant flood from planting; "bund" = bunded rainfed paddy (bunds and percolation only, NO irrigation: the field keeps rain
# water, as in rainfed lowland rice); "basal" = bunded field flooded ONCE to FLOOD_DEPTH_MM on the planting day (IR006), then rain only; "flooddrain" = flood with a mid-season drainage (days 0.60 to 0.70 of the median maturity day, bund and flood lowered to 5 mm).
flood_schedule <- function(crop, ph, kind = "flood", depth_mm = FLOOD_DEPTH_MM) {
  if (crop != "Rice") stop("the paddy modes (flood, bund, flooddrain) exist for Rice only, not ", crop)
  bund <- as.integer(max(100, depth_mm + 50)); dep <- as.integer(depth_mm)
  ev <- if (kind == "bund") sprintf("0:0:IR010;0:2:IR008;0:%d:IR009", bund) else if (kind == "basal") sprintf("0:0:IR010;0:2:IR008;0:%d:IR009;0:%d:IR006", bund, dep) else sprintf("0:0:IR010;0:2:IR008;0:%d:IR009;0:%d:IR011", bund, dep)
  if (kind == "flooddrain") {
    m <- if (is.finite(ph[["MDAP"]]) && ph[["MDAP"]] > 0) ph[["MDAP"]] else 110
    ev <- paste0(ev, sprintf(";%d:5:IR011;%d:5:IR009;%d:%d:IR009;%d:%d:IR011", round(0.60 * m), round(0.60 * m), round(0.70 * m), bund, round(0.70 * m), dep))
  }
  list(events = ev, irop = "IR011")
}
# Practice names in the run table column irr_mode: rainfed | bund | supp<mm> (rice: supplement of that total, 50 mm events, e.g. supp250, supp350) |
# flood<mm> (rice: paddy flood of that depth, e.g. flood30, flood50) | plus the older names supplemental (= SUPP_RICE_TOTAL_MM), flood (= FLOOD_DEPTH_MM), basal, flooddrain, automatic.
parse_practice <- function(mode0) {
  if (grepl("^supp[0-9]+$", mode0)) return(list(mode = "supplemental", total = as.numeric(sub("^supp", "", mode0))))
  if (grepl("^flood[0-9]+$", mode0)) return(list(mode = "flood", depth = as.numeric(sub("^flood", "", mode0))))
  if (grepl("^bundsupp[0-9]+$", mode0)) return(list(mode = "bundsupp", total = as.numeric(sub("^bundsupp", "", mode0))))
  list(mode = mode0)
}
apply_management <- function(gdb, row, crop) {
  mode0 <- if ("irr_mode" %in% names(row) && !is.na(row$irr_mode) && nzchar(as.character(row$irr_mode))) tolower(as.character(row$irr_mode)) else "rainfed"
  reg <- if ("region" %in% names(row)) as.character(row$region) else NA_character_
  pr <- parse_practice(mode0); mode0 <- pr$mode
  # (b, rice) adaptation irrigation for rice (2026-10-25): water without bunds runs off in the model, so a rice province that is rainfed, bunded
  # without irrigation, or on a supplement without bunds gets bunds + ADAPT_RICE_SUPP_MM (default 250 mm, 50 mm events) as the measure.
  # Provinces already on flood or bunds + supplement keep their calibrated practice (no second irrigation).
  if (identical(Sys.getenv("ADAPT_IRR", ""), "1") && crop == "Rice" && mode0 %in% c("rainfed", "bund", "supplemental", "supp")) {
    amm <- suppressWarnings(as.numeric(Sys.getenv("ADAPT_RICE_SUPP_MM", "250"))); if (!is.finite(amm) || amm < 50) amm <- 250
    mode0 <- "bundsupp"; pr$total <- amm
  }
  if (!"irrigation" %in% names(gdb)) gdb$irrigation <- "rainfed"
  # (a) the row's own irrigation
  if (mode0 %in% c("supplemental", "supp")) {
    ev <- if ("irr_events" %in% names(row) && !is.na(row$irr_events) && nzchar(as.character(row$irr_events))) list(events = as.character(row$irr_events), irop = if ("irr_irop" %in% names(row) && !is.na(row$irr_irop) && nzchar(as.character(row$irr_irop))) as.character(row$irr_irop) else "IR001")
          else supp_schedule(crop, phen_of(crop, reg), if (is.null(pr$total)) SUPP_RICE_TOTAL_MM else pr$total)
    gdb$irrigation <- "supplemental"; gdb$irr_events <- ev$events; gdb$irr_irop <- ev$irop
  } else if (mode0 == "bundsupp") {                                   # bunded field + scheduled irrigation events (rice): the bund operations of "bund" plus the supplement of that total
    sp <- supp_schedule(crop, phen_of(crop, reg), if (is.null(pr$total)) SUPP_RICE_TOTAL_MM else pr$total)
    gdb$irrigation <- "supplemental"; gdb$irr_events <- paste0(flood_schedule(crop, phen_of(crop, reg), "bund")$events, ";", sp$events); gdb$irr_irop <- sp$irop
  } else if (mode0 %in% c("flood", "paddy", "bund", "flooddrain", "basal")) {
    ev <- if ("irr_events" %in% names(row) && !is.na(row$irr_events) && nzchar(as.character(row$irr_events))) list(events = as.character(row$irr_events), irop = "IR011") else flood_schedule(crop, phen_of(crop, reg), if (mode0 %in% c("bund", "flooddrain", "basal")) mode0 else "flood", if (is.null(pr$depth)) FLOOD_DEPTH_MM else pr$depth)
    gdb$irrigation <- "supplemental"; gdb$irr_events <- ev$events; gdb$irr_irop <- ev$irop
  } else if (mode0 %in% c("automatic", "auto", "irrigated")) {
    gdb$irrigation <- "automatic"
  } else if (identical(Sys.getenv("ADAPT_IRR", ""), "1")) {        # (b) adaptation: only runs that are still rainfed
    ev <- supp_schedule(crop, phen_of(crop, reg)); gdb$irrigation <- "supplemental"; gdb$irr_events <- ev$events; gdb$irr_irop <- ev$irop
  }
  # nitrogen: the row's own split columns, then the adaptation level
  if ("fert_dap2" %in% names(row) && is.finite(suppressWarnings(as.numeric(row$fert_dap2))) && "fert_frac1" %in% names(row) && is.finite(suppressWarnings(as.numeric(row$fert_frac1)))) {
    gdb$fert_dap2 <- as.numeric(row$fert_dap2); gdb$fert_frac1 <- as.numeric(row$fert_frac1)
  }
  lv <- toupper(Sys.getenv("ADAPT_N", ""))
  if (nzchar(lv)) {
    basal <- identical(toupper(Sys.getenv("ADAPT_N_SPLIT", "")), "BASAL")           # ADAPT_N_SPLIT=basal: the whole amount at sowing, no second application
    if (!lv %in% names(ADAPT_N_LEVELS) && !grepl("^N[0-9.]+$", lv)) stop("ADAPT_N must be L1, L2, L3 or N<kg> (e.g. N40), got: ", lv)
    kg <- if (grepl("^N[0-9.]+$", lv)) as.numeric(sub("^N", "", lv)) else ADAPT_N_LEVELS[[lv]][[crop]]   # N<kg> = that many kg N/ha for every crop
    if (is.finite(kg)) {
      gdb$fert_n <- kg
      if (!basal && !grepl("^N[0-9.]+$", lv) && lv != "L1") { sp <- if (crop == "Cassava") ADAPT_N_SPLIT$Cassava else ADAPT_N_SPLIT$cereal; gdb$fert_frac1 <- sp[["frac1"]]; gdb$fert_dap2 <- sp[["dap2"]] }
    } else message(sprintf("ADAPT_N=%s has no level for %s: nitrogen unchanged", lv, crop))
  }
  gdb
}

# ---- turn ONE calibration row into a set of ready-to-run chunk jobs ----------
# The row's coefficients are written as a new cultivar CAL001 in a private .CUL;
# its fertiliser factor and sowing offset are applied to the per-grid database;
# the grid is then split into chunks of CHUNK cells, one FileX each.
#
# Three optional sensitivity columns, all NA/absent on ordinary production
# rows (fully backward compatible - a row that doesn't set them behaves
# exactly as before):
#   density_pct  scales plant population (PPOP+PPOE) by (1 + pct/100)
#   fert_abs_kg  ABSOLUTE fertiliser kg/ha, uniform across every grid -
#                overrides the normal per-grid ISIMIP-rate x fert_factor
#                scaling entirely when present and finite
#   rue_pct      scales PARSR by (1 + pct/100) via a private per-run .SPE
#                (Maize/Sorghum/PearlMillet only - see write_spe_param above)
# AUTOMATIC PLANTING (Ponraj, 2026-10-30, recalibration with automatic planting). Environment switches, unset = unchanged
# (planting on the calibrated date, PLANT=R):
#   AUTO_PLANT=F        plant on the first day of the window on which the soil conditions are met; if they never are, plant on
#                       the last day of the window (forced). AUTO_PLANT=A: conditions only (no planting if never met).
#   AUTO_WINDOW_FILE    sowing file (inputs/sowing/) whose first_doy..last_doy is each cell's window; default = SOWING_FILE
#   AUTO_WINDOW_CENTER=calibrated  window = the run's own sowing day (calibrated date: sowing file date + sow_offset)
#                       +/- AUTO_WINDOW_HALF days (default 15), instead of the sowing file's window (2026-10-31)
#                       (column auto_window_half of the run database overrides AUTO_WINDOW_HALF for that run, 2026-11-01)
#   AUTO_PH2OL, AUTO_PH2OU   soil water, lower and upper limit, % of available water; AUTO_PH2OD depth checked (cm)
#   AUTO_PSTMN, AUTO_PSTMX   soil temperature limits (C). Each one unset: the value of automatic_management.csv.
# The sowing date of the run (calibrated date + sow_offset) no longer sets the sowing day. A cell without a window gets
# its run sowing day +/- 15 days.
# Window shift (2026-10-31, the window is calibrated too): column win_shift of the run database moves the whole window by
# that many days (e.g. -30, -15, 0, 15, 30); absent = 0.
# Per-run conditions (2026-10-31, sowing-condition test): columns auto_plant (F/A), auto_ph2ol, auto_ph2ou, auto_ph2od,
# auto_pstmn, auto_pstmx of the run database override the AUTO_* environment values for that run.
apply_auto_plant <- function(gdb, opt, shift = 0, row = NULL) {
  opt <- toupper(opt)
  if (!opt %in% c("F", "A")) stop("AUTO_PLANT must be F or A, got: ", opt)
  wf <- Sys.getenv("AUTO_WINDOW_FILE", "")
  # window centre (2026-11-05): "calibrated" = the run's sowing day (sowing file date + sow_offset); "fao" = the sowing file's
  # own date (FAO calendar, sowing_doy, before any sow_offset). Column auto_window_center of the run database overrides it.
  ctr <- tolower(Sys.getenv("AUTO_WINDOW_CENTER", ""))
  if (!is.null(row) && "auto_window_center" %in% names(row) && !is.na(row$auto_window_center) && nzchar(as.character(row$auto_window_center))) ctr <- tolower(as.character(row$auto_window_center))
  if (ctr %in% c("calibrated", "fao")) {
    h <- suppressWarnings(as.integer(Sys.getenv("AUTO_WINDOW_HALF", "15")))
    if (!is.null(row) && "auto_window_half" %in% names(row)) { rh <- suppressWarnings(as.integer(row$auto_window_half)); if (is.finite(rh)) h <- rh }   # per-run width (2026-11-01)
    if (!is.finite(h) || h < 1L) h <- 15L
    c0 <- as.integer(substr(gdb$plant_date, 5, 7))
    if (ctr == "fao") { fd <- suppressWarnings(as.integer(wv$sowing_doy[match(gdb$grid_id, wv$GridID)])); c0 <- ifelse(is.finite(fd), fd, c0) }
    aw <- data.frame(GridID = gdb$grid_id, first_doy = c0 - h, last_doy = c0 + h)
  } else aw <- if (nzchar(wf)) { z <- utils::read.csv(file.path(IN, "sowing", wf), stringsAsFactors = FALSE); z[z$crop == CROP, ] } else wv
  i <- match(gdb$grid_id, aw$GridID)
  f <- suppressWarnings(as.integer(aw$first_doy[i])); l <- suppressWarnings(as.integer(aw$last_doy[i]))
  miss <- !is.finite(f) | !is.finite(l)
  if (any(miss)) {
    p <- as.integer(substr(gdb$plant_date[miss], 5, 7)); f[miss] <- p - 15L; l[miss] <- p + 15L
    message(sprintf("  AUTO_PLANT: %d of %d cells have no window in the sowing file: sowing day +/- 15 days", sum(miss), length(f)))
  }
  f <- f + as.integer(round(shift)); l <- l + as.integer(round(shift))
  f <- pmax(1L, pmin(365L, f))
  roll <- l < f | l > 365L                        # window running into the next year
  l <- ifelse(l > 365L, l - 365L, l)
  gdb$pfrst <- sprintf("%02d%03d", Y0 %% 100, f)
  gdb$plast <- sprintf("%02d%03d", (Y0 + roll) %% 100, l)
  for (k in c("PH2OL", "PH2OU", "PH2OD", "PSTMN", "PSTMX")) {
    v <- suppressWarnings(as.numeric(Sys.getenv(paste0("AUTO_", k), "")))
    rc <- paste0("auto_", tolower(k))
    if (!is.null(row) && rc %in% names(row)) { rv <- suppressWarnings(as.numeric(row[[rc]])); if (is.finite(rv)) v <- rv }
    if (is.finite(v)) gdb[[tolower(k)]] <- v
  }
  gdb$plant_opt <- opt
  gdb
}

# AUTOMATIC SOWING PER GRID CELL (2026-11-02, adaptation run): AUTO_CELL_FILE = csv with GridID, ph2od, ph2ol, window_half
# and win_shift (one row per cell; "{crop}" in the path is replaced by the crop name). Every listed cell is sown with
# PLANT=F: on the first day with soil water >= ph2ol % of available water over the top ph2od cm, inside the window
# calibrated sowing date (or the FAO date if the file has center = fao) + win_shift +/- window_half days, else on the last
# day of the window. Cells not in the file keep
# their fixed calibrated date. Unset: no change.
auto_cells <- local({ cache <- NULL; function() {
  f <- Sys.getenv("AUTO_CELL_FILE", ""); if (!nzchar(f)) return(NULL)
  f <- gsub("{crop}", CROP, f, fixed = TRUE)
  if (is.null(cache)) { if (!file.exists(f)) f <- file.path(PKG, f)
    if (!file.exists(f)) { message("AUTO_CELL_FILE not found for ", CROP, " (", f, "): fixed sowing dates kept"); cache <<- data.frame() }
    else cache <<- utils::read.csv(f, stringsAsFactors = FALSE) }
  cache } })
apply_auto_cells <- function(gdb) {
  ac <- auto_cells(); if (is.null(ac) || !nrow(ac)) return(gdb)
  i <- match(gdb$grid_id, ac$GridID); k <- which(!is.na(i)); if (!length(k)) return(gdb)
  a <- ac[i[k], ]
  p <- as.integer(substr(gdb$plant_date[k], 5, 7))
  if ("center" %in% names(a)) {                     # 2026-11-05: column center = "fao" puts the window around the FAO date
    fz <- tolower(as.character(a$center)) == "fao"; fd <- suppressWarnings(as.integer(wv$sowing_doy[match(gdb$grid_id[k], wv$GridID)]))
    p <- ifelse(fz & is.finite(fd), fd, p)
  }
  p <- p + as.integer(round(a$win_shift))
  f <- pmax(1L, pmin(365L, p - as.integer(a$window_half))); l <- p + as.integer(a$window_half)
  roll <- l > 365L; l <- ifelse(roll, l - 365L, l)
  gdb$pfrst[k] <- sprintf("%02d%03d", Y0 %% 100, f); gdb$plast[k] <- sprintf("%02d%03d", (Y0 + roll) %% 100, l)
  gdb$ph2ol[k] <- a$ph2ol; gdb$ph2od[k] <- a$ph2od; gdb$ph2ou[k] <- 100; gdb$pstmn[k] <- 10; gdb$pstmx[k] <- 40
  gdb$plant_opt[k] <- "F"
  gdb
}

# SIMULATION START BEFORE THE SOWING WINDOW (2026-11-04): SPINUP_DAYS=<n> (environment) starts every season of a grid sown
# automatically (PLANT=A or F) n days before its sowing window opens (PFRST), so the soil water on the sowing days comes from
# the weather of those n days and not from the starting values (column sdate, read by build_filex as SDATE and ICDAT).
# Windows opening before day n+1 start on 1 January (counted in the log). Unset or 0: every season starts on 1 January,
# as before. Grids with a fixed sowing date are not changed.
apply_spinup <- function(gdb, rid = "") {
  n <- suppressWarnings(as.integer(Sys.getenv("SPINUP_DAYS", "0")))
  if (!is.finite(n) || n <= 0L || !all(c("pfrst", "plant_opt") %in% names(gdb))) return(gdb)
  k <- which(toupper(as.character(gdb$plant_opt)) %in% c("A", "F") & !is.na(gdb$pfrst) & nzchar(as.character(gdb$pfrst)))
  if (!length(k)) return(gdb)
  d <- as.integer(substr(sprintf("%05d", as.integer(gdb$pfrst[k])), 3, 5)) - n
  early <- d < 1L; d[early] <- 1L
  if (!"sdate" %in% names(gdb)) gdb$sdate <- NA_character_
  gdb$sdate[k] <- sprintf("%04d%03d", Y0, d)
  if (any(early)) message(sprintf("  %s: %d of %d automatic-sowing grids open their window before day %d; they start on 1 January", rid, sum(early), length(k), n + 1L))
  gdb
}

cell_mgmt <- local({ cache <- NULL; function() {
  f <- Sys.getenv("CELL_MGMT_FILE", ""); if (!nzchar(f)) return(NULL)
  if (is.null(cache)) { if (!file.exists(f)) f <- file.path(PKG, f); cache <<- utils::read.csv(f, stringsAsFactors = FALSE) }
  cache } })

prepare_row <- function(row, pars, workdir) {
  rid <- row$run_id
  rd <- file.path(workdir, rid); dir.create(rd, recursive = TRUE, showWarnings = FALSE)
  cul <- file.path(rd, basename(meta$cultivar_file))
  write_cultivar_to_cul(meta$cultivar_file,
    vapply(pars, function(p) as.numeric(row[[p]]), numeric(1)), cul,
    code = "CAL001", name = substr(paste0("CAL ", rid), 1, 16))

  # radiation use efficiency sensitivity (NA on ordinary rows - see above).
  # Written into a PRIVATE .SPE inside this run's own directory: DSSAT checks
  # its current working directory for a same-named support file before
  # falling back to DSSATPRO's configured Genotype path, the same mechanism
  # the per-run .CUL already relies on. When NA, spe stays NULL and the
  # SHARED inputs/genotype/*.SPE stays in force via the normal lookup,
  # completely unchanged from every run before this feature existed.
  spe <- NULL
  if ("rue_pct" %in% names(row) && is.finite(row$rue_pct)) {
    spe <- file.path(rd, basename(meta$species_file))
    write_spe_param(meta$species_file, "PARSR", 1 + row$rue_pct / 100, spe)
  }

  gdb <- assemble_grid_db(file.path(IN, "project", CROP), CROP, "CAL001", Y0)
  # WEATHER_SUFFIX (2026-10-11): weather station = <GridID><suffix> (YY of the first year + NN years, e.g. 6061 for
  # 1960 with 61 years). Default: the weather_id of grid_main.csv (<GridID>7941 for W5E5), unchanged.
  wsuf <- Sys.getenv("WEATHER_SUFFIX", "")
  if (nzchar(wsuf)) gdb$weather <- paste0(gdb$grid_id, wsuf)

  # optional: restrict to a handful of grids. TWO mechanisms, PER-ROW takes
  # priority: a "target_grid_ids" column on the row itself (comma-separated
  # GridIDs, 2026-08-24 - spatially-targeted round-2 calibration, where a
  # combination is only meant to fit one specific grid or region and running
  # it across the whole 2,359-grid domain would be pure waste). Falls back to
  # the job-wide SENS_GRID_IDS env var (unchanged, still used by the OFAT
  # sensitivity-test scripts) when the row has no such column/value; no-op
  # (full domain) when neither is set.
  row_ids <- if ("target_grid_ids" %in% names(row)) row[["target_grid_ids"]] else NA
  has_row_ids <- !is.na(row_ids) && nzchar(trimws(as.character(row_ids)))
  ids <- if (has_row_ids) {
    strsplit(as.character(row_ids), ",")[[1]]
  } else {
    sens_ids <- Sys.getenv("SENS_GRID_IDS", "")
    if (nzchar(sens_ids)) strsplit(sens_ids, ",")[[1]] else character(0)
  }
  if (length(ids)) gdb <- gdb[gdb$grid_id %in% ids, , drop = FALSE]

  # fertiliser: an ABSOLUTE kg/ha override (uniform across every grid) wins
  # when present and finite; otherwise the existing PERCENTAGE scaling of
  # each grid's own ISIMIP-derived rate - unchanged for the production db,
  # which never sets fert_abs_kg (the column will not even exist on those rows).
  # CELL_MGMT_FILE (2026-10-31, coefficient-sensitivity test): csv with GridID and any of sow_offset, fert_abs_kg, fert_factor,
  # density_pct. Cells listed there take THESE values instead of the run row's (each cell keeps its province's calibrated
  # management while the coefficients vary). Unset: the run row's values for every cell, unchanged.
  cm <- cell_mgmt(); ci <- if (is.null(cm)) rep(NA_integer_, nrow(gdb)) else match(gdb$grid_id, cm$GridID)
  rv <- function(col) if (col %in% names(row)) suppressWarnings(as.numeric(row[[col]])) else NA_real_
  cv <- function(col) { v <- rep(rv(col), nrow(gdb)); if (!is.null(cm) && col %in% names(cm)) v[!is.na(ci)] <- cm[[col]][ci[!is.na(ci)]]; v }
  fa <- cv("fert_abs_kg"); ff <- cv("fert_factor"); dp <- cv("density_pct"); so <- cv("sow_offset")
  gdb$fert_n <- ifelse(is.finite(fa), fa, suppressWarnings(as.numeric(gdb$fert_n)) * ff)

  # sowing density sensitivity: scales plant population (writes to BOTH PPOP
  # and PPOE, R/filex.R) by (1 + density_pct/100). -99 ("not specified for
  # this grid") and non-positive values are left untouched, not scaled.
  pp <- suppressWarnings(as.numeric(gdb$plant_pop))
  ok <- is.finite(pp) & pp > 0 & is.finite(dp)
  gdb$plant_pop[ok] <- pp[ok] * (1 + dp[ok] / 100)

  # sowing date = each grid's NOMINAL date (sowing_doy) + this row's signed
  # offset (e.g. -30..+30). Automatic soil-water planting was unreliable, so
  # the date is explicit. The offset is NOT clamped to the observed window (the
  # extreme +/-30 dates may legitimately fall outside it - that is the point of
  # the sweep); only guarded to a valid day-of-year. Grids missing a nominal
  # date fall back to the grid database's own plant_date.
  i <- match(gdb$grid_id, wv$GridID)
  pdoy <- wv$sowing_doy[i] + so
  miss <- !is.finite(pdoy)
  pdoy[miss] <- suppressWarnings(as.integer(substr(gdb$plant_date[miss], 5, 7)))
  # SOW_SHIFT (2026-10-26, sowing-date analysis): environment, days added to the CALIBRATED sowing date of every grid
  # (e.g. -20, -10, 10, 20). Unset or 0 = unchanged. The shifted date may lie beyond the +/-30 days of the calibration search.
  sow_shift <- suppressWarnings(as.numeric(Sys.getenv("SOW_SHIFT", "0")))
  if (is.finite(sow_shift) && sow_shift != 0) {
    pdoy <- pdoy + sow_shift
    nclip <- sum(pdoy < 1 | pdoy > 365, na.rm = TRUE)
    if (nclip) message(sprintf("  %s: SOW_SHIFT=%+g puts %d of %d grids outside day 1-365; their sowing day is held at the year limit", rid, sow_shift, nclip, length(pdoy)))
  }
  pdoy <- pmax(1L, pmin(365L, as.integer(pdoy)))     # keep a valid DOY
  gdb$plant_date <- sprintf("%04d%03d", Y0, pdoy)
  gdb <- apply_management(gdb, row, CROP)        # irrigation and split nitrogen of this run (row columns and ADAPT_* switches)
  gdb <- apply_auto_cells(gdb)                                                        # AUTO_CELL_FILE (per-cell automatic sowing)
  ap <- Sys.getenv("AUTO_PLANT", "")
  if ("auto_plant" %in% names(row) && !is.na(row$auto_plant) && nzchar(as.character(row$auto_plant))) ap <- as.character(row$auto_plant)
  if (identical(ap, "FALSE")) ap <- "F"                                               # read.csv turns a column of "F" into FALSE
  if (nzchar(ap)) {                                                                   # automatic planting (see apply_auto_plant)
    ws <- if ("win_shift" %in% names(row)) suppressWarnings(as.numeric(row$win_shift)) else 0
    gdb <- apply_auto_plant(gdb, ap, if (is.finite(ws)) ws else 0, row)
  }
  gdb <- apply_spinup(gdb, rid)                                                       # SPINUP_DAYS (simulation start before the window)

  # harvest timing override (Cassava-only sensitivity parameter -- reported
  # HARVS=R harvest date = planting + harvest_dap days). Absent/non-finite
  # falls back to build_filex()'s own 360L default, unchanged for every
  # existing production row (this column will not even exist on those rows).
  harvest_dap <- if ("harvest_dap" %in% names(row) && is.finite(row$harvest_dap)) row$harvest_dap else 360L

  idx <- split(seq_len(nrow(gdb)), ceiling(seq_len(nrow(gdb)) / CHUNK))
  jobs <- lapply(seq_along(idx), function(k) {
    # The FileX base name must be EXACTLY 8 characters: it becomes the
    # EXP.DETAILS code, and a shorter one makes DSSAT write NUL bytes into
    # Summary.OUT, which truncates every line and silently voids the run.
    # "CAL" + 2-char crop code + 3-digit chunk = 8.
    base <- sprintf("CAL%s%03d", toupper(meta$cr), k)
    if (nchar(base) != 8L) stop("FileX base must be 8 characters, got: ", base)
    f <- file.path(rd, paste0(base, ".SNX"))
    build_filex(meta, gdb[idx[[k]], ], f, nyers = Y1 - Y0 + 1L,
                start_year = Y0, harvest_dap = harvest_dap, ic_layers = ic)
    list(rid = rid, snx = f, cul = cul, spe = spe, sol = sol, wdir = wdir, exe = EXE,
         dir = file.path(rd, sprintf("c%02d", k)),
         chunk = k, n_chunks = length(idx))   # for progress logging only
  })
  list(rid = rid, row = row, rd = rd, jobs = jobs)
}

# ---- harvest per grid-year results out of the finished chunk directories -----
collect_rows <- function(dirs, yield_col) {
  if (!length(dirs)) return(NULL)
  do.call(rbind, lapply(dirs, function(p) {
    x <- tryCatch(read_summary(p), error = function(e) NULL); if (is.null(x)) return(NULL)
    tn <- names(x)[startsWith(names(x), "TNAM")][1]
    x <- add_phenology(x)
    # Year for obs-matching: HYEAR (DSSAT's own computed harvest/production
    # year) instead of the planting year derived from PDAT. 2026-08-19: a
    # season that runs long enough to cross a calendar year boundary (common
    # for PearlMillet at some grids/cultivars - genetic-coefficient
    # investigation found no combination that avoids it entirely, and it
    # turns out Maize/other crops rarely hit it, so it wasn't visible there)
    # was being matched against observations under its PLANTING year, while
    # observed yield is conventionally recorded by harvest/production year -
    # a systematic mismatch for every such row, regardless of GridID being
    # otherwise correct. HYEAR is already computed by DSSAT itself; fall back
    # only if HYEAR is missing/invalid - using PDAT's year for most crops,
    # but MDAT's year (maturity date) for Cassava specifically, since its
    # harvest can land 300-420 days after planting: PDAT's year would be a
    # far worse fallback approximation of the true harvest year than MDAT's.
    hy <- suppressWarnings(as.integer(x$HYEAR))
    py <- as.integer(substr(sprintf("%07d", as.integer(x$PDAT)), 1, 4))
    fallback <- if (identical(CROP, "Cassava")) {
      my <- as.integer(substr(sprintf("%07d", as.integer(x$MDAT)), 1, 4))
      ifelse(is.finite(my) & my > 0, my, py)
    } else py
    yr <- ifelse(is.finite(hy) & hy > 0, hy, fallback)
    data.frame(GridID = trimws(x[[tn]]),
               Year = yr,
               sim = suppressWarnings(as.numeric(x[[yield_col]])),
               PDOY = x$PDOY, EDAP = x$EDAP, ADAP = x$ADAP, MDAP = x$MDAP,
               EM2MAT = x$EM2MAT, stringsAsFactors = FALSE)
  }))
}

metrics_of <- function(sim, ob) {
  # deliberately no "n" here - every caller already tracks its own row count
  # (n_obs/n_grids in the summary, n=nrow(z) in agg()); adding one here just
  # collided with agg()'s and produced a spurious "n.1" column
  m <- compute_all_metrics(sim, ob)
  c(R2 = unname(m["r2"]), r = unname(m["r"]),
    d = unname(m["d_index"]), MAE = unname(m["mae"]), RMSE = unname(m["rmse"]),
    nRMSE = unname(m["nrmse"]), NSE = unname(m["nse"]), PBIAS = unname(m["pbias"]))
}

# How many iterations to prepare at once so every core on the node has work.
# One iteration is only ceiling(2359/99)=24 chunks; on a 128-core node that
# would idle 104 cores, so several iterations are pooled into one job list.
# (Only used by hpc_export_yields_xlsx.R and hpc_rasterize_best.R, which each
# run a small, fixed handful of iterations and want them finished fast - the
# main calibration in hpc_run_iterations.R instead gives each core a whole
# iteration to itself; see the comment there for why.)
pool_width <- function(cores) {
  cpr <- ceiling(NGRID / CHUNK)
  list(chunks_per_run = cpr, rows_at_once = max(1L, floor(cores / cpr)))
}

# ---- score ONE finished iteration: grid/region/country/summary tables -------
# sim/obs mean/min/max at grid level are TEMPORAL (one cell, its own matched
# years); at region/country level they are SPATIO-TEMPORAL (every grid AND
# every matched year in that unit pooled together). Ported out of the old
# per-batch worker so both the per-core calibration loop and any future
# caller score an iteration identically.
# ov_compare (optional, 2026-08-14): a SECOND observed-yield data.frame (same
# GridID/Year/yield/country shape as ov) to ALSO score this iteration's
# simulated output against, e.g. raw yields when ov is detrended (see
# load_obs_pair()). Adds a parallel set of "<metric>_compare" columns to the
# summary row so both validations are visible side by side from one run,
# without needing to run the whole calibration twice. NULL (default) skips
# this entirely - every existing caller that doesn't pass it is unaffected.
score_iteration <- function(pr, ds, mins, pars, yc, ov, ov_compare = NULL) {
  rid <- pr$rid; row <- pr$row
  s <- collect_rows(ds, yc)
  # HPC_KEEP_FAILED_SCRATCH=1 preserves a failed run's whole directory (its
  # DSSBatch.v48, .CUL, and -- if DSSAT got that far -- Summary.OUT/ERROR.OUT/
  # WARNING.OUT) instead of deleting it, so a systemic failure can actually be
  # diagnosed. Unset (the default) always deletes immediately, since a full
  # production run generates tens of thousands of these and disk space is the
  # normal priority.
  # HPC_KEEP_FAILED_SCRATCH must protect EVERY failure return below, not just
  # this first one - it used to unlink() unconditionally right here whenever
  # collect_rows() succeeded, so a LATER failure (e.g. the merge-against-obs
  # producing zero rows, a real and distinct failure mode from DSSAT itself
  # never producing Summary.OUT) silently deleted the directory regardless of
  # the flag, defeating the whole point of setting it for that failure class.
  keep_failed <- nzchar(Sys.getenv("HPC_KEEP_FAILED_SCRATCH", ""))
  # HPC_KEEP_SCRATCH=1 (2026-09-28 request) preserves EVERY iteration's
  # directory, success or failure - HPC_KEEP_FAILED_SCRATCH above only ever
  # protected the "totally failed, no usable rows" path; a run that DID
  # produce a Summary.OUT and got scored (e.g. some individual treatments hit
  # "Crop failure - growth program terminated" but the batch as a whole still
  # completed) fell through to the unconditional unlink() below regardless,
  # deleting WARNING.OUT/ERROR.OUT before they could be inspected. Only for
  # small manual test runs (like run_sowing_test.sh) - NEVER for a real
  # production array (tens of thousands of these would fill /p/tmp).
  keep_always <- nzchar(Sys.getenv("HPC_KEEP_SCRATCH", ""))
  keep_failed <- keep_failed || keep_always
  fail <- function(reason) {
    if (keep_failed) message(sprintf("  %s FAILED (%s, kept for inspection: %s)", rid, reason, pr$rd))
    else { unlink(pr$rd, recursive = TRUE); message(sprintf("  %s FAILED (%s)", rid, reason)) }
    NULL
  }
  if (is.null(s)) return(fail("no Summary.OUT rows"))
  # simulated yield gets the same sentinel+IQR cleaning as observations
  # (flag_outliers(), hpc_common.R) - redone every iteration since the
  # simulated values themselves change every iteration, unlike obs.
  s <- flag_outliers(s, "sim")
  s <- s[!s$outlier, setdiff(names(s), c("outlier", "outlier_reason"))]
  m <- merge(s, ov, by = c("GridID", "Year"))
  if (!nrow(m)) return(fail("no matching GridID/Year rows between sim and obs after merge"))
  if (keep_always) message(sprintf("  %s scored - scratch KEPT for inspection: %s", rid, pr$rd))
  else unlink(pr$rd, recursive = TRUE)   # past every failure check now - safe to clean up unconditionally
  m$region <- adm$region[match(m$GridID, adm$GridID)]

  # +/-30% acceptance band (2026-07-28 request): a grid-year is "acceptable"
  # when its simulated yield falls within 30% of that grid-year's OWN
  # observed yield (e.g. obs=1000 -> sim in [700,1300] passes) -- a direct
  # per-point plausibility check, separate from the domain-wide composite
  # ranking in hpc_ranking.R (a run can rank well on average while still
  # missing badly at individual grid-years, or vice versa).
  m$within_30pct <- is.finite(m$sim) & is.finite(m$yield) & m$yield > 0 &
    abs(m$sim - m$yield) / m$yield <= 0.30

  v <- metrics_of(m$sim, m$yield)
  summ <- cbind(row[, c("run_id", "crop", "source", "cultivar_code", pars,
                        "fert_level", "fert_factor", "sow_offset")],
    minutes = mins, n_grids = length(unique(m$GridID)), n_obs = nrow(m),
    n_years = length(unique(m$Year)), year_min = min(m$Year), year_max = max(m$Year),
    sim_mean = round(mean(m$sim), 1), sim_min = round(min(m$sim), 1), sim_max = round(max(m$sim), 1),
    obs_mean = round(mean(m$yield), 1), obs_min = round(min(m$yield), 1), obs_max = round(max(m$yield), 1),
    t(round(v, 4)),
    n_within_30pct = sum(m$within_30pct), pct_within_30 = round(100 * mean(m$within_30pct), 1),
    EDAP = round(mean(m$EDAP, na.rm = TRUE), 1), ADAP = round(mean(m$ADAP, na.rm = TRUE), 1),
    MDAP = round(mean(m$MDAP, na.rm = TRUE), 1), EM2MAT = round(mean(m$EM2MAT, na.rm = TRUE), 1))

  # optional second validation against a DIFFERENT observed-yield set (same
  # simulated output `s`, e.g. raw yields alongside a detrended primary `ov`)
  # - see the ov_compare comment above score_iteration() for why.
  if (!is.null(ov_compare)) {
    mc <- merge(s, ov_compare, by = c("GridID", "Year"))
    if (nrow(mc)) {
      mc$region <- adm$region[match(mc$GridID, adm$GridID)]   # m gets this above; mc needs its own copy for agg_pair("region")
      mc$within_30pct <- is.finite(mc$sim) & is.finite(mc$yield) & mc$yield > 0 &
        abs(mc$sim - mc$yield) / mc$yield <= 0.30
      vc <- metrics_of(mc$sim, mc$yield)
      cmp_vals <- c(n_obs = nrow(mc), obs_mean = round(mean(mc$yield), 1),
                   round(vc, 4),
                   n_within_30pct = sum(mc$within_30pct),
                   pct_within_30 = round(100 * mean(mc$within_30pct), 1))
      cmp <- as.data.frame(t(cmp_vals))
      names(cmp) <- paste0(names(cmp), "_compare")
      summ <- cbind(summ, cmp)
    }
  }

  # `dat`/`suffix` (2026-08-14): same aggregation, optionally run against the
  # comparison merge (mc) instead of the primary one (m), with its columns
  # suffixed "_compare" - lets grid/region/country tables carry BOTH
  # validations, same as the domain-wide summ table above, so per-grid winner
  # selection (hpc_rasterize_best.R) can be done against either.
  agg <- function(by, dat = m, suffix = "") {
    out <- do.call(rbind, lapply(split(dat, dat[[by]]), function(z) {
      vv <- metrics_of(z$sim, z$yield)
      data.frame(run_id = rid, crop = row$crop, level = by, unit = z[[by]][1],
                 n = nrow(z), n_years = length(unique(z$Year)),
                 sim_mean = round(mean(z$sim), 1), sim_min = round(min(z$sim), 1), sim_max = round(max(z$sim), 1),
                 obs_mean = round(mean(z$yield), 1), obs_min = round(min(z$yield), 1), obs_max = round(max(z$yield), 1),
                 t(round(vv, 4)),
                 n_within_30pct = sum(z$within_30pct), pct_within_30 = round(100 * mean(z$within_30pct), 1),
                 stringsAsFactors = FALSE) }))
    if (nzchar(suffix)) {
      id_cols <- c("run_id", "crop", "level", "unit")
      names(out)[!names(out) %in% id_cols] <- paste0(names(out)[!names(out) %in% id_cols], suffix)
    }
    out
  }
  # merge a primary aggregate with its compare counterpart (if any) by unit -
  # LEFT JOIN on the primary side, since m/mc can cover slightly different
  # units (different outlier-flagging on two different observed-yield sets).
  agg_pair <- function(by) {
    a <- agg(by)
    if (is.null(ov_compare) || !nrow(mc)) return(a)
    ac <- agg(by, dat = mc, suffix = "_compare")
    merge(a, ac[, c("unit", setdiff(names(ac), c("run_id", "crop", "level", "unit")))],
          by = "unit", all.x = TRUE)
  }

  gagg <- agg_pair("GridID")
  names(gagg)[names(gagg) == "unit"] <- "GridID"
  i <- match(gagg$GridID, adm$GridID)
  gagg$lon <- adm$lon[i]; gagg$lat <- adm$lat[i]
  gagg$region <- adm$region[i]; gagg$country <- adm$country_shp[i]
  gagg <- gagg[, c("run_id", "crop", "GridID", "lon", "lat", "region", "country",
                   setdiff(names(gagg), c("run_id", "crop", "level", "GridID", "lon", "lat", "region", "country")))]

  message(sprintf("  %-12s %5d obs (%d yr, %d-%d) | sim=%.0f obs=%.0f kg/ha | d=%.3f RMSE=%.0f PBIAS=%+.0f%% | %.0f%% within +/-30%%",
                  rid, nrow(m), length(unique(m$Year)), min(m$Year), max(m$Year),
                  mean(m$sim), mean(m$yield), v[["d"]], v[["RMSE"]], v[["PBIAS"]],
                  100 * mean(m$within_30pct)))
  list(summary = summ, grid = gagg, region = agg_pair("region"), country = agg_pair("country"))
}
