# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-20 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/42_build_hpc_package.R
# =============================================================================
# Assemble the HPC migration package: every input, the calibration
# databases, the R library and the SLURM job scripts, in one self-contained tree
# that can be rsync'd and run.
#
# 2026-07-31: MIGRATED from DKRZ Levante to a new cluster (PIK, project
# "climakid", a previous user account - scratch at /p/tmp/<previous_user>, project storage at
# /p/projects/climakid).
# 2026-09-28: MIGRATED AGAIN, a previous user account -> user "ponraj" (the user's own
# account, received after this project began under a colleague's) - scratch
# now /p/tmp/ponraj instead of /p/tmp/<previous_user>. Everything below derives from
# PKG_ROOT_ABS/SCRATCH_DIR (see those two lines), so this was a two-line
# change, not a scattered find-replace - confirm ponraj has access to the
# SAME SLURM account (HPC_ACCOUNT=climakid below) and the SAME project
# storage (/p/projects/climakid, for the DSSAT_EXE binary and any old
# backup data there) before submitting anything under the new account -
# `sacctmgr -p show assoc where user=ponraj` re-run as ponraj is the same
# discovery command used to originally confirm this for the previous account.
# The values below marked "TODO CONFIRM ON CLUSTER" are
# carried over from Levante as placeholders ONLY - they are almost certainly
# wrong on the new system (different SLURM account/partition naming, possibly
# a different core-count-per-node, wall-time cap, and concurrent-job ceiling,
# different module names, different/no Spack layout for GDAL/PROJ/etc). Run
# the discovery commands in the README's "On the cluster, once" section and
# feed the real answers back into slurm/config.env before submitting anything.
#
# Design: 5 independent SLURM job ARRAYS, one per crop ("5 computers"), each
# array a dedicated group of nodes for that crop only. Node counts are NOT
# simply 1-each: cassava alone is 67% of the total core-hours (its ~360-day
# cycle costs ~7x a cereal's), so 1 node each would leave cassava running for
# ~17 days while most of the allowed concurrent-job slots sit unused. Instead
# a small greedy allocator hands out the available slots one at a time to
# whichever crop currently has the longest projected finish time, which
# balances all 5 crops to within a few hours of each other (see the table this
# script prints). Every array task uses exactly 1 node - the bug in an earlier
# version of this script set --nodes= to the CROP'S TOTAL node count on EVERY
# task, which would have requested e.g. 12 nodes per task for 12 concurrent
# cassava tasks (144 nodes) instead of 1 node x 12 tasks.
#
#   Rscript scripts/42_build_hpc_package.R [dest] [--with-weather] [--max-total-nodes=N]
#
# --max-total-nodes is the ceiling the 5 crops' node counts must sum to.
# Default 20 is a LEFTOVER Levante value (its documented 20-concurrent-job
# account ceiling) - TODO CONFIRM the new cluster's actual concurrent-job/node
# limit and pass --max-total-nodes=N to match, or SLURM will just queue the
# excess with no effect (or, if the new cluster's limit is HIGHER, this
# under-uses what you're actually allowed).

args <- commandArgs(trailingOnly = TRUE)
this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, "..")); repo <- normalizePath(file.path(root, ".."))
# 2026-07-31: defaults to a NEW "hpc_pik" folder (not "hpc_dkrz") per explicit
# request - the old hpc_dkrz/ is left alone as a historical record of the
# Levante deployment, this cluster's package builds separately from scratch.
DEST <- if (length(args) >= 1 && !startsWith(args[1], "--")) args[1] else
          file.path(repo, "hpc_pik")
WITH_WEATHER <- "--with-weather" %in% args
maxn_arg <- grep("^--max-total-nodes=", args, value = TRUE)
MAXN_ARG <- if (length(maxn_arg)) as.integer(sub("^--max-total-nodes=", "", maxn_arg[1])) else NA
cpn_arg <- grep("^--cores-per-node=", args, value = TRUE)
CPN_ARG <- if (length(cpn_arg)) as.integer(sub("^--cores-per-node=", "", cpn_arg[1])) else NA
# 2026-09-30 request ("assign each core 8 hours only to cassava for others
# 2-3 hours work"): PER-CROP task-duration targets, replacing the single
# blanket WALLTIME_CAP_H/TASK_H used for every crop alike. Cassava's real
# per-iteration cost turned out ~37% higher than originally estimated once
# actually measured on the cluster (254 min vs the old 185 min guess) - a
# SHORTER, crop-specific time window is both safer (less lost work if a task
# is preempted/killed) and may schedule better under cluster contention
# (shorter time REQUESTS are easier for backfill to slot into free gaps than
# a blanket 24h ask - see the earlier scontrol update TimeLimit= experiment
# this session, which targeted the exact same idea one-off, on already-
# submitted jobs, rather than baking it into the build).
th_cassava_arg <- grep("^--task-hours-cassava=", args, value = TRUE)
TASK_HOURS_CASSAVA <- if (length(th_cassava_arg)) as.numeric(sub("^--task-hours-cassava=", "", th_cassava_arg[1])) else 8
th_default_arg <- grep("^--task-hours-default=", args, value = TRUE)
TASK_HOURS_DEFAULT <- if (length(th_default_arg)) as.numeric(sub("^--task-hours-default=", "", th_default_arg[1])) else 2.5
tsm_arg <- grep("^--task-safety-margin=", args, value = TRUE)
# extra buffer ON TOP OF each crop's own cpu_h_per_run estimate when deciding
# how many iterations safely fit in one task-duration window - guards
# against the SAME kind of estimate-vs-reality gap Cassava just showed for
# the other crops too, which have not yet been directly measured.
TASK_SAFETY_MARGIN <- if (length(tsm_arg)) as.numeric(sub("^--task-safety-margin=", "", tsm_arg[1])) else 1.2
if (any(grepl("^--(target-hours|max-concurrent)=", args)))
  message("note: --target-hours/--max-concurrent are no longer used - this",
          " version allocates nodes per crop directly. Use --max-total-nodes.")

# Single source of truth for the deployed package's absolute path on the
# cluster - used both in config.env's PKG_ROOT export AND directly in every
# sbatch template's --output/--error paths below (2026-08-14 fix: those were
# relative "logs/..." paths, which SLURM resolves relative to wherever
# `sbatch` was actually INVOKED from, not $PKG_ROOT - since submit_all.sh
# cd's into slurm/ before calling sbatch, every job's logs silently tried to
# write to a non-existent slurm/logs/ instead of PKG_ROOT/logs/, causing
# EVERY job to fail instantly with no log ever written anywhere. Absolute
# paths in the SBATCH directives themselves make this correct regardless of
# where sbatch is ever invoked from.)
# 2026-08-24: moved from /p/projects/climakid (backed-up, but the WHOLE /p
# mount under that path is at 100% capacity cluster-wide - 217G free of 70T -
# not just a per-user quota, confirmed via df -h) to /p/tmp (a completely
# separate, much larger filesystem: 325T free of 1.0P, confirmed via df -h).
# This also matches PIK's own HPC2024 documentation (PIK_HPC.docx,
# "Filesystems and Storage"): /p/tmp is explicitly the recommended place to
# RUN JOBS FROM ("designed for high I/O throughput"), while /p/projects is
# for durable backed-up data. Tradeoff: /p/tmp is NOT backed up and has
# auto-cleanup of old/inactive files (exact retention period undocumented) -
# so once a crop's calibration finishes, copy ONLY the final selected
# results back to /p/projects/climakid/dssat_wa for permanent storage;
# don't leave the full working tree here indefinitely.
PKG_ROOT_ABS <- "/p/tmp/ponraj/dssat_wa"   # 2026-09-28: migrated from /p/tmp/<previous_user>/dssat_wa

CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
CR    <- c(Maize = "MZ", Rice = "RI", Cassava = "CS", PearlMillet = "ML", Sorghum = "SG")
# Cost of ONE simulation (all 2359 grids x 41 seasons), in core-hours.
# Maize: measured directly under the CURRENT design (one core runs a whole
# iteration as ONE combined DSSAT batch, not 24 separate launches - see
# run_iteration_batch() in hpc_common.R). Three real iterations on a Windows
# box (25.3, 25.8, 28.6 minutes, prep+run combined) average 26.6 min =
# 0.44 core-h. This is LOWER than an earlier 0.66 measured under the previous
# 24-launches-per-iteration design - consolidating into one batch measurably
# cuts DSSAT's own per-launch startup cost, it is not just a re-measurement.
# Rice/PearlMillet/Sorghum: NOT yet measured under this design - still
# assumed equal to maize (same 2,359-grid/41-year structure). Cassava: 2026-
# 09-30 UPDATE - now MEASURED directly from the actual round-1 cluster run
# (254 min = 4.233 core-h per full-domain iteration on one core, task
# 2362423_1), replacing the earlier ~7x-a-cereal GUESS (0.44*7=3.08 core-h) -
# the real cost came in ~37% higher than that estimate. Before submitting a
# future round, measure the others too with:
#   Rscript scripts/hpc_run_iterations.R <Crop> --rows=1:1 --cores=1
# and update the numbers below - they directly set the node allocation.
CPU_H <- c(Maize = 0.44, Rice = 0.44, Cassava = 254 / 60, PearlMillet = 0.44, Sorghum = 0.44)

mk <- function(...) { p <- file.path(DEST, ...); dir.create(p, recursive = TRUE, showWarnings = FALSE); p }
# writeLines() opens a text-mode connection by default, which on Windows
# translates every \n to \r\n - fatal for shell scripts and config.env that
# will only ever run on Linux (the cluster). "module load R/4.3.2\r"
# does not match any real module name, and bash chokes on \r in scripts the
# same way. Opening the connection in binary mode ("wb") writes exactly the
# bytes given, regardless of which OS this builder itself runs on.
wl <- function(text, path) {
  con <- file(path, open = "wb"); on.exit(close(con))
  writeLines(text, con, sep = "\n")
}
cp <- function(from, to_rel, rec = FALSE, quiet = FALSE) {
  if (!file.exists(from)) {
    if (!quiet) message("  skip (missing): ", basename(from))
    return(invisible())
  }
  to <- file.path(DEST, to_rel); dir.create(if (rec) to else dirname(to), recursive = TRUE, showWarnings = FALSE)
  if (rec) file.copy(list.files(from, full.names = TRUE), to, recursive = TRUE, overwrite = TRUE)
  else file.copy(from, to, overwrite = TRUE)
}

unlink(file.path(DEST, c("R", "scripts", "slurm", "config", "calibration_db")), recursive = TRUE)
for (d in c("inputs", "calibration_db", "R", "scripts", "slurm", "transfer", "results", "logs")) mk(d)

# ---- 1. R library + the scripts the HPC actually needs ----------------------
# The workers live in dssat-autocal/hpc/ and are STAGED here; keeping them in the
# source tree means the unlink above can never delete them.
cp(file.path(root, "R"), "R", rec = TRUE)
cp(file.path(root, "config"), "config", rec = TRUE)
for (f in c("hpc_common.R", "hpc_ranking.R", "hpc_run_iterations.R", "hpc_collect.R",
            "hpc_rasterize_best.R", "hpc_export_yields_xlsx.R", "hpc_benchmark_maize.R"))
  cp(file.path(root, "hpc", f), file.path("scripts", f))
# second-round refinement + its SLURM generator (2026-08-24) live in
# scripts/ already (not hpc/, unlike the files above), so copied straight
# across.
for (f in c("48_second_round_refinement.R", "49_build_round2_slurm.R", "50_classify_region_variance.R",
            "51_regional_validation_report.R", "52_plot_regional_maps.R", "run_regional_maps.sh",
            "53_compare_rounds.R", "32_apply_fao_sowing_calendar.R", "test_sowing_calendar.R",
            "verify_sowing_in_summary.R", "run_sowing_test.sh", "run_sowing_test_parallel.sh",
            "extract_region_best.R", "55_merge_round2_best.R",
            "56_finalize_round2.R", "57_plot_round_comparison_maps.R", "60_extract_climate_indicators.R",
            "61_climate_yield_regression.R", "62_extract_final_sim_yields.R", "63_regional_climate_regression.R", "64_observed_climate_regression.R", "74_best_within_literature_range.R", "75_literature_refine.R", "76_round2_within_range.R", "diag_round2_no_winner.R",
            "58_collect_report_package.R", "59_make_report_maps.R"))
  cp(file.path(root, "scripts", f), file.path("scripts", f))
# raster / simulated-yield array job (2026-10-06): slurm/ job + submit helper, and the one-command script sync
cp(file.path(root, "hpc", "job_rasters_array.sbatch"), file.path("slurm", "job_rasters_array.sbatch"))
cp(file.path(root, "hpc", "submit_rasters.sh"), file.path("slurm", "submit_rasters.sh"))
cp(file.path(root, "hpc", "run_lit_rounds.sh"), file.path("slurm", "run_lit_rounds.sh"))
# final production run: simulate each province once with its finalized coefficients, then rasters + validation + package
for (f in c("job_final_run.sbatch", "job_final_post.sbatch", "submit_final_run.sh", "job_scenario.sbatch", "submit_scenarios.sh", "job_miroc_links.sbatch", "submit_miroc_all.sh", "job_scenario_rasters.sbatch", "test_one_province_per_crop.sh", "test_weather_bisect.sh", "job_miroc_clean.sbatch", "repro_one_run.sh", "repair_incomplete_runs.sh", "collect_scenario_package.sh", "collect_filex_calibration.sh", "submit_co2_sensitivity.sh", "submit_adaptation.sh", "run_irrigation_recalibration.sh")) cp(file.path(root, "hpc", f), file.path("slurm", f))
Sys.chmod(file.path(DEST, "slurm", "submit_final_run.sh"), "0755")
for (f in c("77_build_final_run.R", "77_final_validation.R", "78_collect_final_package.R", "79_inspect_rasters.R", "81_check_scenario_output.R", "82_scenario_rasters.R", "83_diagnose_scenario_failures.R", "84_compare_swap_subset.R", "85_summarize_one_province_test.R", "86_show_dssat_run.R", "87_summarize_bisect.R", "88_scenario_yield_range.R", "90_merge_repaired_run.R", "91_export_filex.R", "92_irrigation_recalibration.R", "93_build_adaptation_inputs.R", "miroc_weather_audit_link.sh", "miroc_weather_scan_values.sh", "miroc_weather_clean.sh", "miroc_co2_swap.sh")) cp(file.path(root, "scripts", f), file.path("scripts", f))
cp(file.path(root, "hpc", "lit_reset.sh"), file.path("slurm", "lit_reset.sh"))
Sys.chmod(file.path(DEST, "slurm", "lit_reset.sh"), "0755")
Sys.chmod(file.path(DEST, "slurm", "run_lit_rounds.sh"), "0755")
cp(file.path(root, "hpc", "sync_scripts_to_cluster.sh"), file.path("transfer", "sync_scripts_to_cluster.sh"))
Sys.chmod(file.path(DEST, "slurm", "submit_rasters.sh"), "0755")
Sys.chmod(file.path(DEST, "transfer", "sync_scripts_to_cluster.sh"), "0755")
Sys.chmod(file.path("scripts", "run_sowing_test.sh"), "0755")
Sys.chmod(file.path("scripts", "run_sowing_test_parallel.sh"), "0755")
Sys.chmod(file.path("scripts", "run_regional_maps.sh"), "0755")
# admin boundary shapefile (25MB, small enough for the normal build - not a
# separate weather-style transfer step) - needed by 52_plot_regional_maps.R
# to draw country/region borders (2026-08-25: user chose to run the mapping
# script ON the cluster and copy the resulting PNGs back, rather than
# running it locally against a pulled-back CSV).
cp(file.path(repo, "shp"), "shp", rec = TRUE)

# ---- 2. inputs --------------------------------------------------------------
for (crop in CROPS) cp(file.path(repo, "project", crop), file.path("inputs", "project", crop), rec = TRUE)
cp(file.path(repo, "Soil_DSSAT", "WAF.SOL"), "inputs/soil/WAF.SOL")
cp(file.path(repo, "Soil_DSSAT", "initial_conditions_layers.csv"), "inputs/soil/initial_conditions_layers.csv")
cp(file.path(repo, "sowing_window_combined.csv"), "inputs/sowing/sowing_window_combined.csv")
# updated FAO sowing calendar (2026-09-28 request) - copied in, then merged
# over sowing_window_combined.csv right here (32_apply_fao_sowing_calendar.R,
# FAO's value winning per grid+crop where it has one, old value kept as
# fallback elsewhere) so every fresh build already has sowing_window_fao_
# 2026.csv ready - the file hpc_common.R reads by default (SOWING_FILE env
# var overrides back to the pre-FAO file if ever needed).
cp(file.path(repo, "FAO_sowing_dates.csv"), "inputs/sowing/FAO_sowing_dates.csv", quiet = TRUE)
if (file.exists(file.path(DEST, "inputs", "sowing", "FAO_sowing_dates.csv"))) {
  system2("Rscript", c(shQuote(file.path(repo, "dssat-autocal", "scripts", "32_apply_fao_sowing_calendar.R")),
                       shQuote(DEST)))
}
cp(file.path(repo, "Outputs", "calibration", "observations_dedup.csv"), "inputs/obs/observations_dedup.csv")
# detrended variant (48_detrend_observations.R) - copied only if it exists so
# this doesn't fail on an install where detrending was never run; select it
# at runtime via OBS_FILE=observations_dedup_detrended.csv (see load_obs() in
# hpc_common.R), the default calibration keeps using the raw file above.
cp(file.path(repo, "Outputs", "calibration", "observations_dedup_detrended.csv"),
   "inputs/obs/observations_dedup_detrended.csv", quiet = TRUE)
cp(file.path(repo, "Outputs", "calibration", "grid_admin_lookup.csv"), "inputs/lookup/grid_admin_lookup.csv")
# DSSAT genotype files + crop templates (small, but must travel with the run)
reg <- utils::read.csv(file.path(root, "config", "crops.csv"), stringsAsFactors = FALSE)
mk("inputs/genotype"); mk("inputs/templates")
for (crop in CROPS) {
  r <- reg[reg$crop == crop, ][1, ]
  base <- tools::file_path_sans_ext(r$cultivar_file)
  # .ECO is optional - CERES-Rice (RICER048) ships without one
  for (ext in c(".CUL", ".SPE")) cp(paste0(base, ext), file.path("inputs/genotype", paste0(basename(base), ext)))
  cp(paste0(base, ".ECO"), file.path("inputs/genotype", paste0(basename(base), ".ECO")), quiet = TRUE)
  cp(r$template, file.path("inputs/templates", basename(r$template)))
}
# weather is 1.3 GB: copied only on request, otherwise rsync'd directly
if (WITH_WEATHER) cp(file.path(repo, "Weather", "W5E5"), "inputs/weather/W5E5", rec = TRUE)

# ---- 3. calibration databases + the work plan -------------------------------
plan <- list()
for (crop in CROPS) {
  f <- file.path(repo, "Outputs", "calibration", sprintf("%s_calibration_db.csv", crop))
  if (!file.exists(f)) next
  cp(f, file.path("calibration_db", basename(f)))
  n <- length(readLines(f, warn = FALSE)) - 1L
  plan[[crop]] <- data.frame(crop = crop, cr = CR[[crop]], runs = n,
                             cpu_h_per_run = CPU_H[[crop]], cpu_h = round(n * CPU_H[[crop]]),
                             stringsAsFactors = FALSE)
}
p <- do.call(rbind, plan)
# how many genetic coefficients each crop calibrates (from the db build)
dbs <- file.path(repo, "Outputs", "calibration", "_calibration_db_summary.csv")
p$n_coef <- if (file.exists(dbs)) {
  s <- utils::read.csv(dbs, stringsAsFactors = FALSE); s$n_coefficients[match(p$crop, s$crop)]
} else NA_integer_

CORES <- if (!is.na(CPN_ARG)) CPN_ARG else 128L  # CONFIRMED via the PIK HPC2024 User Guide (hpc_dkrz/PIK_HPC.docx):
                                                  # "standard"/"priority" partition nodes are 2x64-core AMD EPYC
                                                  # 9554 = 128 cores/node, 768GB RAM. Override with --cores-per-node=N
                                                  # only if this ever changes.
# WALLTIME_CAP_H: PIK uses QOS (Quality of Service), not a single flat
# wall-time cap like DKRZ Levante had. Confirmed limits (PIK_HPC.docx, QOS
# table) on the standard partition: short=24h (2048 CPU/job, 18000 CPU across
# all your jobs - this is the DEFAULT QOS, no special request needed), medium=
# 7 days (1024 CPU/job, 12000 all jobs), long=30 days but only 32 CPU/job (too
# small - not usable for a 128-core node). 24h (the "short" QOS) is used here
# deliberately: it needs no special access/approval, and at PIK's cpu_h_per_run
# this already lets MOST crops finish in a SINGLE array task (no chaining
# needed at all) - very different from Levante, where even the smallest crop
# needed 2-3 chained 8h tasks. If Cassava (the one crop still needing multiple
# tasks) should instead use fewer, bigger chunks, raise this to up to 168 (7
# days, "medium" QOS) and add "#SBATCH --qos=medium" to job_Cassava.sbatch by
# hand after building.
WALLTIME_CAP_H <- 24
# runs_per_task is sized against a SMALLER budget than the wall-time cap
# itself (kept from the 2026-07-29 Levante fix, still good practice generally):
# sizing directly TO the cap leaves zero margin for cluster startup/teardown,
# DSSAT runtime variance between different parameter combinations, or the
# measured cpu_h_per_run being even slightly optimistic. TASK_H is the WORK
# budget (smaller); WALLTIME_CAP_H stays the actual sbatch time REQUESTED, so
# a task finishing early just exits early rather than the job dying at the
# wall-clock edge.
TASK_H <- max(1, WALLTIME_CAP_H - 2)             # ~2h safety margin (bigger absolute margin than Levante's ~1h,
                                                  # since chunks are now much bigger too - proportionally similar)
# MAX_TOTAL_NODES: SLURM account is CONFIRMED (2026-09-28, user ponraj):
# 'sacctmgr -p show assoc where user=ponraj' lists agrati/agrica/epicc (NOT
# climakid, despite ponraj's Unix group membership there) - agrica is what's
# baked into HPC_ACCOUNT below, by explicit user choice. The
# THEORETICAL ceiling under the default "short" QOS is generous - 18000 CPU
# across all your concurrently running jobs = up to 140 nodes at once - but
# that pool is shared with everyone else on the "standard" partition, so
# defaulting to something far more modest here out of courtesy; raise it with
# --max-total-nodes=N once you've checked real cluster load ('sinfo', 'squeue')
# and it seems reasonable for this workload.
MAX_TOTAL_NODES <- if (!is.na(MAXN_ARG)) MAXN_ARG else 20

# ---- 1. balance nodes across crops so no crop is left far behind -----------
# Give every crop 1 node as a baseline, then hand out the rest one at a time
# to whichever crop currently has the LONGEST projected finish time
# (cpu_h / CORES / its current node count). Standard greedy heuristic for
# minimising the slowest finisher (makespan); with cassava alone at ~7x a
# cereal's cost, converges to roughly proportional allocation without needing
# to solve anything by hand. Nodes are decided BEFORE array_tasks (below) -
# array_tasks must FOLLOW whatever node count a crop gets, not the other way
# around, or a crop can end up with more nodes than it has tasks to put them
# on (wasted allocation - nothing for the extra node to run).
nodes <- setNames(rep(1L, nrow(p)), p$crop)
budget <- MAX_TOTAL_NODES - length(nodes)
if (budget < 0) stop("MAX_TOTAL_NODES must be >= number of crops (", length(nodes), ")")
cpu_h_named <- setNames(p$cpu_h, p$crop)
while (budget > 0) {
  wall <- cpu_h_named / CORES / nodes
  worst <- names(which.max(wall))
  nodes[worst] <- nodes[worst] + 1L
  budget <- budget - 1L
}
p$nodes <- unname(nodes[p$crop])

# ---- 2. size array_tasks to actually USE every assigned node ---------------
# 2026-09-30 REWRITE ("assign each core 8 hours only to cassava for others
# 2-3 hours work"): PER-CROP task-duration targets (TASK_HOURS_CASSAVA/
# TASK_HOURS_DEFAULT above) instead of one blanket TASK_H for every crop -
# and sized by DISCRETE ROUNDS, not a continuous cpu_h/CORES/TASK_H average.
# The averaged formula this replaces is only accurate when many rounds of
# iterations fit in one task; at a short, crop-specific window (as low as a
# single round for Cassava at 8h), the discreteness matters - 100 cores each
# doing whole iterations means a task's real duration is
# ceiling(runs_per_task/CORES) iterations' worth of time, not a fractional
# average. TASK_SAFETY_MARGIN inflates the cost estimate used for THIS
# sizing decision only (not the headline cpu_h/est_wall_h reporting below),
# guarding against the same kind of estimate-vs-reality gap Cassava's own
# real measurement just exposed, for the other crops too (not yet directly
# measured under the current design).
# Same node-usage constraint as before still holds: a crop needs at least as
# many array tasks as nodes it was given, or the extra nodes sit idle.
p$task_hours_target <- ifelse(p$crop == "Cassava", TASK_HOURS_CASSAVA, TASK_HOURS_DEFAULT)
p$safe_cost_per_run <- p$cpu_h_per_run * TASK_SAFETY_MARGIN
p$max_rounds_per_task <- pmax(1L, floor(p$task_hours_target / p$safe_cost_per_run))
if (any(p$max_rounds_per_task * p$safe_cost_per_run > p$task_hours_target * 1.5))
  message("NOTE: at least one crop's single-round cost already exceeds its --task-hours target by 50%+ - ",
         "its tasks will run longer than requested regardless (one iteration cannot be split across tasks). ",
         "Check _work_plan.csv's task_hours_target vs actual_task_hours_est after this build.")
p$runs_per_task <- p$max_rounds_per_task * CORES
p$array_tasks <- pmax(ceiling(p$runs / p$runs_per_task), p$nodes)
p$runs_per_task <- pmax(1L, ceiling(p$runs / p$array_tasks))   # re-tighten: don't overshoot if array_tasks got bumped up by the node-floor
p$actual_task_hours_est <- round(ceiling(p$runs_per_task / CORES) * p$safe_cost_per_run, 2)
# --time= per crop, baked directly (not the shared __TIME__/HPC_TIME
# placeholder, which stays a single QOS-level value for the account) - the
# real estimate above PLUS a flat 1h buffer, rounded up to the hour.
p$time_limit_h <- pmax(1L, ceiling(p$actual_task_hours_est + 1))
p$est_wall_h <- round(p$cpu_h / CORES / p$nodes, 1)   # valid since array_tasks >= nodes guarantees full parallel use
utils::write.csv(p, file.path(DEST, "calibration_db", "_work_plan.csv"), row.names = FALSE)

# ---- 4. SLURM ---------------------------------------------------------------
wl(c(
  "# PIK cluster settings (migrated 2026-07-31 from DKRZ Levante - project",
  "# \"climakid\"; migrated again 2026-09-28 from a previous user account to user",
  "# \"ponraj\"'s own account). Values marked TODO are carried over from",
  "# Levante as PLACEHOLDERS - almost certainly wrong here, fill in for real",
  "# after running the discovery commands in the README's cluster setup steps.",
  "export HPC_ACCOUNT=agrica            # 2026-09-28: CHANGED from climakid -",
  "                                      # 'sacctmgr -p show assoc where",
  "                                      # user=ponraj' does NOT list a climakid",
  "                                      # association (only agrati/agrica/epicc",
  "                                      # - ponraj's Unix GROUP membership in",
  "                                      # climakid still grants read/execute on",
  "                                      # the shared DSSAT_EXE binary below, but",
  "                                      # that is a separate thing from the",
  "                                      # SLURM billing account used for sbatch/",
  "                                      # srun - agrica chosen by explicit user",
  "                                      # request). Re-run the discovery command",
  "                                      # yourself if this project should bill",
  "                                      # to a different one of the three.",
  "export HPC_PARTITION=standard        # CONFIRMED (PIK_HPC.docx): the two CPU",
  "                                      # partitions are 'standard' (180 nodes,",
  "                                      # for normal/long jobs - this one) and",
  "                                      # 'priority' (60 nodes, 24h/5-concurrent-",
  "                                      # job fast-turnaround only - wrong fit",
  "                                      # for this multi-hour workload)",
  sprintf("export HPC_TIME=%s           # matches WALLTIME_CAP_H's target QOS",
          sprintf("%02d:00:00", WALLTIME_CAP_H)),
  "                                      # (\"short\", 24h - see the QOS comment",
  "                                      # on WALLTIME_CAP_H in 42_build_hpc_",
  "                                      # package.R). Baked into job_*.sbatch",
  "                                      # as '#SBATCH --qos=short' directly -",
  "                                      # edit that line by hand per-crop if",
  "                                      # you raise WALLTIME_CAP_H past 24h.",
  "# CONFIRMED layout: transfer/02_rsync_to_cluster.sh rsyncs this folder's",
  "# CONTENTS (trailing slash on the source) straight into dssat_wa/, flat -",
  "# it does NOT nest an hpc_pik/ subfolder inside dssat_wa/ (unlike an",
  "# earlier, incorrect assumption carried over from the Levante deployment).",
  sprintf("export PKG_ROOT=%s", PKG_ROOT_ABS),
  "export R_BIN=Rscript",
  "# CONFIRMED (PIK_HPC.docx, \"R\" section): 'module load R/4.3.2'. A bare",
  "# 'module load R' is deliberately not used because the default version for",
  "# that name could change later, silently switching R versions between your",
  "# own interactive testing and the batch jobs. This MUST be the same R",
  "# version terra gets built against below, or library(terra) can fail or",
  "# misbehave in job_rasters.sbatch even though it installed fine.",
  "export R_MODULE=R/4.3.2",
  "",
  "# terra needs GDAL/PROJ/SQLite3/GEOS at RUNTIME too, not just to install.",
  "# CONFIRMED ('module avail gdal proj sqlite geos', 2026-08-14): this",
  "# cluster HAS real modules for all four (unlike Levante, which had none at",
  "# all - everything there came from unexposed Spack packages needing manual",
  "# GDAL_HOME/PROJ_HOME-style path wiring + LD_LIBRARY_PATH surgery). Here",
  "# it's just 'module load' in job_rasters.sbatch and at terra-install time -",
  "# see the README's cluster setup steps. gdal has multiple versions",
  "# available; 3.13.0 is the cluster's own current default (module avail",
  "# marks it '(D)') - pin it explicitly anyway, same reasoning as R_MODULE",
  "# above (don't let a future new default silently change what a job gets).",
  "export GDAL_MODULE=gdal/3.13.0",
  "export PROJ_MODULE=proj/9.5.1",
  "export SQLITE_MODULE=sqlite3/3.44.2",
  "export GEOS_MODULE=geos/3.12.1",
  "# Built from source, outside the package (dssat-csm-os + dssat-csm-data) -",
  "# see the README's cluster setup steps for the full recipe (static linking",
  "# likely needs disabling in cmake/Modules/SetFortranFlags.cmake, same as on",
  "# Levante, but CONFIRM - a different cluster's toolchain may not need this;",
  "# DSSATPRO.L48/MODEL.ERR get copied from Data/ next to the binary, then",
  "# DSSATPRO.L48's internal paths get rewritten to point at this install).",
  "# Installed under /p/projects/climakid (persistent, backed-up project",
  "# storage per PIK_HPC.docx), NOT /p/tmp - CONFIRMED /p/tmp is scratch, \"NOT",
  "# backed up... subject to automatic deletion after a period of inactivity\"",
  "# (PIK_HPC.docx), so a persistent install must not live there.",
  "export DSSAT_EXE=/p/projects/climakid/dssat485/dscsm048",
  "# CONFIRMED: gcc/15.2.0 (found at /p/system/packages_rhel9/compiler/gcc/",
  "# 15.2.0/ while building DSSAT - also confirmed this cluster needs the same",
  "# static-linking workaround Levante did: 'cannot find -lm'/'-lc' errors",
  "# during CMake's compiler test until the '-static' flag is disabled in",
  "# cmake/Modules/SetFortranFlags.cmake). A dynamically-linked binary needs",
  "# this SAME module's libgfortran.so etc at RUN time too, in every job - a",
  "# batch job starts with a fresh environment, it does not inherit whatever",
  "# is loaded in your interactive shell. Without this, the first real",
  "# submission fails with \"cannot open shared object file: libgfortran.so...\",",
  "# not now while you're just building it.",
  "export DSSAT_MODULE=gcc/15.2.0",
  "# Per-run scratch: your own /p/tmp/ponraj. CONFIRMED (PIK_HPC.docx): fast",
  "# parallel filesystem, \"run jobs from /p/tmp\", auto-cleanup after a period",
  "# of inactivity - fine for per-run scratch since jobs touch it constantly",
  "# while running, same reasoning as the earlier Levante deployment.",
  "export SCRATCH_DIR=/p/tmp/ponraj/dssat_scratch",
  "# INPUTS_DIR overrides the whole inputs/ tree (default: $PKG_ROOT/inputs).",
  "# Left UNSET here deliberately: on Levante this had to be redirected to",
  "# /scratch because /home silently truncated multiple files to 0 bytes (see",
  "# hpc_common.R's comment on IN <- Sys.getenv(\"INPUTS_DIR\", ...) for the full",
  "# story). PIK_HPC.docx describes /home as merely \"limited quota\" (no",
  "# mention of silent corruption) and /p/projects as backed-up shared storage",
  "# - there is no evidence this new cluster has the same problem, so don't",
  "# assume it does. If DSSAT starts failing on a 0-byte input file here too,",
  "# uncomment this and point it at a copy under /p/tmp/ponraj/dssat_scratch/",
  "# inputs (same workaround, same NOTE about excluding inputs/ from any",
  "# scratch cleanup script, if it's ever needed):",
  "# export INPUTS_DIR=/p/tmp/ponraj/dssat_scratch/inputs",
  "# OBS_FILE selects which observed-yield file load_obs() validates against",
  "# (default: observations_dedup.csv). Set to observations_dedup_detrended.csv",
  "# (48_detrend_observations.R) so the FULL production run - not just manual",
  "# interactive tests - scores against detrended yields. Comment out to go",
  "# back to the raw (non-detrended) observations.",
  "export OBS_FILE=observations_dedup_detrended.csv",
  "# COMPARE_OBS_FILE (2026-08-14 request: \"comparison, actual yields as well",
  "# as detrended yields, two comparison metrics\"): score_iteration() ALSO",
  "# validates against this second file every run, adding a parallel set of",
  "# \"<metric>_compare\" columns (R2_compare, d_compare, RMSE_compare, PBIAS_",
  "# compare, etc.) to summary_taskNNNN_coreNN.csv - both validations from one",
  "# run, no need to calibrate twice. Defaults to observations_dedup.csv (the",
  "# raw file) automatically whenever it differs from OBS_FILE, so with the",
  "# detrended OBS_FILE above this already gives raw-vs-detrended side by side",
  "# with no further action needed - only set this explicitly to compare",
  "# against something OTHER than the raw file, or unset (empty string) to",
  "# disable the comparison entirely and go back to single-metric scoring.",
  "export COMPARE_OBS_FILE=observations_dedup.csv",
  sprintf("export CORES_PER_NODE=%d              # CONFIRMED (see CORES comment", CORES),
  "                                      # above) - pass --cores-per-node=N",
  "                                      # when rebuilding if this ever changes",
  sprintf("# 5 crop arrays sum to %d nodes (%s) - a modest starting point vs",
          sum(p$nodes), paste(sprintf("%s=%d", p$crop, p$nodes), collapse = ", ")),
  "#   the real ~140-node theoretical ceiling under \"short\" QOS's 18000-CPU-",
  "#   across-all-your-jobs limit (PIK_HPC.docx) - raise with --max-total-",
  "#   nodes=N once you've checked real cluster load ('sinfo', 'squeue') and it",
  "#   seems reasonable - the per-crop node counts and %throttles are baked",
  "#   into each job_<Crop>.sbatch, not read from here."),
  file.path(DEST, "slurm", "config.env"))

for (i in seq_len(nrow(p))) {
  crop <- p$crop[i]
  wl(c(
    "#!/bin/bash",
    sprintf("#SBATCH --job-name=dssat_%s", tolower(crop)),
    "#SBATCH --account=__ACCOUNT__",
    "#SBATCH --partition=__PARTITION__",
    sprintf("#SBATCH --qos=short                 # %dh comfortably fits short QOS's 24h limit", p$time_limit_h[i]),
    "#SBATCH --nodes=1",                          # ONE node per array TASK, always
    "#SBATCH --ntasks-per-node=1",
    sprintf("#SBATCH --cpus-per-task=%d", CORES),
    # 2026-09-30 request ("8 hours only to cassava, others 2-3 hours") -
    # baked per-crop from p$time_limit_h, NOT the shared __TIME__/HPC_TIME
    # placeholder (that stays one QOS-level value, still used by the
    # sowing-test/rasters jobs which have their own separate reasoning).
    sprintf("#SBATCH --time=%02d:00:00", p$time_limit_h[i]),
    sprintf("#SBATCH --array=1-%d%%%d", p$array_tasks[i], p$nodes[i]),
    sprintf("#SBATCH --output=%s/logs/%s_%%A_%%a.out", PKG_ROOT_ABS, crop),
    sprintf("#SBATCH --error=%s/logs/%s_%%A_%%a.err", PKG_ROOT_ABS, crop),
    "",
    "set -euo pipefail",
    # ABSOLUTE path, not "$(dirname "$0")/config.env" (2026-08-14 fix): SLURM
    # copies a submitted script into its own /var/spool/slurm/... spool
    # directory before running it, so $0 inside a batch job does NOT point
    # back to slurm/ on the shared filesystem - every job was failing on this
    # exact line, every time, "No such file or directory" for config.env.
    sprintf("source \"%s/slurm/config.env\"", PKG_ROOT_ABS),
    "module load \"$R_MODULE\"",
    "module load \"$DSSAT_MODULE\"   # dscsm048 needs its runtime libs, same as at build time",
    "cd \"$PKG_ROOT\"",
    "",
    sprintf("# %s: %d nodes dedicated to this crop, %d array tasks chaining", crop, p$nodes[i], p$array_tasks[i]),
    sprintf("# through %d rows each (%dh/task cap, ~%.1fh actually needed) - %d of them run at once.",
            p$runs_per_task[i], p$time_limit_h[i], p$actual_task_hours_est[i], p$nodes[i]),
    sprintf("$R_BIN scripts/hpc_run_iterations.R %s \\", crop),
    "    --task=$SLURM_ARRAY_TASK_ID \\",
    sprintf("    --runs-per-task=%d \\", p$runs_per_task[i]),
    sprintf("    --cores=${SLURM_CPUS_PER_TASK:-%d}", CORES)),
    file.path(DEST, "slurm", sprintf("job_%s.sbatch", crop)))
}

# step 2 of the run: one short job that ranks the finished calibration and
# writes every year as a raster per crop, reading only the already-archived
# Summary.OUT files (results/<Crop>/summary_out/) - no DSSAT re-run, so this
# is I/O + R computation only, not compute-bound like the crop arrays.
wl(c(
  "#!/bin/bash",
  "#SBATCH --job-name=dssat_rasters",
  "#SBATCH --account=__ACCOUNT__",
  "#SBATCH --partition=__PARTITION__",
  "#SBATCH --qos=short                 # 4h comfortably fits short QOS's 24h limit",
  "#SBATCH --nodes=1",
  sprintf("#SBATCH --cpus-per-task=%d", CORES),
  "#SBATCH --time=04:00:00",
  sprintf("#SBATCH --output=%s/logs/rasters_%%j.out", PKG_ROOT_ABS),
  sprintf("#SBATCH --error=%s/logs/rasters_%%j.err", PKG_ROOT_ABS),
  "",
  "set -euo pipefail",
  # ABSOLUTE path, same reasoning/fix as job_<Crop>.sbatch above - $0 does not
  # survive SLURM's spool-directory copy.
  sprintf("source \"%s/slurm/config.env\"", PKG_ROOT_ABS),
  "module load \"$R_MODULE\" \"$GDAL_MODULE\" \"$PROJ_MODULE\" \"$SQLITE_MODULE\" \"$GEOS_MODULE\"",
  "# terra (used only here, by hpc_rasterize_best.R) needs GDAL/PROJ/SQLite3/",
  "# GEOS at RUNTIME, not just to install - the module loads above cover it",
  "# (confirmed real modules exist on this cluster, unlike Levante, which",
  "# needed hand-wired GDAL_HOME/PROJ_LIB/LD_LIBRARY_PATH instead).",
  "cd \"$PKG_ROOT\"",
  "",
  "# rank the finished calibration, then rasterise the winner for every year -",
  "# reads the archived Summary.OUT that hpc_run_iterations.R already saved for",
  "# every iteration (results/<Crop>/summary_out/<run_id>/), NO DSSAT re-run,",
  "# so DSSAT_MODULE does not need to be loaded here.",
  "$R_BIN scripts/hpc_collect.R",
  "$R_BIN scripts/hpc_rasterize_best.R"),   # --vars defaults to yield only
  file.path(DEST, "slurm", "job_rasters.sbatch"))

# sowing-calendar go/no-go smoke test AS A SLURM JOB (2026-09-28 request:
# "create a slurm job, it is getting disconnected" - running
# run_sowing_test_parallel.sh directly on a login node dies the moment the
# SSH session drops; as a batch job it keeps running on its compute node
# regardless of the login session, with output landing in logs/ instead of
# a terminal that might disappear).
# 2026-09-29: the FIRST version of this job requested a full 2,359-grid
# domain per crop with a 4h limit ("Cassava's ~3.08 core-h estimate leaves
# comfortable headroom") and TIMED OUT anyway - real per-treatment overhead
# ate the margin. A follow-up used SENS_GRID_IDS to restrict every crop to
# just 9 grids instead.
# 2026-09-30 (supersedes the 9-grid workaround): Maize/Rice/PearlMillet/
# Sorghum already proved the FULL domain finishes in 20-33 min each on one
# core, so they no longer need any restriction. Cassava alone now uses
# --chunk-cores=24 (run_iteration_batch_parallel(), hpc_common.R) - its 24
# chunks run as separate concurrent DSSAT processes instead of one combined
# single-core batch, which should give a near-linear speedup since
# Cassava's bottleneck is per-treatment COMPUTE time (its ~360-day cycle),
# not per-launch startup cost. Total cores: 4 (Maize/Rice/PearlMillet/
# Sorghum, 1 each) + 24 (Cassava) = 28.
# 2026-09-30 (raised again, per user question "is 2h the maximum possible?"):
# 2h was a GUESS, not a ceiling - the actual chunk-parallel speedup is
# UNVERIFIED until this runs for real, and "short" QOS itself allows up to
# 24h (same as the production crop arrays use), so there was real unused
# headroom. Raised to 6h: a one-off test has no real cost to over-requesting
# time (worst case it finishes early), and the whole point of this run is to
# actually MEASURE Cassava's real chunk-parallel timing rather than risk
# ANOTHER timeout on the very test meant to validate the fix. Tighten this
# back down once real timing is observed.
# Does NOT need DSSAT_MODULE loaded here - run_sowing_test_parallel.sh loads
# everything itself (source slurm/config.env + module load) after this job
# cd's into PKG_ROOT, exactly as if it had been run interactively there.
wl(c(
  "#!/bin/bash",
  "#SBATCH --job-name=dssat_sowing_test",
  "#SBATCH --account=__ACCOUNT__",
  "#SBATCH --partition=__PARTITION__",
  "#SBATCH --qos=short                 # 6h comfortably fits short QOS's 24h limit",
  "#SBATCH --nodes=1",
  "#SBATCH --cpus-per-task=28          # 4 x 1 core (fast crops) + 24 cores (Cassava chunk-parallel)",
  "#SBATCH --time=06:00:00",
  sprintf("#SBATCH --output=%s/logs/sowing_test_%%j.out", PKG_ROOT_ABS),
  sprintf("#SBATCH --error=%s/logs/sowing_test_%%j.err", PKG_ROOT_ABS),
  "",
  "set -euo pipefail",
  sprintf("cd \"%s\"", PKG_ROOT_ABS),
  "",
  "# run_sowing_test_parallel.sh sources slurm/config.env and loads R_MODULE/",
  "# DSSAT_MODULE itself (same as if run interactively) - nothing else needed",
  "# here. Its own per-crop logs (logs/sowing_test_<Crop>.log) are separate",
  "# from this job's own #SBATCH --output/--error above.",
  "bash scripts/run_sowing_test_parallel.sh"),
  file.path(DEST, "slurm", "job_sowing_test.sbatch"))

wl(c(
  "#!/bin/bash",
  "# Fill in account/partition and submit job_sowing_test.sbatch - separate",
  "# from submit_all.sh since this is a one-off go/no-go check, not part of",
  "# the production chain. Usage: bash slurm/submit_sowing_test.sh",
  "set -euo pipefail",
  "cd \"$(dirname \"$0\")\"",
  "source ./config.env",
  "sed -e \"s/__ACCOUNT__/$HPC_ACCOUNT/\" -e \"s/__PARTITION__/$HPC_PARTITION/\" \\",
  "    job_sowing_test.sbatch > .job_sowing_test.tmp",
  "ID=$(sbatch --parsable .job_sowing_test.tmp); rm -f .job_sowing_test.tmp",
  "echo \"submitted job_sowing_test.sbatch as job $ID\"",
  "echo 'watch with:   squeue -u $USER'",
  "echo \"job's own stdout/stderr:  ${PKG_ROOT}/logs/sowing_test_${ID}.out / .err\"",
  "echo \"per-crop logs (once running):  ${PKG_ROOT}/logs/sowing_test_<Crop>.log\""),
  file.path(DEST, "slurm", "submit_sowing_test.sh"))
Sys.chmod(file.path(DEST, "slurm", "submit_sowing_test.sh"), "0755")

wl(c("#!/bin/bash",
  "# Submit all five crop arrays (the '5 computers') - each already has its own",
  "# dedicated node count baked in. Then the raster job, which only starts once",
  "# every crop array has finished successfully. Edit slurm/config.env first.",
  "set -euo pipefail",
  "cd \"$(dirname \"$0\")\"",
  "source ./config.env",
  "",
  "fill() {  # substitute the account/partition/time placeholders",
  "  sed -e \"s/__ACCOUNT__/$HPC_ACCOUNT/\" -e \"s/__PARTITION__/$HPC_PARTITION/\" \\",
  "      -e \"s/__TIME__/$HPC_TIME/\" \"$1\"",
  "}",
  "",
  "DEP=\"\"",
  "for f in job_[A-Z]*.sbatch; do          # the five crop arrays",
  "  fill \"$f\" > \".$f.tmp\"",
  "  ID=$(sbatch --parsable \".$f.tmp\"); rm -f \".$f.tmp\"",
  "  echo \"submitted $f as job $ID\"",
  "  DEP=\"$DEP:$ID\"",
  "done",
  "",
  "# rasters run only after every crop array has finished successfully",
  "fill job_rasters.sbatch > .job_rasters.tmp",
  "RID=$(sbatch --parsable --dependency=afterok$DEP .job_rasters.tmp)",
  "rm -f .job_rasters.tmp",
  "echo \"submitted job_rasters.sbatch as job $RID (waits for$DEP)\"",
  "echo",
  "echo 'watch with:  squeue -u $USER'"),
  file.path(DEST, "slurm", "submit_all.sh"))

wl(c("#!/bin/bash",
  "# Stage the package to the PIK cluster. Weather (1.3 GB) is sent separately",
  "# so it can resume; everything else is small. Only needed if you're pushing",
  "# from this workstation via rsync/ssh - skip entirely if you're copying",
  "# dssat_wa/ over by some other means (network share, etc).",
  "set -euo pipefail",
  sprintf("REMOTE=${1:?usage: 02_rsync_to_cluster.sh user@cluster.pik-potsdam.de:%s}", PKG_ROOT_ABS),
  "HERE=\"$(cd \"$(dirname \"$0\")/..\" && pwd)\"",
  "rsync -avh --progress --exclude 'inputs/weather' \"$HERE/\" \"$REMOTE/\"",
  "# weather: separate, resumable",
  "rsync -avh --progress --partial \"$HERE/../Weather/W5E5/\" \"$REMOTE/inputs/weather/W5E5/\"",
  "echo 'Now on the cluster: edit slurm/config.env, then bash slurm/submit_all.sh'"),
  file.path(DEST, "transfer", "02_rsync_to_cluster.sh"))

# ---- 5. README --------------------------------------------------------------
tbl <- c(sprintf("| %-11s | %5s | %6s | %9s | %5s | %8s | %11s | %13s |",
                 "crop", "coefs", "runs", "core-h", "nodes", "wall (h)",
                 "array tasks", "runs per task"),
         paste0("|", paste(rep("---", 8), collapse = "|"), "|"),
         sprintf("| %-11s | %5d | %6d | %9d | %5d | %8.1f | %11d | %13d |",
                 p$crop, p$n_coef, p$runs, p$cpu_h, p$nodes, p$est_wall_h,
                 p$array_tasks, p$runs_per_task))
wl(c(
  "# DSSAT West Africa calibration - PIK cluster package (project climakid)",
  "",
  sprintf("%d calibration simulations across 5 crops, %d grid cells, %d-%d.",
          sum(p$runs), 2359L, 1979L, 2019L),
  "",
  "## Cluster limits this plan is built around",
  "",
  "Confirmed from the PIK HPC2024 User Guide (hpc_dkrz/PIK_HPC.docx) except",
  "where marked TODO - those still need on-cluster verification (mainly your",
  "real SLURM account name and the Fortran/GDAL toolchain) before this will run.",
  "",
  sprintf("- compute node: %d cores/node (CONFIRMED - 2x64-core AMD EPYC 9554),", CORES),
  sprintf("  %dh max wall-time per array task (targets QOS \"short\", the default -", WALLTIME_CAP_H),
  "  no special access needed; PIK uses QOS tiers, not one flat cap like",
  "  Levante had - \"medium\" allows up to 7 days if bigger chunks are ever wanted)",
  sprintf("- **%d nodes assumed for this plan** - a modest starting point out of", MAX_TOTAL_NODES),
  "  courtesy to other cluster users, well under the ~140-node theoretical",
  "  ceiling under \"short\" QOS's 18000-CPU-across-your-jobs limit (also",
  "  confirmed) - raise with --max-total-nodes=N once real cluster load looks",
  "  favourable ('sinfo', 'squeue')",
  "- no node-local scratch disk on CPU nodes (CONFIRMED - only GPU nodes have",
  "  /localscratch); /p/tmp is the shared parallel filesystem, auto-cleaned",
  "  after a period of inactivity (CONFIRMED) - fine for per-run scratch since",
  "  jobs touch it constantly while running",
  "",
  "## How the work is split, in plain terms",
  "",
  "Think of the whole job as a very large pile of independent experiments. Each",
  "experiment is one row of a crop's calibration database: a specific set of",
  "genetic coefficients, a fertiliser level and a sowing date. Nothing in one",
  "experiment depends on the result of any other, which is what makes this easy",
  "to spread out.",
  "",
  "**Level 1 - one crop per dedicated group of nodes (\"5 computers\").** Five",
  "independent SLURM job arrays are submitted, one per crop, each with its own",
  "fixed node count - see the table below. Maize never waits for cassava, and",
  "if one crop's array fails the other four keep going. Node counts are NOT",
  "1-each: cassava's ~360-day cycle costs ~7x a cereal's simulation, so 1 node",
  sprintf("each would leave cassava running for ~17 days while most of the %d nodes", MAX_TOTAL_NODES),
  "this plan assumes sit unused. Instead a greedy allocator hands out the",
  "available slots one at a time to whichever crop currently has the longest",
  "projected finish time, which balances all five to within a few hours of",
  "each other - see the table.",
  "",
  sprintf("**Level 2 - inside one node, many simulations at once.** A node has %d", CORES),
  "cores, and each core is its own independent lane: it pulls the next queued",
  "iteration (one row of the calibration database), builds that iteration's",
  "inputs, runs its WHOLE 2,359-grid/41-year domain as ONE combined DSSAT batch",
  "process (not split into separate launches - this pays DSSAT's own startup",
  "cost once per iteration, not many times), scores it, deletes its own scratch",
  "directory, and immediately pulls the next iteration. A slow iteration never",
  sprintf("stalls the other %d lanes. This chains through %dh array tasks until", CORES, WALLTIME_CAP_H),
  "that crop's whole database is done.",
  "",
  "**Nothing is shared while running.** Every DSSAT process gets its own private",
  "directory holding its own FileX, cultivar file, soil and just the weather",
  "stations it needs. Two processes can never overwrite each other's files.",
  "",
  "## Work plan", "", tbl, "",
  sprintf("Total **%s runs**, %s core-hours, %d nodes (sums to the ASSUMED",
          format(sum(p$runs), big.mark = ","), format(sum(p$cpu_h), big.mark = ","), sum(p$nodes)),
  sprintf("(TODO confirm) node ceiling of %d). **~%.0f h wall clock (~%.1f days)**", MAX_TOTAL_NODES,
          max(p$est_wall_h), max(p$est_wall_h) / 24),
  sprintf("- cassava, at %.0f%% of the total core-hours, still gets the most",
          100 * p$cpu_h[p$crop == "Cassava"] / sum(p$cpu_h)),
  "nodes and is the slowest of the five to finish; that is the balance point,",
  "not a stall. If this is still too slow once the real cluster limits are",
  "confirmed, the two levers are: (a) ask PIK HPC support for a higher",
  "concurrent-job/node limit for this project, citing this workload, or (b)",
  "reduce cassava's own search space (fewer sow-offset levels in",
  "`36_build_calibration_db.R` / `45_build_full_permutation.R`) so there is",
  "less of the expensive work to begin with. Asking for more nodes than the",
  "account is actually granted would do nothing on its own - SLURM enforces",
  "whatever the real ceiling is regardless of what this plan assumes.",
  "",
  "## Step by step",
  "",
  "**On the workstation**",
  "",
  "```bash",
  "# 1. (re)build this package after any input or database change - writes to",
  "#    hpc_pik/ (a NEW folder, separate from the old hpc_dkrz/ Levante package)",
  "Rscript dssat-autocal/scripts/42_build_hpc_package.R",
  "",
  "# 2. copy it over. Only needed if pushing via rsync/ssh from here - skip if",
  "#    you're copying dssat_wa/ across some other way (as planned). CONFIRMED:",
  "#    this lands FLAT - hpc_pik/'s CONTENTS go straight into dssat_wa/, no",
  "#    nested subfolder (PKG_ROOT above already accounts for this).",
  sprintf("bash transfer/02_rsync_to_cluster.sh <user>@hpc.pik-potsdam.de:%s", PKG_ROOT_ABS),
  "```",
  "",
  "**On the cluster, once**",
  "",
  "```bash",
  "# 0. TODO CONFIRM the values marked TODO in slurm/config.env before anything",
  "#    else - none of the steps below will work with the Levante-carried-over",
  "#    placeholders still in place.",
  "sacctmgr show assoc where user=$USER      # your real SLURM account(s)",
  "                                           # (config.env's HPC_ACCOUNT=agrica",
  "                                           # is CONFIRMED for user ponraj -",
  "                                           # re-check if you ever switch users",
  "                                           # or projects again)",
  "sinfo -s                                  # confirm partition names or changes",
  "# Fortran compiler: CONFIRMED gcc/15.2.0 (found while building DSSAT below,",
  "# already set as DSSAT_MODULE in config.env) - no need to search again.",
  "# GDAL/PROJ/SQLite3/GEOS: CONFIRMED real modules exist (gdal/3.13.0,",
  "# proj/9.5.1, sqlite3/3.44.2, geos/3.12.1 - already set as GDAL_MODULE/",
  "# PROJ_MODULE/SQLITE_MODULE/GEOS_MODULE in config.env) - no manual path-",
  "# hunting needed here, unlike the earlier Levante deployment.",
  "",
  "# 3. build DSSAT COMPLETELY SEPARATELY from this package (it is not built",
  "#    into hpc_pik/ at all - DSSAT_EXE in config.env points outside it, at",
  "#    /p/projects/climakid/dssat485/dscsm048). Everything lives directly",
  "#    under that dir; only the disposable build/ scratch dir is a subfolder.",
  "#    Built under /p/projects (persistent, backed up), NOT /p/tmp (scratch,",
  "#    auto-purged) - see the DSSAT_EXE comment in config.env.",
  "mkdir -p /p/projects/climakid/dssat485 && cd /p/projects/climakid/dssat485",
  "git clone https://github.com/DSSAT/dssat-csm-os.git .",
  "git clone https://github.com/DSSAT/dssat-csm-data.git /p/tmp/ponraj/dssat-csm-data",
  "cp -r /p/tmp/ponraj/dssat-csm-data/* Data/ && rm -rf /p/tmp/ponraj/dssat-csm-data",
  "",
  "# CONFIRMED: this cluster's toolchain needs the same fix Levante did - the",
  "# CMake compiler test fails to link with '-static' ('cannot find -lm'/",
  "# '-lc' - no static libc/libm on this system either). Disable it:",
  "grep -n '\\-static' cmake/Modules/SetFortranFlags.cmake   # find the real line number here, it shifts between versions",
  "sed -i '<LINE>s/^/#/' cmake/Modules/SetFortranFlags.cmake   # replace <LINE> with the number from grep above",
  "rm -rf build   # if you already tried building once - CMake caches the failed compiler-test result",
  "",
  "module load cmake gcc/15.2.0   # CONFIRMED module name",
  "mkdir build && cd build",
  "cmake .. -DCMAKE_INSTALL_PREFIX=/p/projects/climakid/dssat485 -DCMAKE_Fortran_COMPILER=$(which gfortran) -DCMAKE_BUILD_TYPE=RELEASE",
  "make -j4",
  "cp bin/dscsm048 /p/projects/climakid/dssat485/",
  "cp -r /p/projects/climakid/dssat485/Data/* /p/projects/climakid/dssat485/   # flatten",
  "                                               # - DSSATPRO.L48 was generated assuming this layout",
  "",
  "# DSSATPRO.L48 needs its paths pointed at this install, and DSSAT looks for",
  "# it (and MODEL.ERR) in the SAME directory as the executable, not the cwd:",
  "sed -i \"s#/usr/local#/p/projects/climakid/dssat485#g\" /p/projects/climakid/dssat485/DSSATPRO.L48",
  "",
  "# test: run a sample experiment, confirm a real Summary.OUT comes out",
  "cd /p/projects/climakid/dssat485/Maize && ../dscsm048 A UFGA8201.MZX && tail -5 Summary.OUT",
  "",
  "# 4. R module is already confirmed (R/4.3.2, PIK_HPC.docx) and set in",
  "#    config.env - just verify it loads and matches what's baked in:",
  "module load R/4.3.2",
  "R --version",
  "",
  "# 5. R packages - install to a personal library, the system one is read-only.",
  "#    terra needs GDAL/PROJ/SQLite3/GEOS - CONFIRMED real modules exist here",
  "#    (unlike Levante, which needed hand-wired GDAL_HOME/PROJ_LIB paths and",
  "#    LD_LIBRARY_PATH surgery). Just load them; terra's own configure script",
  "#    auto-detects gdal-config/geos-config/proj via PATH/PKG_CONFIG_PATH once",
  "#    the modules are loaded - no manual --with-gdal-config= etc needed.",
  "module load \"$GDAL_MODULE\" \"$PROJ_MODULE\" \"$SQLITE_MODULE\" \"$GEOS_MODULE\"",
  "mkdir -p ~/R/library",
  "echo 'R_LIBS_USER=~/R/library' >> ~/.Renviron",
  "Rscript -e 'install.packages(\"remotes\", repos=\"https://cloud.r-project.org\", lib=\"~/R/library\")'",
  "Rscript -e 'remotes::install_version(\"terra\", repos=\"https://cloud.r-project.org\", lib=\"~/R/library\")'",
  "#   if auto-detection somehow fails, fall back to explicit configure.args",
  "#   pointing at 'which gdal-config'/'which geos-config' (find them after",
  "#   the module load above), same idea as Levante's install needed throughout.",
  "#   only needed for the raster step; 'parallel' (used by the calibration",
  "#   itself) is base R and needs none of this",
  "",
  "# 6. tell the scripts your real account (the only remaining TODO)",
  "vi slurm/config.env      # HPC_ACCOUNT - everything else is confirmed and filled in",
  "",
  "# 7. SMOKE TEST FIRST - a few iterations, one crop, before burning real",
  "#    allocation. Each core runs ONE iteration alone (~20-30 min for maize -",
  "#    do not expect this to finish in a minute); --cores=N tests N iterations",
  "#    running truly in parallel, more than N is pointless here since there is",
  "#    nothing extra for the spare cores to do. PIK's docs demonstrate",
  "#    'srun --pty bash' for interactive sessions (not 'salloc') - following",
  "#    that convention here:",
  "srun --account=$HPC_ACCOUNT --partition=$HPC_PARTITION --qos=short --time=01:00:00 --cpus-per-task=3 --pty bash",
  "module load \"$R_MODULE\" \"$DSSAT_MODULE\"   # do not rely on them carrying over from your login shell",
  "Rscript scripts/hpc_run_iterations.R Maize --rows=1:3 --cores=3",
  "#   expect one line per iteration with d=, RMSE=, PBIAS= and result files in",
  "#   results/Maize/: summary_task0001_coreNN.csv (appended, one row/iteration)",
  "#   plus grid/, subnational/, national/, summary_out/ (one file PER",
  "#   ITERATION in each, named by run_id - see 'Where the output goes' below).",
  "#   If this works, everything works.",
  "```",
  "",
  "**The production run**",
  "",
  "```bash",
  "# 8. submit everything. The five crop arrays go first; the raster job is",
  "#    submitted with a dependency so it starts only after all five succeed.",
  "bash slurm/submit_all.sh",
  "",
  "# 9. watch",
  "squeue -u $USER",
  "tail -f logs/Cassava_*.out     # the slowest crop - the one worth watching",
  "seff <jobid>                   # after a task finishes, check CPU/memory efficiency (PIK_HPC.docx best practice)",
  "",
  "# 10. if a single array task fails or hits the wall/QOS limit, resubmit just it:",
  "sbatch --array=7 slurm/job_Maize.sbatch",
  "```",
  "",
  "**Results**",
  "",
  "```bash",
  "# 11. rank the calibration (also run automatically by job_rasters). Only",
  "#     runs with >15 matched observation years AND a biophysically plausible",
  "#     anthesis-to-maturity duration for that crop (see PHENOLOGY_RANGES in",
  "#     hpc_collect.R) are eligible to win - see the eligibility line it prints",
  "#     per crop before the ranked table.",
  "Rscript scripts/hpc_collect.R                # all crops, objective = d",
  "Rscript scripts/hpc_collect.R Maize RMSE     # one crop, different objective",
  "",
  "# 12. yield rasters for every year, from the winning parameter set",
  "Rscript scripts/hpc_rasterize_best.R",
  "```",
  "",
  "## Where the output goes",
  "",
  "```",
  "results/<Crop>/summary_taskNNNN_coreNN.csv   one row per calibration run,",
  "                                       whole domain, APPENDED per worker (not",
  "                                       one file per iteration - this is the",
  "                                       small table hpc_collect.R scans to",
  "                                       rank every iteration): coefficients",
  "                                       tried + n_grids, n_obs, n_years",
  "                                       (distinct calendar years matched, out",
  "                                       of 41), year_min/max, sim_mean/min/",
  "                                       max, obs_mean/min/max (all kg/ha), R2,",
  "                                       r, d, MAE, RMSE, nRMSE, NSE, PBIAS +",
  "                                       mean phenology (EDAP/ADAP/MDAP/EM2MAT)",
  "",
  "results/<Crop>/grid/<run_id>.csv       the same metrics PER GRID CELL for",
  "                                       that one iteration, plus lon/lat/",
  "                                       region/country. sim/obs mean/min/max",
  "                                       are TEMPORAL - across that one cell's",
  "                                       matched years, with sentinel (0/-99/",
  "                                       -999) and per-grid statistical (IQR)",
  "                                       outliers already removed from BOTH",
  "                                       the observed and simulated yield",
  "                                       before aggregating (flag_outliers(),",
  "                                       hpc_common.R). One file per",
  "                                       ITERATION, not appended - kept until",
  "                                       the best run is picked, then cleaned",
  "                                       up by hand.",
  "results/<Crop>/subnational/<run_id>.csv   the same metrics per admin-1",
  "                                       region, for that one iteration.",
  "                                       sim/obs mean/min/max are SPATIO-",
  "                                       TEMPORAL - pooled across every",
  "                                       (already outlier-cleaned) grid AND",
  "                                       every matched year in that region;",
  "                                       min/max are the single lowest- and",
  "                                       highest-yielding grid-year in the",
  "                                       pool, not an average of per-grid",
  "                                       extremes. One file per iteration.",
  "results/<Crop>/national/<run_id>.csv   the same metrics per country",
  "                                       (spatio-temporal, as above). One",
  "                                       file per iteration.",
  "results/<Crop>/summary_out/<run_id>/Summary.OUT   the raw DSSAT output for",
  "                                       that iteration (all 2,359 grids x 41",
  "                                       years, untouched - sowing/harvest",
  "                                       dates and everything else DSSAT",
  "                                       reported), archived before the",
  "                                       iteration's scratch directory is",
  "                                       deleted. This is what",
  "                                       hpc_rasterize_best.R reads later for",
  "                                       the winning run - no DSSAT re-run.",
  "results/<Crop>/obs_outliers.csv        observation rows dropped as outliers",
  "                                       (sentinel or statistical) before any",
  "                                       iteration is scored, written once",
  "                                       when this crop's observations load",
  "",
  "results/<Crop>_ranked.csv              ELIGIBLE tasks merged, best row first -",
  "                                       the single DOMAIN-WIDE winner (simple",
  "                                       report only - rasters use the per-grid",
  "                                       winners below, not this row)",
  "results/<Crop>_metrics_grid.csv        every iteration's grid/ files merged",
  "                                       (ALL iterations, not just eligible ones)",
  "results/<Crop>_metrics_subnational.csv every iteration's subnational/ files merged",
  "results/<Crop>_metrics_national.csv    every iteration's national/ files merged",
  "results/<Crop>_best_per_grid.csv       written by hpc_rasterize_best.R: one row",
  "                                       per grid, which ELIGIBLE run won it and",
  "                                       its metrics (composite_score ranked only",
  "                                       against the other eligible runs covering",
  "                                       that same grid, not the whole domain)",
  "results/_best_per_crop.csv             the domain-wide winning row for each of",
  "                                       the 5 crops (from <Crop>_ranked.csv)",
  "",
  "results/rasters/<Crop>/",
  "   <Crop>_yield_1979.tif ... _2019.tif   one GeoTIFF per year (real per-year",
  "                                         data, mosaicked from each grid's own",
  "                                         best-scoring eligible run's archived",
  "                                         Summary.OUT - see <Crop>_best_per_grid.csv)",
  "   <Crop>_yield_1979-2019.tif            all years as one multi-layer stack",
  "   <Crop>_yield_mean.tif                 long-term mean",
  "   <Crop>_MDAP_<year>.tif                phenology per year, only if you pass",
  "                                         --vars= explicitly (default is yield only)",
  "   <Crop>_grid_year.csv                  the tidy grid x year table behind them,",
  "                                         with best_run_id showing which run each",
  "                                         grid's rows came from",
  "   <Crop>_region_year.csv / _region_summary.csv     subnational validation",
  "   <Crop>_country_year.csv / _country_summary.csv   national validation",
  "```",
  "",
  "All rasters are 0.5 degrees, EPSG:4326, LZW-compressed, NA = -9999. Cereal",
  "yields are HWAM (kg dry matter/ha); cassava is HWAHF (kg **fresh** weight/ha,",
  "~4.5x the dry figure) - the two are not directly comparable.",
  "",
  "**Why the calibration itself does not store every year, and why rasters are a",
  "mosaic, not one run.** Keeping all grid-years for all runs would be 2,359",
  "cells x 41 years x ~50,000 runs, roughly 4.8 billion values, so the",
  "calibration keeps only aggregate metrics per run - but it DOES archive each",
  "iteration's full raw Summary.OUT (2,359 x 41 values, ~68 MB) under",
  "results/<Crop>/summary_out/<run_id>/. hpc_rasterize_best.R reads those",
  "archives directly - no DSSAT re-run - and, because a single global",
  "parameter set does not fit every grid equally well, picks the best-scoring",
  "ELIGIBLE run PER GRID (see hpc_ranking.R) rather than one winner for the",
  "whole domain, then mosaics each grid's own best run into the final rasters.",
  "Pass --run-id=XXX instead to rasterise one specific run across the whole",
  "domain (e.g. for spot-checking a candidate).",
  "",
  "## Layout",
  "",
  "```",
  "calibration_db/  one CSV per crop + _work_plan.csv",
  "inputs/          project/ soil/ sowing/ obs/ lookup/ genotype/ templates/ weather/",
  "R/               the autocal library (sourced by the workers)",
  "scripts/         hpc_common.R        shared: build + run one simulation",
  "                 hpc_ranking.R         shared: composite score + eligibility gate",
  "                 hpc_run_iterations.R  array worker (the calibration)",
  "                 hpc_collect.R         merge + rank the finished tasks",
  "                 hpc_rasterize_best.R  mosaic each grid's best archived run,",
  "                                       write yearly rasters (no DSSAT re-run)",
  "                 hpc_export_yields_xlsx.R  spot-check a few rows as .xlsx",
  "slurm/           config.env, job_<Crop>.sbatch x5 (each with its own node",
  "                 count and %throttle baked in), job_rasters.sbatch, submit_all.sh",
  "results/         see above",
  "scratch/         per-task working directories, deleted as soon as a run is scored",
  "                 (points at SCRATCH_DIR - the shared /p/tmp parallel",
  "                 filesystem, see config.env - CPU nodes have no local disk,",
  "                 per PIK_HPC.docx; only GPU nodes have /localscratch)",
  "logs/            SLURM stdout/stderr",
  "```",
  "",
  "Each array task writes only its own files, so a task that hits the wall limit",
  "or fails can be resubmitted alone without disturbing the rest;",
  "`hpc_collect.R` merges whatever is present.",
  "",
  "Weather (1.3 GB) is not copied into the package by default; the rsync script",
  "sends it separately and resumably. Pass `--with-weather` to the builder to",
  "embed it instead.",
  "",
  "Note: `RICER048.ECO` does not exist - CERES-Rice ships without an ecotype",
  "file. This is expected, not a staging error."),
  file.path(DEST, "README.md"))

cat(sprintf("=== HPC package (5 crop arrays, node counts balanced within an assumed %d-node ceiling - TODO CONFIRM) ===\n", MAX_TOTAL_NODES))
print(p[, c("crop", "n_coef", "runs", "cpu_h", "nodes", "est_wall_h", "array_tasks", "runs_per_task",
           "time_limit_h", "actual_task_hours_est")],
      row.names = FALSE)
cat(sprintf("\ntotal: %d runs | %d core-hours | %d nodes | ~%.0f h wall (~%.1f days, cassava is the tail)\n",
            sum(p$runs), sum(p$cpu_h), sum(p$nodes), max(p$est_wall_h), max(p$est_wall_h) / 24))
cat(sprintf("per-crop task-hours TARGETS: Cassava %gh, others %gh (--task-hours-cassava/--task-hours-default to change; %.0f%% safety margin applied) - see time_limit_h above for the actual --time= baked into each sbatch\n",
            TASK_HOURS_CASSAVA, TASK_HOURS_DEFAULT, (TASK_SAFETY_MARGIN - 1) * 100))
cat("->", DEST, "\n")
