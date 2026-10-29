# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/hpc_benchmark_maize.R
# =============================================================================
# STANDALONE, INTERACTIVE timing benchmark for Maize -- run inside a `salloc`
# session (not sbatch) to measure REAL per-iteration wall-clock time on this
# cluster, then extrapolate the full Maize calibration_db's total run time.
#
# Why this exists: 42_build_hpc_package.R's node-count/wall-time ESTIMATE
# (calibration_db/_work_plan.csv) uses a fixed cost-per-run assumption
# (CPU_H["Maize"], currently 0.44 core-h) measured once, earlier, possibly
# under different conditions (a different node, a different calibration_db).
# This script re-measures it directly, right now, on the actual node(s) you
# have -- the number to trust before submitting the real job.
#
# This codebase's parallelism model is NOT a single R process spanning
# multiple nodes: every production SLURM array TASK is pinned to exactly one
# node (see job_Maize.sbatch's "#SBATCH --nodes=1"), and "more nodes" means
# more array tasks running CONCURRENTLY, coordinated by SLURM's %throttle,
# not by R. This script matches that model on purpose: it measures ONE
# node's throughput, then reports what 1 vs 2 nodes implies for the full
# run via simple arithmetic (2 independent nodes = 2x the concurrent
# throughput) -- not literal cross-node R clustering, which would need
# SSH/module-loading machinery this package doesn't use anywhere else and
# would make this "quick benchmark" tool far more fragile for no real gain.
#
# ---- how to use it -----------------------------------------------------
#
#   ONE node:
#     salloc -A $DKRZ_ACCOUNT -p compute -N1 -t 00:30:00
#     module load "$R_MODULE" "$DSSAT_MODULE"
#     cd $PKG_ROOT
#     Rscript scripts/hpc_benchmark_maize.R --n=6 --cores=128
#
#   TWO nodes (to see the real, not just extrapolated, 2-node number):
#     request a 2-node allocation, then use srun to start ONE copy of this
#     script PER NODE, simultaneously, within that single allocation -- each
#     copy gets its own 128 cores and a non-overlapping row range, so this
#     is a genuine concurrent 2-node measurement, no R-level cross-node
#     clustering involved (SLURM does the multi-node launch, not R):
#       salloc -A $DKRZ_ACCOUNT -p compute -N2 -t 00:30:00
#       module load "$R_MODULE" "$DSSAT_MODULE"
#       srun --ntasks=2 --ntasks-per-node=1 bash -c \
#         'Rscript scripts/hpc_benchmark_maize.R --n=128 --cores=128 \
#          --label=node$SLURM_PROCID \
#          --rows=$((1+SLURM_PROCID*128)):$((128+SLURM_PROCID*128))'
#     Both copies finishing in about the same wall-clock time as one IS the
#     2-node confirmation -- total throughput doubled, nothing else needed.
#     (Two separate 1-node salloc sessions running the command by hand at
#     the same time works identically, if you prefer two terminals to srun.)
#
#   Rscript scripts/hpc_benchmark_maize.R [--n=6] [--cores=<detectCores()>]
#                                        [--rows=1:N] [--label=node1]
#
# ---- ALWAYS start small -------------------------------------------------
# The first time you run this on a new machine/allocation, use --n=1 or 2
# and watch it complete before trying --n=128. This isolates a genuine
# environment problem (DSSAT_EXE not found, module not loaded, a scratch
# permission issue) to ONE worker's clear error message, instead of it
# showing up as a confusing parallel-cluster crash with 128 workers at once.

args <- commandArgs(trailingOnly = TRUE)
getopt <- function(k, default = NA) {
  m <- grep(sprintf("^--%s=", k), args, value = TRUE)
  if (!length(m)) default else sub(sprintf("^--%s=", k), "", m[1])
}
N <- as.integer(getopt("n", "6"))
# detectCores() can return NA on some HPC/container setups (cgroup-limited
# CPU counts are not always visible to it) -- max(1L, NA) is ALSO NA (max()
# does not silently drop NA without na.rm=TRUE), which used to make an
# un-suffixed --cores default silently become "NA cores" and later crash
# deep inside the cluster machinery with a confusing error. Guard it here.
detected <- suppressWarnings(parallel::detectCores())
if (is.na(detected) || detected < 1) detected <- 1L
CORES <- suppressWarnings(as.integer(getopt("cores", as.character(detected))))
if (is.na(CORES) || CORES < 1) {
  message("WARNING: --cores resolved to an invalid value (detectCores() may have")
  message("  returned NA on this system) -- falling back to 1. Pass --cores=<N>")
  message("  explicitly (e.g. --cores=128) to avoid this.")
  CORES <- 1L
}
ROWS  <- getopt("rows", NA)
LABEL <- getopt("label", "node1")

CROP <- "Maize"
PKG <- normalizePath(file.path(dirname(sub("^--file=", "",
        grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."))
source(file.path(PKG, "scripts", "hpc_common.R"))

db_file <- file.path(PKG, "calibration_db", sprintf("%s_calibration_db.csv", CROP))
db <- utils::read.csv(db_file, stringsAsFactors = FALSE)
TOTAL_RUNS <- nrow(db)
ov <- load_obs()
yc <- db$yield_col[1]
pars <- names(db)[(which(names(db) == "cultivar_name") + 1):(which(names(db) == "fert_level") - 1)]

sel <- if (!is.na(ROWS)) {
  z <- as.integer(strsplit(ROWS, ":")[[1]]); seq(z[1], min(z[2], nrow(db)))
} else {
  seq_len(min(N, nrow(db)))
}
if (!length(sel)) stop("no rows selected -- check --n/--rows against calibration_db size (", TOTAL_RUNS, " rows)")

message(sprintf("[%s] Maize benchmark: %d sample iteration(s) (rows %s), %d cores requested, %d total rows in calibration_db",
                LABEL, length(sel), paste(range(sel), collapse = ":"), CORES, TOTAL_RUNS))

scratch <- file.path(PKG, "scratch", "benchmark", LABEL)
dir.create(scratch, recursive = TRUE, showWarnings = FALSE)

NPROC <- max(1L, min(CORES, length(sel)))
live <- .Platform$OS.type == "unix"   # same flag/reasoning as hpc_run_iterations.R
cl <- if (live) parallel::makeForkCluster(NPROC, outfile = "") else parallel::makeCluster(NPROC)

# Fail LOUD and CLEAR right here if cluster creation didn't actually give us
# NPROC live workers, instead of silently limping on into a cryptic crash
# later when stopCluster() tries to message a dead/missing node.
if (is.null(cl) || length(cl) != NPROC) {
  stop(sprintf("cluster creation failed or is incomplete: expected %d workers, got %s",
              NPROC, if (is.null(cl)) "NULL" else length(cl)))
}
on.exit({
  if (!is.null(cl)) try(parallel::stopCluster(cl), silent = TRUE)
}, add = TRUE)

# Same proven worker-init pattern as hpc_run_iterations.R (clusterApply with
# an explicit function, not clusterEvalQ) -- this reports a clear per-worker
# error if hpc_common.R fails to source on any node (missing module, bad
# DSSAT_EXE path, permissions, etc), instead of a silent partial failure.
parallel::clusterExport(cl, c("PKG", "CROP", "db_file", "pars", "yc", "scratch"), envir = environment())
init_ok <- tryCatch(
  parallel::clusterApply(cl, seq_len(NPROC), function(i) {
    source(file.path(PKG, "scripts", "hpc_common.R"))
    db <<- utils::read.csv(db_file, stringsAsFactors = FALSE)
    ov <<- load_obs()
    WORKER_SLOT <<- i
    TRUE
  }),
  error = function(e) {
    message("FATAL: worker initialisation failed (hpc_common.R could not be sourced on one or")
    message("  more workers -- check module loads / DSSAT_EXE / file permissions): ", conditionMessage(e))
    stop(e)
  }
)
if (!all(vapply(init_ok, isTRUE, logical(1))))
  stop("one or more workers failed to initialise (see messages above)")

t0 <- Sys.time()
done <- tryCatch(
  parallel::parLapplyLB(cl, sel, function(i) {
    row <- db[i, ]
    rid <- row$run_id
    t1 <- Sys.time()
    result <- tryCatch({
      pr <- prepare_row(row, pars, scratch)
      ds <- tryCatch(run_iteration_batch(pr), error = function(e) NULL)
      res <- score_iteration(pr, ds, round(as.numeric(difftime(Sys.time(), t1, units = "mins")), 2), pars, yc, ov)
      list(run_id = rid, minutes = round(as.numeric(difftime(Sys.time(), t1, units = "mins")), 2),
          ok = !is.null(res), error = NA_character_)
    }, error = function(e) {
      list(run_id = rid, minutes = round(as.numeric(difftime(Sys.time(), t1, units = "mins")), 2),
          ok = FALSE, error = conditionMessage(e))
    })
    result
  }),
  error = function(e) {
    message("FATAL: parLapplyLB itself failed (a worker likely crashed/was killed mid-run,")
    message("  e.g. out-of-memory or the DSSAT executable segfaulting) -- this is the real")
    message("  error, any 'sendData'/'stopCluster' message after this is just cleanup noise: ")
    message("  ", conditionMessage(e))
    stop(e)
  }
)
elapsed_min <- as.numeric(difftime(Sys.time(), t0, units = "mins"))

failed <- Filter(function(x) !isTRUE(x$ok), done)
if (length(failed)) {
  message(sprintf("\n%d of %d sample iteration(s) FAILED:", length(failed), length(sel)))
  for (f in failed) message(sprintf("  %s: %s", f$run_id, if (is.na(f$error)) "no result (DSSAT produced no Summary.OUT?)" else f$error))
}

per_iter_min <- vapply(done, function(x) as.numeric(x[["minutes"]]), numeric(1))
n_ok <- sum(vapply(done, function(x) isTRUE(x[["ok"]]), logical(1)))

cat("\n=== benchmark result:", LABEL, "===\n")
cat(sprintf("cores requested / used this run : %d / %d\n", CORES, NPROC))
cat(sprintf("sample iterations               : %d (%d scored OK)\n", length(sel), n_ok))
cat(sprintf("per-iteration time (min)        : mean=%.1f  min=%.1f  max=%.1f\n",
            mean(per_iter_min), min(per_iter_min), max(per_iter_min)))
cat(sprintf("wall clock for this sample       : %.1f min\n", elapsed_min))

if (n_ok == 0) {
  cat("\nNo iterations scored successfully -- see failure messages above. Not\n")
  cat("extrapolating from zero successful samples.\n")
} else {
  # throughput at THIS core count: with NPROC workers pulling from a queue
  # (parLapplyLB, same load-balanced pattern hpc_run_iterations.R uses),
  # iterations/hour = NPROC / mean_minutes_per_iteration * 60 (successful
  # iterations only, so a few early failures don't skew the estimate)
  ok_min <- per_iter_min[vapply(done, function(x) isTRUE(x[["ok"]]), logical(1))]
  throughput_per_h <- NPROC / mean(ok_min) * 60
  hours_1node <- TOTAL_RUNS / throughput_per_h
  hours_2node <- hours_1node / 2   # 2 independent nodes = 2x concurrent throughput

  cat(sprintf("\nmeasured throughput at %d cores  : %.1f iterations/hour\n", NPROC, throughput_per_h))
  cat(sprintf("full Maize calibration_db        : %d rows\n", TOTAL_RUNS))
  cat(sprintf("  -> estimated wall clock, 1 node : %.1f h (%.1f days)\n", hours_1node, hours_1node / 24))
  cat(sprintf("  -> estimated wall clock, 2 nodes: %.1f h (%.1f days)  (2 concurrent array tasks, matching job_Maize.sbatch)\n",
              hours_2node, hours_2node / 24))
  cat("\ncompare to the pre-run estimate in calibration_db/_work_plan.csv")
  cat(" (cpu_h_per_run=0.44 for Maize) -- if this measured number differs\n")
  cat("noticeably, update CPU_H[\"Maize\"] in scripts/42_build_hpc_package.R and rebuild the package.\n")
}

unlink(scratch, recursive = TRUE)
