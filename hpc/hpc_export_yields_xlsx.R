# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-21 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/hpc_export_yields_xlsx.R
# =============================================================================
# Run a handful of calibration rows in full and export the complete grid x year
# yield table for each one to .xlsx - for eyeballing candidate parameter sets
# BEFORE committing to the full calibration. Full rasters are only built for
# the single winning iteration, by hpc_rasterize_best.R, once hpc_collect.R
# has picked it from the real (49,596-row) calibration - this script never
# writes rasters, it is a spot-check tool.
#
# While it runs, every chunk prints which worker (core) picked it up and how
# long it took, e.g.:
#   [core 07 | pid 40522] START  Ma_00002  chunk 14/24
#   [core 07 | pid 40522] DONE   Ma_00002  chunk 14/24  (38.2s)
# "core" here means "worker process" - one process is requested per core, so
# the two line up, but R does not literally pin a process to a numbered CPU;
# the OS scheduler does that. The PID is the actual, verifiable identity;
# the worker number is just a stable, readable label for it.
#
#   Rscript scripts/hpc_export_yields_xlsx.R <Crop> --rows=1:4 [--cores=24]
#
# Output: results/xlsx/<Crop>/<run_id>_yield.xlsx, one per row, each with:
#   sim_wide   GridID/lon/lat/country x one column per year - simulated yield
#   obs_wide   same shape - observed yield where available, blank elsewhere
#   long       tidy GridID,Year,sim,obs,phenology - easiest to filter/pivot
#   run_info   the coefficients and settings that produced this run

if (!requireNamespace("writexl", quietly = TRUE))
  stop("install.packages('writexl') first - it's a pure-R package, no Java needed.")

args <- commandArgs(trailingOnly = TRUE)
CROP <- args[1]
getopt <- function(k, default = NA) {
  m <- grep(sprintf("^--%s=", k), args, value = TRUE)
  if (!length(m)) default else sub(sprintf("^--%s=", k), "", m[1])
}
ROWS  <- getopt("rows", "1:4")
CORES <- as.integer(getopt("cores", as.character(max(1L, parallel::detectCores()))))

PKG <- normalizePath(file.path(dirname(sub("^--file=", "",
        grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."))
source(file.path(PKG, "scripts", "hpc_common.R"))

db <- utils::read.csv(file.path(PKG, "calibration_db", sprintf("%s_calibration_db.csv", CROP)),
                      stringsAsFactors = FALSE)
ov <- load_obs()
yc <- db$yield_col[1]
pars <- names(db)[(which(names(db) == "cultivar_name") + 1):(which(names(db) == "fert_level") - 1)]
gm <- utils::read.csv(file.path(IN, "project", CROP, "grid_main.csv"), stringsAsFactors = FALSE)

z <- as.integer(strsplit(ROWS, ":")[[1]])
sel <- seq(z[1], min(if (length(z) > 1) z[2] else z[1], nrow(db)))
sel <- sel[sel >= 1 & sel <= nrow(db)]
if (!length(sel)) stop("no valid rows in --rows=", ROWS, " (db has ", nrow(db), " rows)")

out_dir <- file.path(PKG, "results", "xlsx", CROP)
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
scratch <- Sys.getenv("SCRATCH_DIR", file.path(PKG, "scratch", CROP, "xlsx_export"))
dir.create(scratch, recursive = TRUE, showWarnings = FALSE)

message(sprintf("%s: running %d row(s) [%s] on %d cores -> %s",
                CROP, length(sel), paste(sel, collapse = ","), CORES, out_dir))

prep <- lapply(sel, function(i) prepare_row(db[i, ], pars, scratch))
pool <- unlist(lapply(prep, `[[`, "jobs"), recursive = FALSE)
message(sprintf("  %d iteration(s) x 24 chunks = %d DSSAT processes queued across %d workers",
                length(prep), length(pool), min(CORES, length(pool))))

# Live per-chunk progress needs worker stdout connected to this console.
# A regular PSOCK cluster (makeCluster) with outfile="" multiplexes that
# redirected output over the SAME socket used to send jobs and receive
# results; under heavy simultaneous cat() traffic from 24 workers that
# channel can get corrupted right as workers shut down, throwing
# "error reading from connection" during stopCluster() - cosmetic (it only
# happens after every real result is already written and scored) but noisy,
# and it happened on both Windows and WSL testing, so it is not an OS quirk,
# it is a PSOCK+outfile="" quirk.
#
# A FORK cluster sidesteps this entirely: forked workers share the parent's
# real stdout file descriptor directly, so their cat() output never touches
# the job/result serialization channel at all - nothing to corrupt. Fork
# clusters only exist on Unix (which is exactly where this script runs), so
# this is a strict improvement, not a platform compromise.
live <- .Platform$OS.type == "unix"
NPROC <- min(CORES, length(pool))
cl <- if (live) parallel::makeForkCluster(NPROC, outfile = "") else parallel::makeCluster(NPROC)
parallel::clusterExport(cl, c("run_chunk", "live"), envir = environment())
on.exit(try(parallel::stopCluster(cl), silent = TRUE), add = TRUE)
# stamp a stable 1..N slot on each persistent worker process, once
invisible(parallel::clusterApply(cl, seq_along(cl), function(i) { WORKER_SLOT <<- i; TRUE }))

if (!live)
  message("  (worker stdout is not redirected on Windows R - no live per-chunk lines here;",
          " re-run this same script under WSL/Linux to see them)")

t0 <- Sys.time()
done <- parallel::parLapplyLB(cl, pool, function(j) {
  jt0 <- Sys.time()
  if (live) cat(sprintf("[core %02d | pid %d] START  %s  chunk %02d/%02d\n",
                        WORKER_SLOT, Sys.getpid(), j$rid, j$chunk, j$n_chunks))
  r <- tryCatch(run_chunk(j), error = function(e) NULL)
  if (live) {
    el <- round(as.numeric(difftime(Sys.time(), jt0, units = "secs")), 1)
    cat(sprintf("[core %02d | pid %d] DONE   %s  chunk %02d/%02d  (%.1fs)%s\n",
                WORKER_SLOT, Sys.getpid(), j$rid, j$chunk, j$n_chunks, el,
                if (is.null(r)) " FAILED" else ""))
  }
  r
})
message(sprintf("all chunks finished in %.1f min",
                as.numeric(difftime(Sys.time(), t0, units = "mins"))))

owner <- vapply(pool, `[[`, "", "rid")
years <- seq(Y0, Y1)
compare <- list()

for (pr in prep) {
  rid <- pr$rid; row <- pr$row
  ds <- unlist(done[owner == rid])
  s <- collect_rows(ds, yc)
  unlink(pr$rd, recursive = TRUE)
  if (is.null(s)) { message(sprintf("  %s: FAILED - no chunks produced output", rid)); next }
  s <- s[is.finite(s$sim) & s$sim >= 0, ]

  # left join, not inner: keep every simulated grid-year even where no
  # observation exists, so the wide table covers the full 2359 x 41 grid
  m <- merge(s, ov, by = c("GridID", "Year"), all.x = TRUE)
  m$lon <- gm$lon[match(m$GridID, gm$grid_id)]
  m$lat <- gm$lat[match(m$GridID, gm$grid_id)]

  towide <- function(valcol) {
    w <- stats::reshape(m[, c("GridID", "lon", "lat", "Year", valcol)],
                        idvar = c("GridID", "lon", "lat"), timevar = "Year", direction = "wide")
    names(w) <- sub(paste0("^", valcol, "\\."), "Y", names(w))
    w[, c("GridID", "lon", "lat", paste0("Y", years))]
  }
  sim_wide <- towide("sim")
  obs_wide <- towide("yield")

  long <- m[order(m$GridID, m$Year),
           c("GridID", "lon", "lat", "Year", "sim", "yield", "PDOY", "EDAP", "ADAP", "MDAP", "EM2MAT")]
  names(long)[names(long) == "yield"] <- "obs"

  matched <- m[is.finite(m$yield), ]
  v <- if (nrow(matched)) metrics_of(matched$sim, matched$yield) else NULL
  info <- cbind(row[, c("run_id", "crop", "source", "cultivar_code", pars,
                        "fert_level", "fert_factor", "sow_offset")],
                n_grids_simulated = length(unique(s$GridID)), n_grid_years = nrow(s),
                n_matched_obs = nrow(matched),
                sim_mean_all = round(mean(m$sim), 1),
                obs_mean_matched = if (nrow(matched)) round(mean(matched$yield), 1) else NA,
                if (!is.null(v)) t(round(v, 4)) else NULL,
                exported = format(Sys.time(), "%Y-%m-%d %H:%M"))

  xf <- file.path(out_dir, sprintf("%s_yield.xlsx", rid))
  writexl::write_xlsx(list(run_info = info, sim_wide = sim_wide, obs_wide = obs_wide, long = long), xf)
  message(sprintf("  %-12s sim=%.0f%s -> %s", rid, mean(m$sim),
                  if (!is.null(v)) sprintf(" obs=%.0f d=%.3f", mean(matched$yield), v[["d"]]) else "",
                  basename(xf)))
  compare[[rid]] <- info
}

if (length(compare)) {
  cat("\n=== comparison across the tested iterations ===\n")
  print(do.call(rbind, compare)[, intersect(c("run_id", "cultivar_code", pars, "fert_factor",
        "sow_offset", "n_matched_obs", "sim_mean_all", "obs_mean_matched", "d", "RMSE", "PBIAS"),
        names(do.call(rbind, compare)))], row.names = FALSE)
}
cat("\nxlsx files ->", out_dir, "\n")
