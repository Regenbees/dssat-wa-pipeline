# Changelog

Created by Ponraj. The comments inside the scripts still carry the dated notes of how each step came about; this file is the
short version, newest first.

## 2026-12-15 (2): menu in the order of the work; final run with MIROC6

- Menu **0) study area and crops**: countries and crops together (`runs/study_area.txt`, line 4 the crops); every
  later step uses them without asking again.
- Menu **1) calibration** (was 3, and absorbs input generation): the rows of each crop's calibration table, then the
  input files of those rows for the cells of the study area (`<results folder>/inputs/`), then the simulations, on the
  study area only (`SENS_GRID_IDS` from `<results folder>/AREA_CELLS.txt`; cost and time scale with the cells).
- Menu **2) best calibration** (was 4).
- Menu **3) final run** (was 5): on every cell of the study area, cells of provinces without a set taking the nearest
  province's set; input files, simulations, validation and rasters for W5E5, and in the same go MIROC6 historical and
  hist-nat (realizations asked, from r1) with cleaning and rasters. New `submit_final_run.sh --countries= --inputs
  --miroc=N [--miroc-out=]`; the study-area run database is `calibration_db/<Crop>_final_run_db_area.csv`
  (`96_generate_inputs.R --write-db`), used by the final run and MIROC6 jobs through `FINAL_DB_TAG=area`.
- Menu 4 other scenarios (MIROC6 moved to 3), 5 status, 6 results, **7 smoke test** (optional, was 2), 8 check site.
- `96_generate_inputs.R`: `--write-cells=` and `--write-db=`.
- **Automatic sowing** in steps 1 and 3 (menu default `SOWING=auto`): maize, sorghum, pearl millet and rainfed rice with
  their calibrated per-cell setting (`calibration_db/autoplant/<Crop>_autosow_calib_cells.csv`, `PLANT=F`, start 50 days
  before the window); cassava and irrigated rice keep fixed dates. New `--sowing=auto|fixed` in `generate_inputs.sh`
  and `submit_final_run.sh` (default fixed); `SOWING=fixed` in the site file restores fixed dates in the menu.

## 2026-12-15: study area as menu step 0, simpler step 1, fresh installation

- Menu **0) study area**: choose your countries once (numbered list, several at a time); kept in
  `runs/study_area.txt`, shown at the top of the menu and used by step 1.
- Step 1 asks less: which parameters (the best parameters, or sets of the calibration table by row), the crops and
  the output folder. W5E5 always (MIROC6 belongs to the final run and the scenarios); the cells of provinces without a
  calibrated set always take the nearest province's set (`--fill=none` remains on the command line).
- New `tools/fresh_install.sh`: deletes the clone, the package and the scratch folder of one site file (asks you to
  type DELETE; keeps the site files and the weather; results only with `--delete-results`), clones the code from
  GitHub again, downloads the container or compiles it from source (`--container=build`, new
  `container/dssat_wa_source.def`), and builds and checks the package.
- User manual v8.

## 2026-12-14 (2): study area by country, all cells

- Input generation (menu step 1) asks for the **study area**: it lists the 16 countries of the grid, numbered, with their
  cells (`bash slurm/generate_inputs.sh --list-countries`), and takes one or several numbers (`2 6 13`) or `all`
  (`--countries=2,6,13`, names work too). Each run keeps only its cells in those countries; runs without any are left out.
- **All 2,359 cells** with the final coefficients: cells of provinces without a calibrated set take the set of the
  nearest covered cell (`--fill=nearest`, the default; same rule as `hpc/autoplant_validation_build.R`). `--fill=none`
  keeps each province on its own cells. New `<out>/<Crop>_INPUT_CELLS.csv` (cell, country, province, run, filled);
  `<Crop>_INPUT_INDEX.csv` gains countries, cells and cells_filled; every run folder has `CELLS.txt`, checked when an
  output folder is continued, so a folder written for another study area is never mixed.
- User manual v7.

## 2026-12-14: input generation, parallel settings in every step

- Menu step 1 is new: **input generation**. It writes every DSSAT input file of a set of runs, one folder per run that
  DSSAT can run as it is (FileX, `.CUL`, `WA.SOL`, weather links, `DSSATPRO`, `MODEL.ERR`, `DSSBatch.v48` with every
  treatment), and the batch files that run them (`run_<Crop>.sbatch` per crop, `submit_all.sh`, `run_local.sh`,
  `run_one.sh`). Nothing is simulated. Final coefficients or calibration rows; W5E5 or one MIROC6 realization; fixed
  sowing. Written here or in a SLURM job (`--submit`). New `slurm/generate_inputs.sh` and `scripts/96_generate_inputs.R`;
  `hpc_common.R` has `stage_iteration()` (what a run writes before DSSAT starts), now also used by the runs themselves.
- The other menu steps move up by one: 2 smoke test, 3 calibration, 4 best calibration, 5 final run, 6 scenarios,
  7 status, 8 results, 9 check the site file.
- Parallel settings in every step through one function (`plan_parallel` in `slurm/menu.sh`): before each submit the
  menu shows runs per task, cores per task, tasks at once and time per task, and each can be changed (checked). New
  optional site-file defaults `PAR_CORES`, `PAR_AT_ONCE`, `PAR_TASK_HOURS` (checked by `check_site.sh`).
  `submit_final_run.sh` and `submit_scenarios.sh` take `JOB_CPUS`, `JOB_TIME`, `JOB_AT_ONCE` from the environment.
- User manual v6.

## 2026-12-06: scenarios from the menu, raster locations

- `setup_cluster.sh` asks for the two MIROC6 weather sets separately: the historical folder and the hist-nat folder
  (`--hist=`, `--histnat=`; each with one subfolder per realization holding its *.WTH files), checks both, writes
  MIROC_HIST_DIR and MIROC_HISTNAT_DIR, and links them into `<package>/inputs/weather/MIROC6/` as MIROC_SRC. A folder
  that holds both (`--miroc=`) still works. Both are bound into the container; `check_site.sh` counts their
  realizations. User manual v3.
- Menu 5 (scenarios): checks MIROC_SRC first and says how to set it; the number of realizations must be one whole
  number from 1 to 50 (an answer like "1-50" gave a negative number of parallel tasks), tasks at once 1 or more, and a
  valid results folder name; nothing is submitted when the dry run or the check fails.
- Every step prints where it writes its rasters (step 3 `<calibration folder>/rasters/<Crop>/`, step 4
  `results_finalrun/rasters_final/<Crop>/`, scenarios `<results folder>/rasters/`); menu 7 has "where the rasters are",
  which lists every raster folder with its number of GeoTIFFs.
- `setup_cluster.sh`: optional MIROC6 weather folder (question, or `--miroc=<folder>`), written as MIROC_SRC; an empty
  WORK_BASE is set to `<package>/work` (the scenario weather links go there).
- User manual v2 (`docs/manual/DSSAT_WA_User_Manual_v2.tex` and PDF): MIROC6 question, climate scenarios, a table of
  where each step writes its rasters.

## 2026-12-04: set up directly on the cluster

- `setup_cluster.sh` marks the required answers and asks again while one is empty; the site file name has no
  suggestion. After writing the site file it asks SLURM whether it would accept a job with the account, partition, QOS
  and wall time (`sbatch --test-only`, nothing is submitted) and asks these again until it does (an empty QOS on PIK gave
  "Invalid qos specification" at the first calibration). `check_site.sh` runs the same test.
- New user manual in LaTeX: `docs/manual/DSSAT_WA_User_Manual_v1.tex` (and its PDF): how to start working on a cluster,
  the four steps, the site file, adding a new crop, troubleshooting.

- `setup_cluster.sh` explains above each question what the folder or value is for, asks again when the site file to
  copy does not exist, and at the end prints the site file with how to edit it (offers to open it in `$EDITOR`/vi).
- `hpc/sites/pik_hpc2024.env` has no personal folders: they use `$USER`, and the weather folder is asked at setup.

- The input data is now in git: `inputs/` (soils, genotype files, templates, lookups, sowing tables, observations),
  `shp/` and the project's run databases in `calibration_db/`. A clone builds a complete package without `--data-from`.
- The W5E5 weather is not in git (1.3 GB, sent separately). `setup_cluster.sh` asks for its folder on the cluster
  (`--weather=<folder>`), checks that it holds `*.WTH` files, writes it to the site file as `W5E5_DIR`, and the package
  links `inputs/weather/W5E5` to it. The folder is bound into the container; `check_site.sh` counts its files.

- New `tools/setup_cluster.sh`: from a git clone on the cluster's login node it writes the site file (`--like=<site>`
  copies an existing one and changes only the folders and the container), pulls the container, builds the package (R
  inside the container) and checks the site. `--code-only` takes new code from `git pull` into an existing package.
  Run without options in a terminal, it asks each user for their own values (site file name, package and scratch folders,
  container file, apptainer module, weather folder; on another cluster also account, partition, QOS, cores), each with a
  suggestion found on the cluster, and asks before doing anything.
- `scripts/42_build_hpc_package.R --data-from=<folder>`: the input data from a folder laid out like a package (inputs/,
  shp/, the project's run databases) instead of the laptop project folders; the calibration databases come from the
  repository. `--code-only` refreshes only the code. A package that holds results is never built over.

## 2026-12-03: menu in four connected steps

- `hpc/menu.sh`: 1 smoke test, 2 calibration, 3 best calibration, 4 final run with validation and rasters (the quick test
  is now step 2 with rows such as `1:50`). The calibration step shows what each database holds and uses
  `calibration_db/<Crop>_calibration_db.csv` as it is.
- A board above the choices with each crop's state and next step, read from the files the steps leave; also written to
  `runs/STATUS.txt`. `runs/pipeline_log.csv` records every step started and every calibration task and best calibration
  that ends.
- Nothing is repeated: `hpc_run_iterations.R --skip-done` leaves out runs that already have a result; step 1 skips crops
  that passed, step 3 crops with no new runs, step 4 crops already run with the same table.
- New `hpc/hpc_finalize_best.R`: the best run per province of a calibration, with its coefficients, as the table the
  final run reads (`calibration_db/<Crop>_<table>_best_per_region.csv`). Step 3 runs `hpc_collect.R`,
  `hpc_rasterize_best.R --by=grid` and this script in one job, which step 2 can chain after the calibration.
- Fixed: the menu said finished runs are skipped when submitted again (they were not; now they are); the menu looped when
  its input ended (Ctrl-D).
- `hpc/smoke_compare.R --crops`: the smoke test compares only the crops it simulated. Percentage progress while
  following a job.
- Later the same day: each step starts only when the one before is complete (step 3 after every run of step 2 has a
  result, also checked inside the chained job; step 4 after a current table of step 3, never while step 3 runs). Results
  folders must be inside the package.

## 2026-12-02: interactive menu
- `slurm/menu.sh`: one menu for the reproduction check, quick test, calibration (crops, table, results folder, rows,
  processors with a suggestion), final run and validation, scenarios, job status and results; `--dry-run`; a record of every
  command in `runs/`.
- `submit_final_run.sh --keep-db`: simulate the run databases already in `calibration_db/` without rebuilding them.

## 2026-12-02: container and machines without SLURM
- `container/Dockerfile`: DSSAT 4.8 from source at the version of `config/dssat_version.env`, R 4.3.2 with a frozen CRAN, all
  R packages; Apptainer recipe `container/dssat_wa.def`; `container/build.sh`. GitHub Actions (`.github/workflows/container.yml`)
  builds, tests (DSSAT example, R packages) and publishes it to ghcr.io.
- Site file: `CONTAINER`, `CONTAINER_RUNTIME` (apptainer, singularity, docker, podman): `slurm/container_bin/Rscript` and `R` run
  every R call of the pipeline inside the image with the pipeline folders mounted; modules are then not needed.
- `SCHEDULER=local`: `slurm/local_slurm/` stands in for sbatch, squeue, sacct, sinfo, srun, scancel on any Linux machine; arrays
  run side by side on its cores, dependent jobs in order. `docs/CONTAINER.md`.

## 2026-12-02: runs on any SLURM cluster
- One site file per cluster (`hpc/config.env`, made from `hpc/sites/TEMPLATE.env` by `tools/configure.sh`); `hpc/sites/pik_hpc2024.env`
  is the cluster of all project results. Every personal path, the account, the QOS and the module names left the scripts.
- `hpc/common_env.sh`: QOS, account and partition through `SBATCH_*` (left out when empty), `load_modules` (empty names skipped,
  works without a module system), `set_group` (sharing group optional).
- Job logs relative to the package (`logs/`); jobs read `slurm/config.env` from the folder they were submitted from.
- The package builder (`scripts/42_build_hpc_package.R`) copies every file of `hpc/MANIFEST.csv` and the site file; before, scripts
  added after October 2026 were missing from a package built from the repository.
- New: `slurm/check_site.sh` (tests the site file on the cluster), `slurm/build_dssat.sh` (DSSAT at the version of
  `config/dssat_version.env`), `slurm/smoke_test.sh` with `scripts/smoke_compare.R` and `tests/reference/` (reproduction check
  against the project's yields), `scripts/00_install_deps.R --record / --pinned` (exact R package versions), `docs/PORTING.md`.
- Laptop copy helpers read `transfer/remote.env` (host, package folder, group) instead of fixed values.
- Report analysis scripts of Reports 3 to 5 added (`postprocessing/report_analysis/RW_*.R`), folders set by environment variables.

## 2026-11: automatic sowing, final package, report data
- Automatic sowing per grid cell (window around the FAO date, 18 soil-water settings, 50-day start before the window), calibration
  choice (highest R2) and adaptation choice (highest yield); all runs repeated with it.
- Final package tree (`99_arrange_final.R`), combined database of all simulations (`98b`), per-scenario CSVs (`98c`), Report 5 data (`98e`).
- FileX export of all simulations (`export_filex_all.sh`, `91_export_filex.R`), merge into 99-cell FileX (`91c`), stand-alone run
  package and workshop folder (`build_run_package.sh`), whole-package zip (`job_zip_dssat_wa.sbatch`).

## 2026-10: scenarios and adaptation
- MIROC6 hist-nat and historical, 50 realizations, with cleaned weather; CO2 at 284 ppm (historicalLowCO2); irrigation, nitrogen L2,
  both, sowing-date shifts; checks, repairs and report databases. Rice recalibrated with the water practice per province.

## 2026-07 to 2026-09: calibration
- Moved from DKRZ Levante to PIK HPC2024. Round 1 (all candidates on all cells), round 2 per province, literature-constrained
  rounds, final run on W5E5 with validation at cell, province, country and domain scale.
