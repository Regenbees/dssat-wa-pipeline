# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/01_run_baseline.R
# =============================================================================
# Run the model ONCE with the current (unedited) cultivar/soil files and report
# how well it already matches the observations. Use this to sanity-check paths,
# treatments and the observation join before launching a full calibration.
#
#   Rscript scripts/01_run_baseline.R [config/config.yaml]

args <- commandArgs(trailingOnly = TRUE)
config_path <- if (length(args) >= 1) args[1] else "config/config.yaml"

# Resolve project root so the script works from any working directory.
this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))

source(file.path(root, "R", "pipeline.R"))
load_autocal(file.path(root, "R"))

cfg <- load_config(config_path)

stage_static_inputs(cfg)
file.copy(cfg$cultivar_file,
          file.path(cfg$work_dir, basename(cfg$cultivar_file)), overwrite = TRUE)
if (!is.null(cfg$soil_file))
  file.copy(cfg$soil_file, file.path(cfg$work_dir, "SOIL.SOL"), overwrite = TRUE)

run_dssat(cfg)
sim <- read_summary(cfg$work_dir)
obs <- load_observations(cfg$observations)

cat("\n=== Baseline fit ===\n")
for (t in cfg$targets) {
  a <- align_target(sim, obs, cfg$sim_key, cfg$obs_key, t$sim, t$obs)
  mt <- compute_all_metrics(a$sim, a$obs)
  cat(sprintf("\n%s vs %s  (n=%d)\n", t$sim, t$obs, a$n))
  for (mn in names(mt))
    cat(sprintf("  %-8s %s\n", mn, format(mt[[mn]], digits = 5)))
}
cat("\nWorking directory:", cfg$work_dir, "\n")
