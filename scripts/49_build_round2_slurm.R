# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-24 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/49_build_round2_slurm.R
# =============================================================================
# Build SLURM job arrays for the SECOND-ROUND refinement (2026-09-30
# REWRITE: reads the per-region files under calibration_db/round2/<Crop>/
# written by 48_second_round_refinement.R's v5, instead of one shared
# <Crop>_round2_calibration_db.csv - "execution strategy depends on how many
# iterations per region" (2026-09-30 request), so REGIONS (not raw row
# ranges) are the unit that gets bin-packed into array tasks here, balanced
# by each region's own total workload. Node-balancing/array-task-sizing
# logic and job-template conventions otherwise follow 42_build_hpc_
# package.R (see that script for the full rationale on why each piece is
# shaped this way).
#
# Runs ON THE CLUSTER (or against a local copy) because it needs the REAL
# per-region row counts, which only exist after 48_second_round_
# refinement.R has actually been run there.
#
#   Rscript scripts/49_build_round2_slurm.R <PKG_ROOT> [--max-total-nodes=100]
#
#     PKG_ROOT           the deployed package root (e.g. . if run from
#                        inside it) - reads calibration_db/round2/<Crop>/
#                        *.csv and writes slurm/job_<Crop>_round2.sbatch +
#                        slurm/round2_manifest/<Crop>_task*.txt +
#                        slurm/submit_round2.sh directly into it.
#     --max-total-nodes=N  node budget across every crop's round-2 array
#                          (100 by default - vs round 1's 20)
#     --results-dir=DIR   BASE where round-2 output lands, RELATIVE to
#                         PKG_ROOT (default "results2" - kept separate from
#                         round 1's "results/" per 2026-08-24 request). Each
#                         REGION gets its own subfolder underneath this
#                         (results2/<Crop>/<Region>/, 2026-09-30 request:
#                         "simulation and validation for regions
#                         separately") - never shared with another region.
#
# Execution model (2026-09-30): each array TASK is assigned a LIST of WHOLE
# regions (never splits one region's rows across two tasks) via
# slurm/round2_manifest/<Crop>_task<NNNN>.txt (one region file-stem per
# line). The generated job_<Crop>_round2.sbatch loops over its own manifest
# at RUNTIME, and for each region: runs it (RESULTS_DIR pointed at that
# region's own dedicated folder, so its results never mix with another
# region's), then immediately scores it (extract_region_best.R) before
# moving to the next region in its list. Regions are bin-packed into
# manifests by TOTAL WORKLOAD (iteration count x per-iteration cost), not by
# a fixed region-count-per-task, so a task with many cheap small regions
# balances against a task with one expensive large region.

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/49_build_round2_slurm.R <PKG_ROOT> [--max-total-nodes=100] [--results-dir=results2] [--design-subdir=round2] [--tag=round2] [--post=extract|none]")
PKG_ROOT_ABS <- normalizePath(pos[1])
maxn_arg <- grep("^--max-total-nodes=", args, value = TRUE)
MAX_TOTAL_NODES <- if (length(maxn_arg)) as.integer(sub("^--max-total-nodes=", "", maxn_arg[1])) else 100L
cpn_arg <- grep("^--cores-per-node=", args, value = TRUE)
CORES <- if (length(cpn_arg)) as.integer(sub("^--cores-per-node=", "", cpn_arg[1])) else 128L
rd_arg <- grep("^--results-dir=", args, value = TRUE)
RESULTS_DIR2 <- if (length(rd_arg)) sub("^--results-dir=", "", rd_arg[1]) else "results2"
# 2026-10-06: the same builder now also serves the literature-constrained
# refinement rounds (75_literature_refine.R). Defaults reproduce round 2 exactly.
#   --design-subdir=lit/R3   per-region design files live in calibration_db/<this>/<Crop>/ (default round2)
#   --tag=litR3              names the job files (job_<Crop>_<tag>.sbatch), manifests (<tag>_manifest/),
#                            logs and submit_<tag>.sh (default round2)
#   --post=none              do NOT score each region inside the job (75 collects everything afterwards);
#                            default "extract" runs extract_region_best.R per region as round 2 always did
getstr <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
DESIGN_SUB <- getstr("design-subdir", "round2")
TAG <- getstr("tag", "round2")
POST <- getstr("post", "extract")
# 2026-10-24 --packing=cores (request: "one core per iteration and use as many nodes as possible"): instead of packing whole regions into a few tasks that process
# their regions one after the other (a 20-run region then keeps only 20 of 100 cores busy), the number of array tasks is ceiling(runs / (0.9 x cores per node)), regions are packed
# so that each task holds about one node's worth of iterations, and inside a task the regions run CONCURRENTLY, each with --cores = its own number of runs
# (one core per iteration), in waves that never exceed the cores of the node. Default is now "cores" (user request 2026-10-24); --packing=time gives the earlier behaviour (whole regions one after the other, nodes chosen by wall time).
PACKING <- getstr("packing", "cores")
if (!PACKING %in% c("time", "cores")) stop("--packing must be time or cores")
if (!POST %in% c("extract", "none")) stop("--post must be extract or none")
JOBTAG <- if (identical(TAG, "round2")) "r2" else tolower(TAG)

wl <- function(text, path) {
  con <- file(path, open = "wb"); on.exit(close(con))
  writeLines(text, con, sep = "\n")
}

CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
# same FULL-DOMAIN per-run cost as 42_build_hpc_package.R (2,359 grids,
# 41 seasons) - Cassava's ~360-day cycle costs ~7x a cereal's. Round 2 rows
# each carry their OWN "target_grid_ids" (a row is only meant to fit one
# region, not the whole domain, so hpc_common.R::prepare_row() restricts
# that row's actual simulation to just those grids). Per-row cost below is
# scaled DOWN from the full-domain figure by how many grids that region
# targets, with two adjustments since DSSAT's cost is not perfectly linear
# in grid count:
#  - a SMALL_BATCH_MULTIPLIER (2x): the domain-wide CPU_H assumes ~99-grid
#    chunks amortizing DSSAT's own startup cost efficiently (confirmed
#    empirically: 198 treatments combined finished in 86.2s vs an implied
#    ~100s for a single 99-treatment chunk alone - startup cost is a real,
#    non-negligible fraction of a SMALL chunk's total time). A region with a
#    handful of grids is a far smaller batch than that, so its per-treatment
#    cost is assumed proportionally worse, not the same rate.
#  - a MIN_OVERHEAD_H floor: DSSAT still has to initialise/read files/run 41
#    years even for one grid, so cost can't shrink to zero as grid count
#    does. 0.01 core-h (~36s) is an ESTIMATE, not a measurement - update if
#    the actual measured cost differs noticeably once round-2 jobs run.
CPU_H_FULL_DOMAIN <- c(Maize = 0.44, Rice = 0.44, Cassava = 0.44 * 7, PearlMillet = 0.44, Sorghum = 0.44)
NGRID_FULL_DOMAIN <- 2359
SMALL_BATCH_MULTIPLIER <- 2
MIN_OVERHEAD_H <- 0.01
WALLTIME_CAP_H <- 24   # PIK "short" QOS - see 42_build_hpc_package.R for the full reasoning
TASK_H <- max(1, WALLTIME_CAP_H - 2)

region_file_stem <- function(f) sub("[.]csv$", "", basename(f))

# ---- per-crop: discover every region's own file, compute its workload -----
crop_regions <- list()   # crop -> data.frame(stem, region, n_rows, cpu_h)
plan <- list()
for (crop in CROPS) {
  rdir <- file.path(PKG_ROOT_ABS, "calibration_db", DESIGN_SUB, crop)
  if (!dir.exists(rdir)) { message(sprintf("%-12s no calibration_db/%s/%s/ - skipping (build the design first)", crop, DESIGN_SUB, crop)); next }
  files <- list.files(rdir, pattern = "[.]csv$", full.names = TRUE)
  if (!length(files)) { message(sprintf("%-12s calibration_db/%s/%s/ has no region files - skipping", crop, DESIGN_SUB, crop)); next }

  per_row_full <- CPU_H_FULL_DOMAIN[[crop]] / NGRID_FULL_DOMAIN
  reg <- do.call(rbind, lapply(files, function(f) {
    db <- utils::read.csv(f, stringsAsFactors = FALSE)
    if (!nrow(db)) return(NULL)
    if (!"target_grid_ids" %in% names(db)) stop(sprintf(
      "%s has no target_grid_ids column - was it built by an OLDER version of 48_second_round_refinement.R? Rebuild it first.", f))
    n_grids <- length(strsplit(db$target_grid_ids[1], ",")[[1]])
    cpu_h_per_row <- max(MIN_OVERHEAD_H, per_row_full * n_grids * SMALL_BATCH_MULTIPLIER)
    data.frame(stem = region_file_stem(f), region = db$region[1], n_rows = nrow(db),
              cpu_h = cpu_h_per_row * nrow(db), stringsAsFactors = FALSE)
  }))
  if (is.null(reg) || !nrow(reg)) { message(sprintf("%-12s every region file was empty - skipping", crop)); next }
  crop_regions[[crop]] <- reg
  plan[[crop]] <- data.frame(crop = crop, regions = nrow(reg), runs = sum(reg$n_rows),
                             cpu_h = round(sum(reg$cpu_h), 2), stringsAsFactors = FALSE)
}
if (!length(plan)) stop("no calibration_db/", DESIGN_SUB, "/<Crop>/ region files found under ", file.path(PKG_ROOT_ABS, "calibration_db", DESIGN_SUB),
                        " - build the design first (48_second_round_refinement.R, or 75_literature_refine.R design)")
p <- do.call(rbind, plan)

# ---- balance nodes across crops (same greedy makespan-minimisation as
# 42_build_hpc_package.R, with the same MIN_USEFUL_WALL_H floor as before -
# round 2's total workload can be tiny even across many regions, so don't
# keep splitting an already-trivial crop across ever more nodes).
MIN_USEFUL_WALL_H <- 0.25   # ~15 min - stop adding nodes once a crop is already faster than this
nodes <- setNames(rep(1L, nrow(p)), p$crop)
budget <- MAX_TOTAL_NODES - length(nodes)
if (budget < 0) stop("MAX_TOTAL_NODES must be >= number of crops with round-2 region files (", length(nodes), ")")
cpu_h_named <- setNames(p$cpu_h, p$crop)
while (budget > 0) {
  wall <- cpu_h_named / CORES / nodes
  worst <- names(which.max(wall))
  if (wall[[worst]] <= MIN_USEFUL_WALL_H) break
  nodes[worst] <- nodes[worst] + 1L
  budget <- budget - 1L
}
p$nodes <- unname(nodes[p$crop])

# ---- size array_tasks, same two-constraint logic as before (cap each
# task's own work to TASK_H, never fewer tasks than nodes) - but the UNIT
# being packed into those tasks is now WHOLE REGIONS, not raw rows.
p$array_tasks <- pmax(ceiling(p$cpu_h / CORES / TASK_H), p$nodes)
p$est_wall_h <- round(p$cpu_h / CORES / p$nodes, 2)
if (identical(PACKING, "cores")) {
  want <- pmax(1L, as.integer(ceiling(p$runs / (CORES * 0.9))))
  if (sum(want) > MAX_TOTAL_NODES) want <- pmax(1L, as.integer(floor(want * MAX_TOTAL_NODES / sum(want))))
  p$nodes <- want; p$array_tasks <- want
  per_iter_h <- vapply(p$crop, function(cr) max(crop_regions[[cr]]$cpu_h / crop_regions[[cr]]$n_rows), 0)
  p$est_wall_h <- round(per_iter_h * pmax(1, ceiling(p$runs / (p$nodes * CORES))), 2)      # one wave of iterations, one core each (more waves only if the node ceiling binds)
}

# ---- bin-pack each crop's regions into its array_tasks manifests, by
# TOTAL WORKLOAD (2026-09-30 request: "execution strategy depend[s] how
# many iteration per region") - classic greedy LPT (longest-processing-time
# first) scheduling: sort regions by cost descending, always add the next
# region to whichever bucket currently has the smallest total. This keeps
# every array task's own finish time close to every other task's, rather
# than e.g. one task getting all the expensive regions.
manifest_dir <- file.path(PKG_ROOT_ABS, "slurm", paste0(TAG, "_manifest"))
unlink(manifest_dir, recursive = TRUE)   # clean slate - a re-run must not leave a stale manifest from a region that no longer exists
dir.create(manifest_dir, recursive = TRUE, showWarnings = FALSE)

for (i in seq_len(nrow(p))) {
  crop <- p$crop[i]
  reg <- crop_regions[[crop]]
  k <- p$array_tasks[i]
  wt <- if (identical(PACKING, "cores")) reg$n_rows else reg$cpu_h      # cores mode: balance the NUMBER OF ITERATIONS per task (one core each)
  reg <- reg[order(-wt), ]; wt <- sort(wt, decreasing = TRUE)
  bucket_total <- numeric(k)
  bucket_regions <- vector("list", k)
  for (r in seq_len(nrow(reg))) {
    b <- which.min(bucket_total)
    bucket_regions[[b]] <- c(bucket_regions[[b]], reg$stem[r])
    bucket_total[b] <- bucket_total[b] + wt[r]
  }
  for (b in seq_len(k)) {
    f <- file.path(manifest_dir, sprintf("%s_task%04d.txt", crop, b))
    wl(if (length(bucket_regions[[b]])) bucket_regions[[b]] else character(0), f)
  }
  message(sprintf("%-12s %d region(s) packed into %d task manifest(s) (bucket totals: %s %s)",
                  crop, nrow(reg), k, paste(round(bucket_total, 2), collapse = ", "), if (identical(PACKING, "cores")) "iterations" else "core-h"))
}

for (i in seq_len(nrow(p))) {
  crop <- p$crop[i]
  loop_time <- c(
    "while IFS= read -r region || [ -n \"$region\" ]; do",
    "  [ -z \"$region\" ] && continue",
    sprintf("  db=\"calibration_db/%s/%s/${region}.csv\"", DESIGN_SUB, crop),
    "  n=$(($(wc -l < \"$db\") - 1))",
    "  echo \"=== region: $region ($n combination(s)) ===\"",
    sprintf("  export RESULTS_DIR=%s/%s/${region}   # this region's OWN dedicated results folder - never shared with another region", RESULTS_DIR2, crop),
    sprintf("  $R_BIN scripts/hpc_run_iterations.R %s --rows=1:$n --cores=${SLURM_CPUS_PER_TASK:-%d} --db=\"$db\"", crop, CORES),
    if (identical(POST, "extract")) sprintf("  $R_BIN scripts/extract_region_best.R \"%s\" %s \"$region\" --results-dir=$RESULTS_DIR", PKG_ROOT_ABS, crop)
    else "  # --post=none: scoring of this region happens afterwards, for all regions at once (75_literature_refine.R collect)",
    "done < \"$manifest\""
  )
  loop_cores <- c(
    "# --packing=cores: the regions of this task run CONCURRENTLY, one core per iteration, in waves that never exceed the cores of the node",
    "regions=(); while IFS= read -r region || [ -n \"$region\" ]; do [ -n \"$region\" ] && regions+=(\"$region\"); done < \"$manifest\"",
    sprintf("NODE_CORES=${SLURM_CPUS_PER_TASK:-%d}", CORES),
    "used=0",
    "for region in \"${regions[@]}\"; do",
    sprintf("  db=\"calibration_db/%s/%s/${region}.csv\"", DESIGN_SUB, crop),
    "  n=$(($(wc -l < \"$db\") - 1)); cn=$n; (( cn > NODE_CORES )) && cn=$NODE_CORES",
    "  if (( used + cn > NODE_CORES )); then wait; used=0; fi",
    "  echo \"=== region: $region ($n combination(s), $cn core(s)) ===\"",
    "  (",
    sprintf("    export RESULTS_DIR=%s/%s/${region}", RESULTS_DIR2, crop),
    sprintf("    $R_BIN scripts/hpc_run_iterations.R %s --rows=1:$n --cores=$cn --db=\"$db\"", crop),
    if (identical(POST, "extract")) sprintf("    $R_BIN scripts/extract_region_best.R \"%s\" %s \"$region\" --results-dir=$RESULTS_DIR", PKG_ROOT_ABS, crop) else "    :",
    "  ) &",
    "  used=$((used + cn))",
    "done",
    "wait"
  )
  loop_lines <- if (identical(PACKING, "cores")) loop_cores else loop_time
  wl(c(
    "#!/bin/bash",
    sprintf("#SBATCH --job-name=dssat_%s_%s", tolower(crop), JOBTAG),
    "#SBATCH --account=__ACCOUNT__",
    "#SBATCH --partition=__PARTITION__",
    "#SBATCH --qos=short                 # matches WALLTIME_CAP_H=24h",
    "#SBATCH --nodes=1",
    "#SBATCH --ntasks-per-node=1",
    sprintf("#SBATCH --cpus-per-task=%d", CORES),
    "#SBATCH --time=__TIME__",
    sprintf("#SBATCH --array=1-%d%%%d", p$array_tasks[i], p$nodes[i]),
    sprintf("#SBATCH --output=%s/logs/%s_%s_%%A_%%a.out", PKG_ROOT_ABS, crop, TAG),
    sprintf("#SBATCH --error=%s/logs/%s_%s_%%A_%%a.err", PKG_ROOT_ABS, crop, TAG),
    "",
    "set -euo pipefail",
    # ABSOLUTE path, not "$(dirname "$0")/config.env" - SLURM copies a
    # submitted script into its own spool directory before running it, so $0
    # inside a batch job does not point back to slurm/ on the shared
    # filesystem (same fix as job_<Crop>.sbatch, 2026-08-14).
    sprintf("source \"%s/slurm/config.env\"", PKG_ROOT_ABS),
    "module load \"$R_MODULE\"",
    "module load \"$DSSAT_MODULE\"",
    "cd \"$PKG_ROOT\"",
    "",
    sprintf("# %s ROUND 2: %d nodes, %d array tasks, each processing a LIST of WHOLE", crop, p$nodes[i], p$array_tasks[i]),
    "# regions (never splitting one region's rows across two tasks) - see",
    sprintf("# slurm/%s_manifest/%s_task<NNNN>.txt for each task's own list.", TAG, crop),
    sprintf("manifest=\"%s/slurm/%s_manifest/%s_task$(printf '%%04d' $SLURM_ARRAY_TASK_ID).txt\"", PKG_ROOT_ABS, TAG, crop),
    "if [ ! -s \"$manifest\" ]; then echo \"no regions assigned to this task ($manifest) - nothing to do\"; exit 0; fi",
    loop_lines),
    file.path(PKG_ROOT_ABS, "slurm", sprintf("job_%s_%s.sbatch", crop, TAG)))
}

wl(c("#!/bin/bash",
  "# Submit every crop's ROUND-2 refinement array. Edit slurm/config.env",
  "# first if you haven't already (round 1's config.env is reused as-is -",
  "# same account/partition/modules, nothing round-2-specific to configure).",
  "set -euo pipefail",
  "cd \"$(dirname \"$0\")\"",
  "source ./config.env",
  "",
  "fill() {  # substitute the account/partition/time placeholders",
  "  sed -e \"s/__ACCOUNT__/$HPC_ACCOUNT/\" -e \"s/__PARTITION__/$HPC_PARTITION/\" -e '/^#SBATCH --[a-z-]*=$/d' \\",
  "      -e \"s/__TIME__/$HPC_TIME/\" \"$1\"",
  "}",
  "",
  sprintf("for f in job_*_%s.sbatch; do", TAG),
  "  fill \"$f\" > \".$f.tmp\"",
  "  ID=$(sbatch --parsable \".$f.tmp\"); rm -f \".$f.tmp\"",
  "  echo \"submitted $f as job $ID\"",
  "done",
  "echo",
  "echo 'watch with:  squeue -u $USER'",
  if (identical(POST, "extract")) c("echo 'once every array finishes, merge the winners with:'", "echo '  Rscript scripts/55_merge_round2_best.R .'")
  else "echo 'once every array finishes, collect with:  Rscript scripts/75_literature_refine.R collect . --round=N'"),
  file.path(PKG_ROOT_ABS, "slurm", sprintf("submit_%s.sh", TAG)))

cat(sprintf("\n=== round-2 SLURM design (%d crop array(s), node ceiling %d, packing %s, output -> %s/<Crop>/<Region>/) ===\n", nrow(p), MAX_TOTAL_NODES, PACKING, RESULTS_DIR2))
print(p[, c("crop", "regions", "runs", "cpu_h", "nodes", "est_wall_h", "array_tasks")], row.names = FALSE)
cat(sprintf("\ntotal: %d region(s), %d runs | %.0f core-hours | %d nodes | ~%.1f h wall (worst crop)\n",
            sum(p$regions), sum(p$runs), sum(p$cpu_h), sum(p$nodes), max(p$est_wall_h)))
cat("\n->", file.path(PKG_ROOT_ABS, "slurm"), sprintf("(job_<Crop>_%s.sbatch x %d, submit_%s.sh)\n", TAG, nrow(p), TAG))
cat("->", manifest_dir, "(one task manifest file per array task, listing its assigned regions)\n")
cat("output will land under ->", file.path(PKG_ROOT_ABS, RESULTS_DIR2), "/<Crop>/<Region>/ (one folder per region)\n")
cat("run: cd", file.path(PKG_ROOT_ABS, "slurm"), sprintf("&& bash submit_%s.sh\n", TAG))
if (identical(POST, "extract")) cat("once every array finishes: Rscript scripts/55_merge_round2_best.R", PKG_ROOT_ABS, "\n")
