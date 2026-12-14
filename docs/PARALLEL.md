# How the work is run in parallel

Created by Ponraj. Version of 2026-10-29.

Every simulation in this pipeline is independent of every other: one calibration run (a set of coefficients, a
fertiliser level and a sowing offset) on one crop, or one province in one climate realization. The pipeline uses that
at three levels.

```
 Level 1  SLURM job array        one array per crop (calibration) or per run (scenarios)
   Level 2  one array task = one node (100 cores)
     Level 3  one core = one calibration run (or one province) at a time, its own DSSAT process(es) and its own folder
```

## Level 1: job arrays

**Calibration.** `slurm/submit_all.sh` submits one array per crop. Each crop has its own node budget, sized by
`scripts/42_build_hpc_package.R` so that all five crops finish at about the same time (cassava, with its year-long
season, costs about seven times a cereal):

| Crop | Nodes at once | Array tasks | Calibration runs per task | Time limit per task |
|---|---|---|---|---|
| Maize | 5 | 25 | 391 | 4 h |
| Rice | 5 | 23 | 392 | 4 h |
| Pearl millet | 6 | 30 | 394 | 4 h |
| Sorghum | 4 | 19 | 382 | 4 h |
| Cassava | 80 | 166 | 100 | 7 h |

The `%N` in `#SBATCH --array=1-166%80` is the number of tasks allowed to run at the same time. Change the total with
`Rscript scripts/42_build_hpc_package.R --max-total-nodes=<N> --cores-per-node=<cores>` and copy the new
`slurm/job_<Crop>.sbatch` files.

**Scenarios.** `slurm/submit_scenarios.sh` (called by `submit_miroc_all.sh`, `submit_co2_sensitivity.sh`,
`submit_adaptation.sh`, `submit_sowing_shift.sh`) writes a task list, one line per (scenario, realization, crop), and
submits ONE array over it. A full run is 505 tasks; `--max-parallel=30` (default 20 to 30) caps how many run at once.
A raster job follows with `--dependency`, so it starts when the simulations have ended.

## Level 2: one node per task

Each array task asks for one node: `--nodes=1 --ntasks=1 --cpus-per-task=100`. The worker
`scripts/hpc_run_iterations.R` starts one R process per core (`--cores=N`, base R `parallel`) and hands out the rows of
the calibration database (or the provinces of the final-run database) one at a time. A core that finishes takes the
next row, so a slow row never holds up the others.

## Level 3: one DSSAT process per row

For each row the worker:

1. creates a private folder under `SCRATCH_DIR` (`$SCRATCH_DIR/...`) with the FileX, the cultivar file,
   the soil file and links to just the weather files it needs;
2. runs DSSAT in batch mode over its cells, 99 cells per DSSAT process (`CHUNK_GRIDS`); `CHUNK_GRIDS=1` gives every cell
   its own process, which the cassava repair uses so one crashing cell cannot take others with it;
3. reads `Summary.OUT`, scores the run against the observations (calibration) or writes the yields (scenarios);
4. deletes its folder.

Nothing is shared between processes while they run, so no two runs can overwrite each other's files.

## Choosing the parallel settings yourself (2026-12-14)

The three levels above have four numbers you can set: **runs per task** (level 3 work of one task), **cores per task**
(runs side by side in one task), **tasks at once** (the `%N` throttle of the array) and **time per task**. The menu
(`slurm/menu.sh`) asks for them through one function, `plan_parallel`, in every step that submits jobs:

| Step | What one task does | Asked |
|---|---|---|
| 1 input generation (the generated `run_<Crop>.sbatch`) | runs per task run folders | all four |
| 3 calibration | runs per task rows of the calibration database | all four |
| 5 final run | one crop (all its provinces) | cores, time, tasks at once |
| 6 MIROC6 scenarios | one realization x scenario x crop | cores, time, tasks at once (at most 30 on /p/tmp) |
| 6 other scenarios | as the scenario script sets it | cores, time, tasks at once |

The menu shows its suggestion and keeps it on `y`; on `n` it asks each value again and checks it. Defaults for every
step can be set once in the site file: `PAR_CORES`, `PAR_AT_ONCE`, `PAR_TASK_HOURS` (empty = worked out per step). Without
the menu: `bash slurm/generate_inputs.sh --cores= --runs-per-task= --at-once= --time=`, and for the final run and the
scenarios `JOB_CPUS=<cores> JOB_TIME=<HH:MM:SS> JOB_AT_ONCE=<n> bash slurm/submit_final_run.sh ...` (also
`submit_miroc_all.sh`, `submit_scenarios.sh` and the scenario scripts that call it).

## Settings passed as environment variables

| Variable | Effect |
|---|---|
| `SIM_ONLY=1` | Scenario mode: simulate and write yields, no scoring |
| `RESULTS_DIR`, `SCRATCH_DIR` | Where results and temporary folders go |
| `WEATHER_DIR`, `WEATHER_SUFFIX`, `SIM_Y0`, `SIM_Y1` | Weather tree and simulated years |
| `CHUNK_GRIDS` | Cells per DSSAT process (default 99) |
| `CO2_OPT`, `CO2_PPM` | CO2 from the weather files (`W`), DSSAT default 380 ppm (`D`), or a fixed value |
| `ADAPT_IRR`, `ADAPT_N`, `ADAPT_RICE_SUPP_MM` | Adaptation irrigation, nitrogen level (L1, L2, L3), rice supplement |
| `SOW_SHIFT` | Days added to the calibrated sowing date |
| `KEEP_SUMMARY_OUT` | Keep DSSAT's Summary.OUT files (debugging) |

The submit scripts set these; you do not normally set them by hand.

## Limits to respect

- **Wall time.** QOS `short` allows 24 h per task. Calibration tasks are sized to finish well inside it; a task that is
  stopped loses only the row in progress, and resubmitting skips finished rows and tables.
- **File count.** Each running task holds a scratch folder with many small DSSAT files. With about 120 tasks running
  at once, the per-user file-count limit on `/p/tmp` was reached and new tasks failed within seconds with exit code
  `0:53` and no log file. Run at most two scenario runs at the same time, empty `$SCRATCH_DIR/*` when no
  job runs, and check usage with `du -s --inodes $WORK_BASE/* | sort -n`.
- **Concurrent runs.** Scratch folder names include the results folder, scenario, realization and crop, so different
  runs can run side by side. Submit scripts share a temporary sbatch file while submitting: submit one run after
  another, not from two terminals at once.
- **Login node.** Use it only for light work: submitting, the loops that wait for jobs (`run_lit_rounds.sh`, inside
  `tmux`), and reading tables. Simulations always go to compute nodes.

## Running on a laptop

The same worker runs anywhere R and DSSAT run:

```bash
Rscript scripts/hpc_run_iterations.R Maize --rows=1:4 --cores=4
```

This is useful for testing a province or a few rows; the full calibration (tens of thousands of runs over about 2,000
cells and 39 years each) needs the cluster.
