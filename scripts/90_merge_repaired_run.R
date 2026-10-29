# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-14 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/90_merge_repaired_run.R
# =============================================================================
# MERGE A REPAIRED PROVINCE RUN INTO A SCENARIO TABLE (2026-10-14). Replaces all rows of one run_id in an incomplete
# <Crop>_simulated_grid_year.csv.gz by the rows of a repaired run (same run, re-simulated with one DSSAT process per cell).
# The original table is copied to the backup folder first; nothing is replaced unless the repaired run is at least as complete.
#
#   Rscript scripts/90_merge_repaired_run.R <table.csv.gz> <repaired_table.csv.gz> <run_id> <backup_dir> [--force]

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 4) stop("usage: Rscript scripts/90_merge_repaired_run.R <table> <repaired_table> <run_id> <backup_dir> [--force]")
orig_f <- args[1]; new_f <- args[2]; rid <- args[3]; bdir <- args[4]; force <- "--force" %in% args
rd <- function(f) utils::read.csv(gzfile(f), stringsAsFactors = FALSE)
o <- rd(orig_f); n <- rd(new_f)
if (!"run_id" %in% names(o) || !"run_id" %in% names(n)) stop("both tables need a run_id column")
if (!identical(names(o), names(n))) stop("the two tables have different columns: ", paste(setdiff(union(names(o), names(n)), intersect(names(o), names(n))), collapse = ", "))
old_r <- o[o$run_id == rid, ]; new_r <- n[n$run_id == rid, ]
cat(sprintf("%s: before %d rows / %d cells | repaired run %d rows / %d cells\n", rid, nrow(old_r), length(unique(old_r$GridID)), nrow(new_r), length(unique(new_r$GridID))))
if (!nrow(new_r)) stop("the repaired table has no rows for ", rid)
if (nrow(new_r) < nrow(old_r) && !force) stop("the repaired run has fewer rows than the original (", nrow(new_r), " < ", nrow(old_r), "); not replacing (use --force)")
dir.create(bdir, recursive = TRUE, showWarnings = FALSE)
bk <- file.path(bdir, paste0(basename(dirname(dirname(dirname(orig_f)))), "_", basename(dirname(dirname(orig_f))), "_", basename(orig_f)))   # <scenario>_<realization>_<file>
if (!file.copy(orig_f, bk, overwrite = FALSE)) stop("could not back up the original to ", bk, " (already there?)")
m <- rbind(o[o$run_id != rid, ], new_r)
tmp <- paste0(orig_f, ".tmp"); con <- gzfile(tmp, "w"); utils::write.csv(m, con, row.names = FALSE); close(con)
if (!file.rename(tmp, orig_f)) stop("could not replace ", orig_f)
cat(sprintf("replaced: table now %d rows, %d cells (was %d rows, %d cells); original kept at %s\n", nrow(m), length(unique(m$GridID)), nrow(o), length(unique(o$GridID)), bk))
