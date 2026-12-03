# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-01 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/hpc_run_iterations.R
# =============================================================================
# SLURM ARRAY-TASK WORKER: run a slice of a crop's calibration database, one
# core per iteration, looping until the slice is exhausted.
#
# Design (per user request, 2026-07-21): each of the `cores` workers is its
# own independent lane, not a shared pool of chunk-workers. A lane pulls the
# next queued iteration, builds its inputs from the calibration database (a
# fresh cultivar plus a set of FileX files), runs that iteration's whole
# 2,359-grid domain on ITSELF as ONE combined DSSAT batch (not 24 separate
# process launches - see run_iteration_batch() in hpc_common.R), scores it,
# appends the result to files that belong ONLY to that lane, deletes every
# file the iteration generated, and pulls the next one. Lanes never wait on
# each other and never touch another lane's iteration or files.
#
# Running each iteration as one combined batch instead of 24 separate DSSAT
# launches was a direct suggestion, confirmed by measurement before being
# adopted: 198 treatments (2 chunks) combined finished in 86.2s, versus an
# implied ~100s for a single 99-treatment chunk alone - DSSAT's own startup
# cost is a real, measurable fraction of a chunk's run time, and this pays it
# once per iteration instead of 24 times.
#
# Most DSSAT per-day/per-process output (PlantGro.OUT, Weather.OUT, etc.) is
# already suppressed at generation time (VBOSE=0, GROUT/WAOUT/NIOUT=N, set in
# build_filex) - what remains (Summary.OUT, ERROR.OUT, WARNING.OUT, the
# weather files copied in, the FileX/.CUL themselves) is deleted the moment
# an iteration is scored, via unlink() on its whole scratch directory
# (inside score_iteration(), hpc_common.R).
#
# Results land in 4 folders under results/<Crop>/, ONE FILE PER ITERATION (per
# user request - keep every iteration's validation output individually until
# the best parameter set is chosen, then clean up by hand):
#   grid/<run_id>.csv          grid-level validation (sim vs obs, outlier-
#                              cleaned), with region+country+lon/lat
#   subnational/<run_id>.csv   region-level validation, outlier-cleaned
#   national/<run_id>.csv     country-level validation, outlier-cleaned
#   summary_out/<run_id>/Summary.OUT   the raw DSSAT output for that
#                              iteration, copied out before its scratch
#                              directory is deleted - lets rasters be built
#                              later from the archived file with no DSSAT
#                              re-run (see hpc_rasterize_best.R)
# This is a LOT of files across a full run (tens of thousands per folder per
# crop) - accepted deliberately; cleanup happens later, separately, once
# hpc_collect.R has picked the winner.
#
# The one exception is the small ranking table, results/<Crop>/summary_task/
# summary_task*_core*.csv - one composite-score row per iteration, APPENDED
# per worker (not one file per iteration) because hpc_collect.R needs to scan
# every iteration fast to rank them, and this file stays small regardless of
# iteration count.
#
#   Rscript scripts/hpc_run_iterations.R <Crop> --task=N --runs-per-task=M [--cores=128]
#                                        [--rows=a:b]   (explicit range, overrides --task)
#                                        [--skip-done]  (leave out rows that already have a result)

args <- commandArgs(trailingOnly = TRUE)
CROP <- args[1]
getopt <- function(k, default = NA) {
  m <- grep(sprintf("^--%s=", k), args, value = TRUE)
  if (!length(m)) default else sub(sprintf("^--%s=", k), "", m[1])
}
TASK  <- as.integer(getopt("task", "1"))
PER   <- as.integer(getopt("runs-per-task", "50"))
CORES <- as.integer(getopt("cores", as.character(max(1L, parallel::detectCores()))))
ROWS  <- getopt("rows", NA)
# override the calibration_db file to read from - lets a small, separate
# smoke-test database (e.g. a one-factor-at-a-time sensitivity check on new
# parameters) be run WITHOUT ever touching the real production
# <Crop>_calibration_db.csv. Default unchanged: calibration_db/<Crop>_calibration_db.csv
DB_OVERRIDE <- getopt("db", NA)
# --chunk-cores=N (2026-09-30 request, Cassava specifically): run EACH
# iteration's own chunks in PARALLEL across N cores (run_iteration_batch_
# parallel(), hpc_common.R) instead of combining them into one single-core
# batch (run_iteration_batch(), the default, --chunk-cores=1). Only makes
# sense for a crop whose bottleneck is per-treatment DSSAT COMPUTE time
# (Cassava's long cycle) rather than per-launch startup cost (cereals) - see
# that function's own header for the full reasoning. This is ORTHOGONAL to
# --cores above: --cores controls how many DIFFERENT ITERATIONS run at once
# on this worker (unchanged meaning), --chunk-cores controls how many cores
# EACH of those iterations itself uses internally - a worker using this
# needs --cores x --chunk-cores cores available in total.
CHUNK_CORES <- as.integer(getopt("chunk-cores", "1"))

PKG <- normalizePath(file.path(dirname(sub("^--file=", "",
        grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."))
source(file.path(PKG, "scripts", "hpc_common.R"))

res_dir <- file.path(PKG, RESULTS_DIR, CROP); dir.create(res_dir, recursive = TRUE, showWarnings = FALSE)
scratch <- Sys.getenv("SCRATCH_DIR", file.path(PKG, "scratch", CROP, sprintf("task%04d", TASK)))
dir.create(scratch, recursive = TRUE, showWarnings = FALSE)

db_file <- if (!is.na(DB_OVERRIDE)) DB_OVERRIDE else
  file.path(PKG, "calibration_db", sprintf("%s_calibration_db.csv", CROP))
db <- utils::read.csv(db_file,
                      stringsAsFactors = FALSE)
ov <- load_obs()
yc <- db$yield_col[1]
pars <- names(db)[(which(names(db) == "cultivar_name") + 1):(which(names(db) == "fert_level") - 1)]

sel <- if (!is.na(ROWS)) {
  z <- as.integer(strsplit(ROWS, ":")[[1]]); seq(z[1], min(z[2], nrow(db)))
} else {
  from <- (TASK - 1L) * PER + 1L; seq(from, min(from + PER - 1L, nrow(db)))
}
sel <- sel[sel >= 1 & sel <= nrow(db)]
# --skip-done (2026-12-03, slurm/menu.sh): leave out the rows whose run_id already has a result in this results folder
# (summary_task/summary_task*.csv, one row per scored run), so a calibration submitted again, or a task that hit its
# time limit, only runs what is missing instead of adding finished runs a second time. Failed runs have no row and run again.
if ("--skip-done" %in% args) {
  done_f <- list.files(c(file.path(res_dir, "summary_task"), res_dir), pattern = "^summary_task.*[.]csv$", full.names = TRUE)
  done_ids <- unique(unlist(lapply(done_f, function(f) tryCatch(utils::read.csv(f, stringsAsFactors = FALSE)$run_id, error = function(e) NULL))))
  n0 <- length(sel); sel <- sel[!db$run_id[sel] %in% done_ids]
  if (n0 > length(sel)) message(sprintf("%s task %d: %d of %d rows already have a result here - skipped (--skip-done)", CROP, TASK, n0 - length(sel), n0))
}
if (!length(sel)) { message("task ", TASK, ": no rows - nothing to do"); quit(save = "no") }
message(sprintf("%s task %d: rows %d-%d (%d iterations) on %d cores - one iteration per core",
                CROP, TASK, min(sel), max(sel), length(sel), CORES))

# Live per-chunk progress needs worker stdout connected to this console. A
# FORK cluster gives that for free on Unix (workers share the parent's real
# stdout file descriptor, nothing to corrupt); on Windows there is no fork
# cluster, so progress is silent and only the final per-task message prints.
# (Same reasoning/behaviour as hpc_export_yields_xlsx.R, which is where this
# was first worked out and tested.)
live <- .Platform$OS.type == "unix"
NPROC <- min(CORES, length(sel))
cl <- if (live) parallel::makeForkCluster(NPROC, outfile = "") else parallel::makeCluster(NPROC)

# Fail LOUD right here if cluster creation didn't actually give NPROC live
# workers, instead of limping on into a cryptic crash later when stopCluster()
# tries to message a dead/missing node (the classic "sendData on NULL" error).
if (is.null(cl) || length(cl) != NPROC)
  stop(sprintf("cluster creation failed or incomplete: expected %d workers, got %s",
              NPROC, if (is.null(cl)) "NULL" else length(cl)))

on.exit({
  if (!is.null(cl)) try(parallel::stopCluster(cl), silent = TRUE)
}, add = TRUE)

# Every worker becomes fully self-sufficient: its own copy of the database
# and observations (re-sourcing hpc_common.R re-derives everything else -
# meta, adm, sol, wdir, EXE, etc - so nothing needs a fragile manual export
# list), plus a stable 1..NPROC slot number used for both progress lines and
# output filenames.
tryCatch(
  parallel::clusterExport(cl, c("PKG", "CROP", "TASK", "pars", "yc", "scratch", "live", "db_file", "CHUNK_CORES"), envir = environment()),
  error = function(e) {
    message("FATAL: clusterExport() itself failed -- this sits BETWEEN cluster creation and")
    message("  worker init, and previously had no error handling at all, so a failure here")
    message("  showed up only as the cryptic 'sendData'/'stopCluster' cleanup error with no")
    message("  real message. Most likely cause at high core counts (e.g. 128-way forking): a")
    message("  worker died immediately after fork, before or during this export - resource")
    message("  pressure (memory, process/file-descriptor limits) from forking that many")
    message("  processes at once. Retry with a smaller --cores to confirm, then scale back")
    message("  up gradually to find the real ceiling on this node. Underlying error: ",
            conditionMessage(e))
    stop(e)
  }
)
init_ok <- tryCatch(
  parallel::clusterApply(cl, seq_len(NPROC), function(i) {
    source(file.path(PKG, "scripts", "hpc_common.R"))
    db <<- utils::read.csv(db_file, stringsAsFactors = FALSE)
    obs_pair <- load_obs_pair()
    ov <<- obs_pair$primary
    ov_compare <<- obs_pair$compare   # NULL unless COMPARE_OBS_FILE differs from OBS_FILE
    WORKER_SLOT <<- i
    out_dir <<- file.path(PKG, RESULTS_DIR, CROP)
    grid_dir <<- file.path(out_dir, "grid")
    subnational_dir <<- file.path(out_dir, "subnational")
    national_dir <<- file.path(out_dir, "national")
    summary_out_dir <<- file.path(out_dir, "summary_out")
    # separate subfolder for the per-worker ranking tables (summary_taskNNNN_
    # coreNN.csv) - at full cluster scale (180 nodes x 100 cores) these can
    # number in the thousands; they used to sit loose directly in out_dir,
    # cluttering it alongside the grid/subnational/national/summary_out
    # subfolders (2026-08-19).
    summary_task_dir <<- file.path(out_dir, "summary_task")
    # SIM_ONLY (scenario runs, 2026-10-26): only the crop folder is needed (one .csv.gz per task); the five per-run
    # subfolders stayed empty and added ~5 empty folders per task (thousands per ensemble) to the file-count quota
    # LEAN_OUTPUT=1 (2026-11-01, large sensitivity tests): only the province table and the per-worker summary - no grid
    # and national tables and no archived Summary.OUT, about 1 file per run instead of 4-5 (file-count quota of /p/tmp)
    sub_dirs <- if (nzchar(Sys.getenv("SIM_ONLY", ""))) { if (nzchar(Sys.getenv("KEEP_SUMMARY_OUT", ""))) summary_out_dir else character(0) }
                else if (nzchar(Sys.getenv("LEAN_OUTPUT", ""))) c(subnational_dir, summary_task_dir)
                else c(grid_dir, subnational_dir, national_dir, summary_out_dir, summary_task_dir)
    for (dd in c(out_dir, sub_dirs))
      dir.create(dd, recursive = TRUE, showWarnings = FALSE)
    TRUE
  }),
  error = function(e) {
    message("FATAL: worker initialisation failed (hpc_common.R could not be sourced, or the")
    message("  calibration DB / observations could not be reloaded, on one or more of the ",
            NPROC, " forked workers -- this commonly means memory pressure from re-loading")
    message("  large data on every worker at once, or a shared-filesystem I/O issue under")
    message("  concurrent load. Retry with a much smaller --cores (e.g. 4-8) to confirm the")
    message("  worker-init step itself works, then scale back up. Underlying error: ",
            conditionMessage(e))
    stop(e)
  }
)
if (!all(vapply(init_ok, isTRUE, logical(1))))
  stop("one or more workers failed to initialise (see messages above)")

# ---- one worker, one iteration, start to finish ------------------------------
run_one <- function(row_idx) {
  row <- db[row_idx, ]; rid <- row$run_id
  t0 <- Sys.time()
  # 2026-09-30 request ("can we print here time?"): a wall-clock timestamp on
  # every line, not just the elapsed-minutes shown once a run FINISHES - lets
  # a still-RUNNING iteration's in-progress time be read straight off the log
  # (current time minus its own START timestamp) without needing to ssh into
  # the compute node and check `ps`.
  if (live) cat(sprintf("[%s] [core %02d | pid %d] START  %s\n", format(Sys.time(), "%H:%M:%S"), WORKER_SLOT, Sys.getpid(), rid))

  pr <- prepare_row(row, pars, scratch)
  # CHUNK_CORES=1 (default): ALL of this iteration's chunks run as ONE
  # combined DSSAT batch (one process), not separate launches - see
  # run_iteration_batch() in hpc_common.R for why (measured ~2x per-treatment
  # speedup by not paying DSSAT's startup cost once per chunk). CHUNK_CORES>1
  # (2026-09-30, Cassava specifically): the OPPOSITE tradeoff instead - run
  # this iteration's chunks as SEPARATE, CONCURRENT processes across that
  # many cores, worthwhile only for a crop whose bottleneck is per-treatment
  # COMPUTE time (Cassava's long cycle) rather than per-launch startup cost -
  # see run_iteration_batch_parallel()'s own header for the full reasoning.
  d <- tryCatch(
    if (CHUNK_CORES > 1L) run_iteration_batch_parallel(pr, CHUNK_CORES) else run_iteration_batch(pr),
    error = function(e) {
      message(sprintf("  %s run_iteration_batch%s ERROR: %s", rid, if (CHUNK_CORES > 1L) "_parallel" else "", conditionMessage(e)))
      NULL
    })
  ds <- if (is.null(d)) character(0) else d

  # archive this iteration's raw Summary.OUT BEFORE score_iteration() deletes
  # the scratch directory - this is what later rasterisation reads (see
  # hpc_rasterize_best.R), so a winning run_id never needs DSSAT re-run.
  # SIM_ONLY=1 (2026-10-11, scenario ensembles): no scoring against observations and no per-run archive; each run
  # returns its grid-year yield table and the master writes ONE compressed file per crop (KEEP_SUMMARY_OUT=1 also
  # archives the raw Summary.OUT).
  sim_only <- nzchar(Sys.getenv("SIM_ONLY", ""))
  if (length(ds) && file.exists(file.path(ds, "Summary.OUT")) && (!sim_only || nzchar(Sys.getenv("KEEP_SUMMARY_OUT", ""))) && !nzchar(Sys.getenv("LEAN_OUTPUT", ""))) {
    sd <- file.path(summary_out_dir, rid)
    dir.create(sd, recursive = TRUE, showWarnings = FALSE)
    file.copy(file.path(ds, "Summary.OUT"), file.path(sd, "Summary.OUT"), overwrite = TRUE)
  }

  mins <- round(as.numeric(difftime(Sys.time(), t0, units = "mins")), 2)
  if (sim_only) {
    s <- if (length(ds)) tryCatch(collect_rows(ds, yc), error = function(e) NULL) else NULL
    if (nzchar(Sys.getenv("HPC_KEEP_SCRATCH", ""))) message(sprintf("  %s scratch KEPT for inspection: %s", rid, pr$rd))   # small tests only
    else unlink(pr$rd, recursive = TRUE)
    if (is.null(s) || !nrow(s)) {
      if (live) cat(sprintf("[%s] [core %02d | pid %d] FAILED %s  (%.1f min)\n", format(Sys.time(), "%H:%M:%S"), WORKER_SLOT, Sys.getpid(), rid, mins))
      return(list(failed = rid))
    }
    s$run_id <- rid; s$region <- if ("region" %in% names(row)) row$region else NA_character_
    if (live) cat(sprintf("[%s] [core %02d | pid %d] DONE   %s  (%.1f min, %d grid-years)\n", format(Sys.time(), "%H:%M:%S"), WORKER_SLOT, Sys.getpid(), rid, mins, nrow(s)))
    return(list(ok = rid, data = s))
  }
  res <- score_iteration(pr, ds, mins, pars, yc, ov, ov_compare)   # also unlinks pr$rd internally
  if (is.null(res)) {
    if (live) cat(sprintf("[%s] [core %02d | pid %d] FAILED %s  (%.1f min)\n", format(Sys.time(), "%H:%M:%S"), WORKER_SLOT, Sys.getpid(), rid, mins))
    return(paste0("FAILED:", rid))
  }

  # ranking table stays a shared, appended-per-worker file (small, needed for
  # hpc_collect.R to scan every iteration's composite score fast). tag
  # includes TASK (this array task's own SLURM_ARRAY_TASK_ID), not just
  # WORKER_SLOT: with a %throttle > 1 (e.g. Maize's 2, Cassava's 12), several
  # array tasks - different SLURM jobs, different NODES - run at the same
  # time, and each one numbers its own workers 1..NPROC starting from 1. Two
  # nodes both calling their first worker "core01" would both target
  # summary_core01.csv and corrupt it on the shared Lustre filesystem with no
  # locking. TASK is unique per array task submission, so (TASK, WORKER_SLOT)
  # together is unique across the WHOLE crop's array, concurrent or not.
  tag <- sprintf("task%04d_core%02d", TASK, WORKER_SLOT)
  f <- file.path(summary_task_dir, sprintf("summary_%s.csv", tag))
  utils::write.table(res$summary, f, sep = ",", row.names = FALSE,
                     col.names = !file.exists(f), append = file.exists(f), qmethod = "double")

  # everything else: one file per ITERATION (run_id), not appended - every
  # iteration's grid/subnational/national validation tables survive
  # individually until the best parameter set is chosen and these get cleaned
  # up by hand.
  if (!nzchar(Sys.getenv("LEAN_OUTPUT", ""))) utils::write.csv(res$grid,    file.path(grid_dir,        sprintf("%s.csv", rid)), row.names = FALSE)
  utils::write.csv(res$region,  file.path(subnational_dir, sprintf("%s.csv", rid)), row.names = FALSE)
  if (!nzchar(Sys.getenv("LEAN_OUTPUT", ""))) utils::write.csv(res$country, file.path(national_dir,    sprintf("%s.csv", rid)), row.names = FALSE)

  if (live) cat(sprintf("[%s] [core %02d | pid %d] DONE   %s  (%.1f min)\n", format(Sys.time(), "%H:%M:%S"), WORKER_SLOT, Sys.getpid(), rid, mins))
  rid
}
parallel::clusterExport(cl, "run_one", envir = environment())

t0 <- Sys.time()
done <- tryCatch(
  parallel::parLapplyLB(cl, sel, function(i) tryCatch(run_one(i), error = function(e) paste("ERROR:", e$message))),
  error = function(e) {
    message("FATAL: parLapplyLB itself failed -- a worker process most likely died mid-run")
    message("  (out-of-memory kill, DSSAT executable crash, or the SLURM step being killed")
    message("  for exceeding its time/memory limit). Any 'sendData'/'stopCluster' message")
    message("  after this is just cleanup noise from the dead worker, not the real cause.")
    message("  Rows already scored before this point are safely written to ", res_dir, ";")
    message("  only rows still in flight when the worker died were lost and need re-running.")
    message("  Underlying error: ", conditionMessage(e))
    stop(e)
  }
)
if (nzchar(Sys.getenv("SIM_ONLY", ""))) {
  good <- Filter(function(z) is.list(z) && !is.null(z$data), done)
  bad <- vapply(Filter(function(z) !(is.list(z) && !is.null(z$data)), done), function(z) if (is.list(z)) paste("FAILED:", z$failed) else as.character(z), "")
  if (length(good)) {
    allsim <- do.call(rbind, lapply(good, function(z) z$data))
    f <- file.path(res_dir, sprintf("%s_simulated_grid_year.csv.gz", CROP))
    gz <- gzfile(f, "w"); utils::write.csv(allsim, gz, row.names = FALSE); close(gz)
    message(sprintf("task %d done: %d/%d runs simulated, %d grid-years, %d grids in %.1f min -> %s", TASK, length(good), length(sel), nrow(allsim),
                    length(unique(allsim$GridID)), as.numeric(difftime(Sys.time(), t0, units = "mins")), f))
  } else message(sprintf("task %d: NO run produced output (0/%d)", TASK, length(sel)))
  if (length(bad)) message("  failed/errored: ", paste(bad, collapse = "; "))
  quit(save = "no", status = if (length(good)) 0L else 1L)
}
ok <- sum(!grepl("^(FAILED|ERROR)", unlist(done)))
message(sprintf("task %d done: %d/%d iterations scored in %.1f min -> %s",
                TASK, ok, length(sel), as.numeric(difftime(Sys.time(), t0, units = "mins")), res_dir))
if (ok < length(sel))
  message("  failed/errored: ", paste(unlist(done)[grepl("^(FAILED|ERROR)", unlist(done))], collapse = "; "))
