# How to run the pipeline

Created by Ponraj. Version of 2026-12-02 (any SLURM cluster: site file, docs/PORTING.md).

A longer, step-by-step version for new users (with the column layout of every input table and how to add a crop) is
`docs/DSSAT_WA_How_to_run_and_add_a_crop.docx`.

The pipeline runs in two places. Input preparation, the calibration design and the report analysis run on a laptop
(R only). All DSSAT simulations of the full domain run on a SLURM cluster. Commands below marked **laptop** run from
the repository root on your computer; commands marked **cluster** run from the package folder on the cluster
(`PKG_ROOT` of the site file, called the *package* below).

Every step can be repeated: submit scripts skip tables that already exist, so rerunning the same command only fills
the gaps.

---

## Set up on the cluster (recommended)

Everything is done on the cluster's login node, straight from GitHub: no laptop, no copying of packages.

```bash
git clone https://github.com/Regenbees/dssat-wa-pipeline.git && cd dssat-wa-pipeline
bash tools/setup_cluster.sh
```

Run without options, it asks for every value that belongs to you. Above each question it explains what the folder or
value is for; each has a suggestion found on the cluster (Enter takes it). It shows your answers and asks before doing
anything:

| Question | What it is for | Suggestion | Goes into |
|---|---|---|---|
| name of your site file | the one text file that holds all your settings, written in this clone on the cluster (nothing is needed on your own computer) | none: type your own (letters, digits, `_`, `-`) | `hpc/sites/<name>.env` |
| cluster settings to copy | the SLURM account, partition, QOS, cores and modules of a cluster that has a site file already; asked again if the name does not exist. `none` on another cluster, which then asks for the SLURM values (suggested from `sacctmgr` and `sinfo`) | the first site file in `hpc/sites/` | account, partition, QOS, modules |
| package folder | your working copy: code, inputs, databases and every result and log (tens of GB); a new folder on the large file system, not your home folder | `<your scratch or work folder>/dssat_wa_test1` (from `$SCRATCH`, `$WORK`, `/p/tmp/<user>`, `/scratch/<user>` ...) | `PKG_ROOT` |
| scratch folder | temporary DSSAT run folders of many small files, deleted after each task; a fast file system | `dssat_scratch_<package name>` next to it | `SCRATCH_DIR` |
| container file | one file (about 610 MB) with R, DSSAT and all R packages, so the cluster needs no R; downloaded there if missing | `<package folder>/containers/dssat_wa.sif` | `CONTAINER` |
| apptainer module | apptainer runs the container; the module that provides it (empty when the command `apptainer` already works) | the newest `apptainer` module | `CONTAINER_MODULE` |
| weather folder | the W5E5 weather (2,359 `.WTH` files, 1.3 GB), sent separately; copy it to the cluster and give the folder. The package links to it; asked again until the folder holds `*.WTH` files | none | `W5E5_DIR` |
| historical and hist-nat weather folders | the MIROC6 climate model weather of the final run (menu 3), sent separately: one subfolder per realization with its `*.WTH` files. Optional: leave empty if you run no scenarios (add later with `--hist= --histnat= --code-only`); a folder holding both `hist-nat/` and `historicalssp245/` may be given at the first question | the PIK shared folders when `pik_hpc2024` is copied | `MIROC_HIST_DIR`, `MIROC_HISTNAT_DIR` (linked as `MIROC_SRC`) |

Every answer except the apptainer module is required. On a cluster without a site file the SLURM account, partition
and QOS are required when the cluster uses them: after step 1 the setup tests them with `sbatch --test-only` (nothing is
submitted) and asks again until SLURM accepts a job. On PIK every job needs a QOS (`short`).

After step 1 the script prints every value of your site file and offers to open it in an editor. To change a value later,
open it in any editor on the cluster and run the setup again:

```bash
vi hpc/sites/<name>.env        # or nano; TEMPLATE.env explains each value
bash tools/setup_cluster.sh --site=<name>                 # or --code-only once the package exists
```

The same values can be given as options instead, for scripts (no questions then):

```bash
bash tools/setup_cluster.sh --site=<name> --like=pik_hpc2024 \
     --pkg-root=/p/tmp/<you>/dssat_wa_test1 --scratch=/p/tmp/<you>/dssat_scratch_test1 \
     --container=/p/tmp/<you>/dssat_wa_test1/containers/dssat_wa.sif --container-module=apptainer/1.3.4 \
     --weather=<folder of the W5E5 *.WTH files>
cd /p/tmp/<you>/dssat_wa_test1 && bash slurm/menu.sh
```

It does four things and prints each:

1. **Site file**: `hpc/sites/<name>.env`, a copy of the `--like` site (account, partition, QOS, modules of that cluster)
   with the folders and the container given. On another cluster write it from the template instead
   (`--pkg-root= --account= --partition= ...`, `docs/PORTING.md` step 1, which also says how to find each value).
2. **Container**: pulled to `--container` if it is not there (`apptainer registry login -u <github user> docker://ghcr.io`
   first while the image is private; the password is a GitHub token with `read:packages`).
3. **Package** in `--pkg-root`: everything from the clone: code, calibration databases, observations and the input data
   (soils, genotype files, templates, lookups, sowing tables, maps, and the project's
   `calibration_db/<Crop>_final_run_db.csv`). Only the W5E5 weather is not in git (1.3 GB): it is sent separately, each
   user copies it to their cluster and gives its folder (`--weather`, kept as `W5E5_DIR` in the site file), and the
   package links `inputs/weather/W5E5` to it. `--data-from=<folder>` takes the input data from a folder laid out like a
   package instead of the clone. R runs inside the container, so the cluster needs no R. A folder that already holds
   results is never built over; `BUILT_FROM.txt` records the git commit each build came from.
4. **Check** (`slurm/check_site.sh`): every value tested on the cluster; fix the FAIL lines in `hpc/sites/<name>.env`
   and run the same command again.

To take new code from GitHub into a package later, without touching its inputs, databases or results:

```bash
cd dssat-wa-pipeline && git pull && bash tools/setup_cluster.sh --site=<name> --code-only
```

To start again from nothing (to see the whole installation work once more): `tools/fresh_install.sh` deletes the clone, the
package (`PKG_ROOT`) and its scratch folder of one site file, downloads the code again from GitHub, gets the container
again (downloaded, or compiled from source on the cluster with `--container=build`: DSSAT from github.com/DSSAT and R
with every package, `container/dssat_wa_source.def`, 30-90 minutes) and builds and checks the package. The site files
and the weather folders are kept; a package with results is only deleted with `--delete-results`; it asks you to type
DELETE first.

```bash
bash ~/dssat-wa-pipeline/tools/fresh_install.sh --site=<name> --dry-run        # what would be deleted and done
bash ~/dssat-wa-pipeline/tools/fresh_install.sh --site=<name>                  # do it (add --container=build to compile)
```

## The menu (cluster)

Once the package, its inputs and (with a container) the image are on the cluster, every step below can also be chosen from
a menu instead of typed:

```bash
cd <PKG_ROOT> && bash slurm/menu.sh            # bash slurm/menu.sh --dry-run prints the commands without running them
```

Step 0 chooses where and what; steps 1 to 3 are connected, each starting from what the step before left.

**Sowing in steps 1 and 3: automatic.** Maize, sorghum, pearl millet and rainfed rice are sown automatically in every
grid cell with its calibrated setting (`calibration_db/autoplant/<Crop>_autosow_calib_cells.csv`: window around the
FAO sowing date, soil-water threshold and depth; `PLANT=F`, sown on the last day of the window if the soil never gets
wet enough; every season starts 50 days before its window). Cassava and the irrigated rice cells are not in those
files and keep their fixed calibrated dates. `SOWING=fixed` in the site file gives fixed dates everywhere, as before
(`generate_inputs.sh --sowing=`, `submit_final_run.sh --sowing=`). A calibration results folder holds one sowing mode
(`<folder>/SOWING.txt`).

0. **Study area and crops**: the menu lists the 16 countries of the grid with a number each (1 Benin ... 16 Togo, with
   their grid cells); type one or several numbers (`2 6 13`) or `all`, then the crops (numbers 1-5 or names, or `all`).
   The choice is kept in `runs/study_area.txt`, shown at the top of the menu and used by every later step; choose again
   at any time.
1. **Calibration**: for each crop of step 0 the menu asks the rows of its calibration table
   (`calibration_db/<Crop>_calibration_db.csv`, one row = one coefficient set): `1:50` to test, `all` for everything.
   It then writes the input files of those rows for the cells of the study area (FileX `CAL<cr><k>.SNX`, the `.CUL`,
   `WA.SOL`, weather links, `DSSATPRO`, `DSSBatch.v48`, in `<results folder>/inputs/<Crop>/<run_id>/`, with
   `run_one.sh` and the batch files; a SLURM job) and submits the simulations: every row on every cell of the study area,
   W5E5 1979-2017, scored against the observed yields there (`hpc_run_iterations.R` with `SENS_GRID_IDS` = the cells,
   kept in `<results folder>/AREA_CELLS.txt`). A results folder holds one study area; another area needs a new folder.
   Runs that already have a result are skipped (`--skip-done`), so a calibration can be continued, or a task that hit
   its time limit resubmitted. Very large sets of input files (more than 500,000 run-cells) are written only after a
   yes: the simulations do not need them. The menu shows what each database holds (runs, coefficients with their
   ranges, management factors); to add coefficients or rows edit those files first.
2. **Best calibration**: one job that ranks every run on the validation (`hpc_collect.R`), picks the best run per
   province and per grid cell with the rasters of that mosaic (`hpc_rasterize_best.R --by=grid`), and writes the best run
   of every province with its coefficients as the table of the final run, `calibration_db/<Crop>_<table>_best_per_region.csv`
   (`hpc_finalize_best.R`; the table is named after the results folder, `results_calib` -> `calib`, never overwritten).
   Step 1 can submit it to start by itself when the calibration has ended. Crops with no new runs since are skipped.
3. **Final run**: the newest table of step 2 (else the project's `litfinal`, rice `litirr`) on every cell of the study
   area: each cell takes its province's set, cells of provinces without one the set of the nearest covered cell
   (`calibration_db/<Crop>_final_run_db_area.csv`, written by `submit_final_run.sh --countries=`). In one chain of jobs:
   - W5E5 1979-2017: the input files (`results_finalrun/inputs/`), the simulations, the validation against the observed
     yields (`results_finalrun/validation/`) and the rasters (`results_finalrun/rasters_final/<Crop>/`);
   - MIROC6 historical and hist-nat 1960-2018 with the same sets: the menu asks how many realizations (1-50, from r1;
     0 = none); weather cleaning, simulations, rasters per realization and the ensemble (`results_finalrun_miroc/`).
   Same as `bash slurm/submit_final_run.sh --crops=Maize --countries=6,16 --inputs --miroc=1 --sowing=auto`.

Each step starts only when the one before is complete. Step 2 needs every run of the rows asked for in step 1 to have
a result (the menu records the rows in `runs/.calib_<Crop>`; when step 2 was chained after step 1, its job checks this
again when it starts and stops if a run is missing). Step 3 needs the table of step 2, made after the last calibration
run; while step 2 is running, step 3 waits. A crop that was never calibrated in the package uses the project's table, or
the copied run database only after an explicit yes.

Then 4 (other scenarios on the whole grid: CO2 284 ppm, irrigation / nitrogen, sowing shifted, automatic sowing; always
the `--verify` step first), 5 (jobs), 6 (results and log), 7 (smoke test: does this cluster reproduce the project; optional),
8 (check the site file).

**Parallel settings, one function for every step.** Before anything is submitted (steps 1, 3, 4 and 7) the menu shows
the parallel settings it suggests: runs per task, cores per task (runs side by side), tasks at once and time per task,
for example `23 task(s) x 22 runs, 100 cores and 03:41:00 per task, 10 task(s) at once`. Answer `n` to change each
value (each is checked; a time over `HPC_TIME` or more cores than a node has gives a note). The same function
(`plan_parallel` in `slurm/menu.sh`) is used by every step. Calibration and input generation suggest runs per task from
the cost of one run (cereals 0.44, cassava 4.23 core-hours) and the hours one task should take (2.5, cassava 8); the final
run and the scenarios have one task per crop or realization, so only cores, time and tasks at once are asked. To change the
defaults for every step at once, set them in the site file (all optional, empty = worked out per step):

| Site file | Means | Default |
|---|---|---|
| `PAR_CORES` | cores of one task | `CORES_PER_NODE` (final run and scenarios: 100 or the node size if smaller) |
| `PAR_AT_ONCE` | tasks running at the same time | calibration 10 (cassava 40), MIROC6 scenarios 30, other scenarios 5 |
| `PAR_TASK_HOURS` | hours one calibration or input-generation task should take | 2.5 (cassava 8) |

The final run and scenario scripts take the chosen values from `JOB_CPUS`, `JOB_TIME` and `JOB_AT_ONCE` (environment) in
place of the values in their job files, e.g. `JOB_CPUS=64 JOB_TIME=08:00:00 bash slurm/submit_final_run.sh`.

**What has been done in this package.** Above the choices the menu shows a row per crop (smoke test, calibration with runs
done out of all, best table, final run and its table, validation, scenarios), marks what is in the queue, and prints the
next step for each crop. It reads this from the files the steps leave, so work done by hand counts too. The same board is
written to `runs/STATUS.txt` each time, and every step started from the menu, and every calibration task and best
calibration that ends, adds a line to `runs/pipeline_log.csv` (time, step, crops, details, jobs, user). Each command is
also kept with its job files in `runs/<date>_<time>_<what>.txt`, so a run can be repeated by hand.

| Step | Needs | Leaves |
|---|---|---|
| 0 study area and crops | nothing | `runs/study_area.txt` |
| 1 calibration | `calibration_db/<Crop>_calibration_db.csv` | `<folder>/inputs/`, `<folder>/<Crop>/summary_task*.csv` (one row per run), `<folder>/AREA_CELLS.txt` |
| 2 best calibration | runs of step 1 | `<folder>/<Crop>_best_per_region.csv`, `_best_per_grid.csv`, rasters, `calibration_db/<Crop>_<table>_best_per_region.csv` |
| 3 final run | a table of step 2 or the project's | `results_finalrun/inputs/`, `results_finalrun/<Crop>/`, `validation/`, `rasters_final/`; `results_finalrun_miroc/` |
| 4 other scenarios | the run database; best after the validation | `results_scen*/<Crop>/` |
| 7 smoke test | `calibration_db/<Crop>_final_run_db.csv` | `results_smoke/SMOKE_RESULT.csv` |

The package already holds the project's tables and run databases, so on a new cluster 0 and 3 are enough; 1 and 2 are
for recalibrating, and 7 checks that the cluster reproduces the project.

## 1. Set up the laptop

```bash
git clone <this repository> dssat-wa-pipeline && cd dssat-wa-pipeline
Rscript scripts/00_install_deps.R
bash tools/configure.sh --list                       # site files that exist; pik_hpc2024 = the cluster of the project
bash tools/configure.sh --site=<site> [...]          # choose one, or write one for your cluster (docs/PORTING.md, step 1)
```

Every cluster-specific value (account, partition, QOS, folders, modules, DSSAT) is in the site file `hpc/config.env`; the
scripts themselves are the same on every cluster.

## 2. Set up the cluster (once)

Follow `docs/PORTING.md`, steps 2 to 7. In short, from the package folder on the cluster:

```bash
bash slurm/check_site.sh                                    # every value of slurm/config.env tested on the cluster
bash slurm/build_dssat.sh                                   # DSSAT 4.8 at the pinned version (config/dssat_version.env)
source slurm/config.env && load_modules "$R_MODULE" "$GDAL_MODULE" "$PROJ_MODULE" "$SQLITE_MODULE" "$GEOS_MODULE" "$DSSAT_MODULE"
Rscript scripts/00_install_deps.R --lib="$R_LIBS_USER" --pinned
bash slurm/smoke_test.sh --submit                           # must show PASS for every crop
```

`data.table`, `R.utils` (to read `.csv.gz`) and `writexl` are needed by the checks and the report databases; `terra`
by the rasters. A missing package shows as `there is no package called ...`.

## 3. Prepare the inputs (laptop)

The numbered scripts in `scripts/` build the input databases in order. The main ones:

| Step | Script | Result |
|---|---|---|
| Grid database and observations | `11_seed_database.R`, `12_prepare_observations.R`, `13_build_grid_db_from_obs.R` | one row per 0.5 degree cell with its province; observed yields per province and year |
| Cultivars and coefficient ranges | `20_extract_coefficients.R`, `21_screen_varieties.R`, `73_literature_coefficient_screen.R` | starting cultivars and the published range of every genetic coefficient |
| Management | `22_build_management_db.R`, `24`-`27` (ISIMIP fertiliser and crop calendar), `29`-`32` (sowing windows, FAO calendar) | sowing dates, fertiliser, irrigation per cell |
| Soils | `33_build_dssat_soil.R` | `WAF.SOL` from ISRIC SoilGrids profiles |
| Detrended observations | `48_detrend_observations.R` | `observations_dedup_detrended.csv`, the calibration target |
| Calibration databases | `36_build_calibration_db.R`, `45_build_full_permutation.R`, `47_biophysical_filter.R` | `calibration_db/<Crop>_calibration_db.csv` |

Run a few calibration rows first (`scripts/43_smoke_test_new_params.R` prints the command; on the cluster `bash slurm/repro_one_run.sh --crop=<Crop> --run=<run_id>` reruns one run and shows the DSSAT files) to see that
DSSAT runs and the yields are plausible.

## 4. Build and copy the cluster package (laptop)

```bash
Rscript scripts/42_build_hpc_package.R [<destination folder>] [--with-weather] [--max-total-nodes=100] [--cores-per-node=100]
```

This writes the package folder (default `../hpc_pik`): `R/`, `scripts/` (from `scripts/` and `hpc/*.R`), `slurm/`
(from `hpc/*.sh`, `hpc/*.sbatch`, plus `config.env` and one `job_<Crop>.sbatch` per crop sized to the node budget),
`inputs/` and `calibration_db/`. Copy it to the cluster once in full:

```bash
rsync -av <package folder>/ <user>@<login host>:<PKG_ROOT>/
```

Afterwards, after a code change, copy only the code folders, one command per folder (never use `--delete` on the
whole package, it would remove results):

```bash
rsync -av <package folder>/scripts/ <user>@<login host>:<PKG_ROOT>/scripts/
rsync -av <package folder>/slurm/   <user>@<login host>:<PKG_ROOT>/slurm/
rsync -av <package folder>/R/       <user>@<login host>:<PKG_ROOT>/R/
```

## 5. Smoke test on the cluster

```bash
cd <PKG_ROOT> && bash slurm/smoke_test.sh --submit       # reproduction check: one province per crop against the project's yields
source slurm/config.env
srun ${HPC_ACCOUNT:+--account=$HPC_ACCOUNT} ${HPC_PARTITION:+--partition=$HPC_PARTITION} --time=01:00:00 --cpus-per-task=3 --pty bash
load_modules "$R_MODULE" "$DSSAT_MODULE"
Rscript scripts/hpc_run_iterations.R Maize --rows=1:3 --cores=3     # a few calibration rows
```

Expect `SMOKE_RESULT.csv` with PASS for every crop, then one line per calibration iteration with `d=`, `RMSE=`, `PBIAS=`,
and result files in `results/Maize/`.

## 6. Calibration round 1 (cluster)

```bash
bash slurm/submit_all.sh          # five crop arrays, then the raster job after all five have succeeded
squeue -u $USER
tail -f logs/Cassava_*.out        # cassava is the slowest crop
```

Each calibration run writes one row to `results/<Crop>/summary_task<NNNN>_core<NN>.csv` (its coefficients and accuracy)
and its per-cell, per-province and per-country tables. Collect and rank:

```bash
Rscript scripts/hpc_collect.R <Crop>              # [crops] [objective]
bash slurm/submit_rasters.sh --modes=round1
```

## 7. Refinement (cluster)

| Step | Command |
|---|---|
| Round 2 per province | `Rscript scripts/48_second_round_refinement.R . <Crop>`, then `Rscript scripts/49_build_round2_slurm.R .` and run the submit commands it prints; when the arrays finish `Rscript scripts/55_merge_round2_best.R .` and `Rscript scripts/56_finalize_round2.R .` |
| Literature-constrained rounds (all coefficients inside the published range) | `tmux new -s lit`, then `bash slurm/run_lit_rounds.sh --crops=<Crop>` |
| Rice water practice per province (rainfed, bunds, supplement, flood) | `bash slurm/run_allocated_calibration.sh` (after `Rscript scripts/94_allocate_practice.R .`) or `bash slurm/run_irrigation_recalibration.sh` |

The loops stay alive on the login node only to wait for their jobs; run them in `tmux` so a closed connection does
not stop them (`--resume` continues a loop that was interrupted).

## 8. Final run and validation (cluster)

```bash
bash slurm/submit_final_run.sh --table=litfinal [--table-for=Rice:litirr] [--dry-run]
```

It simulates every province with its final set (W5E5 weather, 1979-2017), then writes the rasters, the validation
tables (`results_finalrun/validation/validation_<scale>_<actual|detrended>.csv`) and a package. `--post-only` redoes only
the rasters and validation.

## 9. Climate scenarios (cluster)

All scenario runs use the calibrated coefficients and management. One SLURM task = scenario x realization x crop; a
full run is 505 tasks (W5E5 5 + MIROC6 2 scenarios x 50 realizations x 5 crops).

| Run | Command | Results folder |
|---|---|---|
| MIROC6 hist-nat and historical (weather cleaning, simulation, rasters) | `bash slurm/submit_miroc_all.sh --first=50 --out=results_scen_clean` | `results_scen_clean` |
| One crop again (e.g. after a recalibration) | `bash slurm/submit_miroc_all.sh --skip-prep --crops=Rice --out=results_scen_clean_rice2` | `results_scen_clean_rice2` |
| CO2 fixed at 284 ppm, historical only | `bash slurm/submit_co2_sensitivity.sh --verify`, then `bash slurm/submit_co2_sensitivity.sh` | `results_scen_co2_284` |
| Adaptation: irrigation, nitrogen, both | `bash slurm/submit_adaptation.sh --measure=both --verify`, then `--measure=irr`, `--measure=fert`, `--measure=both` | `results_scen_adapt_irr`, `_fert_L2`, `_both_L2` |
| Sowing date -20, -10, +10, +20 days | `bash slurm/submit_sowing_shift.sh --verify`, then `bash slurm/submit_sowing_shift.sh` | `results_scen_sow_m20`, `_m10`, `_p10`, `_p20` |
| Adaptation: automatic sowing, highest-yield setting per grid cell (maize, rice non-irrigated, sorghum, pearl millet) | `bash slurm/submit_adapt_autosow.sh --verify`, then `bash slurm/submit_adapt_autosow.sh` | `results_scen_adapt_autosow` |

Always run the `--verify` step first: it simulates one province directly in a few minutes and prints what DSSAT
applied (CO2, irrigation, nitrogen, sowing day). Submit no more than two runs at the same time (see
`docs/PARALLEL.md`, file-count limit). `slurm/stop_scenario_run.sh` cancels a run and deletes its folders (dry run
unless `--yes`).

## 10. Automatic sowing (cluster)

Steps 6 to 8 sow on a fixed, calibrated date. Here DSSAT decides the sowing day every year from the soil moisture, inside
a window around the calibrated date, and sows on the last day of the window if the soil never gets moist enough
(`PLANT=F`). The genetic coefficients, nitrogen, density and sowing offset stay as calibrated. Cassava keeps fixed
planting dates: its model gives no output with automatic planting. Rice: only the non-irrigated provinces (practice
rainfed or bund).

Copy the scripts first, with one password for all files (**laptop**):

```bash
bash <package folder>/transfer/push_scripts.sh --dry-run
bash <package folder>/transfer/push_scripts.sh
```

| Step | Command (cluster) | Result |
|---|---|---|
| Sensitivity test: every unique round-1 parameter set with fixed and with automatic sowing | `bash slurm/submit_autoplant_sens_round1.sh --mode=sets --dry-run`, then without `--dry-run` | `results_autoplant/sens_round1/<Crop>/COEF_SENSITIVITY.txt` (decision: coefficients insensitive or sensitive) |
| Cassava planting-date test (fixed -60 to +60 days, and automatic) | `bash slurm/submit_cassava_sowing.sh` | `results_autoplant/cassava_sowing/Cassava/CASSAVA_SOWING_SUMMARY.txt` |
| Calibration of the sowing settings, maize, rice, sorghum, pearl millet: fixed-date reference, 12 combinations per province (window +/-10 or +/-20 days, soil water 10, 20 or 40 % of available water over 5 or 10 cm), choice per grid cell | `bash slurm/submit_autoplant_calibration.sh --dry-run`, then without `--dry-run` | `results_autoplant/window_sym/<Crop>/cell/CELL_WINDOW_SUMMARY.txt` and `CELL_AUTOSOW_<Crop>.csv` |

Choice per cell (`scripts/autoplant_window_cell.R`): for calibration the combination with the highest R2 against the
reported yield (bias at most 10 points worse than the fixed date; cells with fewer than 8 observed years take their
province's choice); for adaptation the combination with the highest mean simulated yield. The summary also gives a
split-sample check (choice on odd years, validated on even years and the reverse) for the fixed date, one setting per
province and one setting per cell; use the level that is best on the held-out years.

Switches used by these runs (set in the job files or in the run database; unset = fixed date, unchanged):
`AUTO_PLANT` (F or A), `AUTO_WINDOW_CENTER=calibrated` with `AUTO_WINDOW_HALF`, `AUTO_PH2OL`, `AUTO_PH2OU`,
`AUTO_PH2OD`, `AUTO_PSTMN`, `AUTO_PSTMX`, the per-run columns `auto_plant`, `auto_ph2ol`, `auto_ph2od`,
`auto_window_half`, `win_shift`, `CELL_MGMT_FILE` (calibrated management per cell) and `LEAN_OUTPUT=1` (one table per
run, for large tests). All are described at the top of `scripts/hpc_common.R` (`apply_auto_plant`).

Literature: round 1 used the published cultivars of `data/coefficients/literature_cultivars.csv` as candidates and the
literature rounds kept the coefficients inside their range; round 2 used no literature. The sources were checked on
2026-11-02 (`docs/literature/README.md`, `coefficient_values_verification.csv`); the papers themselves are not shared,
`docs/literature/LITERATURE_URLS.csv` lists every link (also on the cluster in `literature/`). For a new calibration,
build round 1 with the coefficients inside the literature range and, for rice, every water practice as its own row
(column `irr_mode`).

Decision (2026-11-02): all simulations use automatic sowing with each grid cell's CALIBRATED setting (window, soil water
threshold and depth with the highest R2 against reported yield; forced sowing on the last day of the window). Cassava keeps
its fixed planting date (no output under automatic planting); rice sows automatically in its non-irrigated cells. The runs
write to their own folders, so the earlier fixed-date results stay:

| Run | Command (cluster) | Results folder |
|---|---|---|
| Standard: W5E5 + MIROC6 hist-nat and historical | `bash slurm/submit_all_autosow.sh --run=standard --verify`, then `--run=standard` | `results_scen_autosow_std` |
| CO2 fixed at 284 ppm (historicalLowCO2) | `bash slurm/submit_all_autosow.sh --run=co2` | `results_scen_autosow_co2_284` |
| Adaptation: irrigation, nitrogen, both | `--run=irr`, `--run=fert`, `--run=both` | `results_scen_autosow_adapt_irr`, `_adapt_fert_L2`, `_adapt_both_L2` |
| Adaptation: automatic sowing with the highest-yield setting | `--run=adapt` | `results_scen_adapt_autosow` |

Submit no more than two runs at the same time. Per-cell settings: `calibration_db/autoplant/<Crop>_autosow_calib_cells.csv`
(calibration) and `_autosow_adapt_cells.csv` (adaptation), read through `AUTO_CELL_FILE`. On years not used for the choice,
automatic sowing was about as accurate as the fixed date for rice, slightly better for sorghum and slightly worse for maize
and pearl millet (d 0.582 against 0.594 and 0.662 against 0.695).

## 11. Check every run (cluster)

```bash
bash slurm/submit_check_all.sh                       # prints the job number
cat logs/check_all_<job>.out                         # when the job has ended
```

The report lists, per run, tables found against expected and flags: `MISSING` (no table), `EMPTY`, `FEW_GRIDS` (fewer
than 90 % of the usual cells), `LOW_VALID` (fewer than 80 % of cell-years with a yield), `YEARS` (year range differs;
harmless when a season crosses 31 December). It also lists rasters per realization and the mean effect of each run
against the standard run. Tables are in `run_checks/`.

**Repairs:**

| Problem | Fix |
|---|---|
| Tasks failed in 0-3 s, exit `0:53`, no log file | SLURM could not write the log (file-count limit). Empty `$SCRATCH_DIR/*` when nothing runs, then resubmit the same command |
| `FEW_GRIDS` (cassava: one very dry cell crashes DSSAT and the rest of the batch is lost) | `bash slurm/repair_few_grids.sh --dry-run`, then `--submit` (one DSSAT process per cell) |
| Rasters missing for some realizations | `sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" slurm/job_scenario_rasters.sbatch > slurm/.rast.tmp && sbatch --export=ALL,SCEN_OUT=<results folder> slurm/.rast.tmp` |

Run the check again until only `YEARS` flags remain.

## 12. Report databases and data index (cluster)

```bash
bash slurm/submit_report_db.sh --force               # as a job
```

or directly on the login node (moderate load: it reads the tables one at a time), inside `tmux`:

```bash
source slurm/config.env && load_modules "$R_MODULE"
LANG=C nice -n 10 Rscript scripts/98_build_report_database.R . --force 2>&1 | tee logs/report_db_direct.log
```

It writes `database_reports/<run>/<Crop>/<Crop>_grid_year_<scenario>.csv.gz` and the master catalogue
`database_reports/CATALOGUE.xlsx` (every simulation table and raster folder with its cluster path). The data index of
all folders (calibration rounds, accuracy per iteration, final run, scenarios) is built with
`bash slurm/submit_data_index.sh`, result `DATA_INDEX/DATA_INDEX.xlsx`.

Copy the databases to the laptop:

```bash
rsync -av <user>@<login host>:<PKG_ROOT>/database_reports ~/ClusterSync/
rsync -av <user>@<login host>:<PKG_ROOT>/run_checks ~/ClusterSync/
```

## 13. Report analysis (laptop)

Sowing dates: the report databases have a column `sowing_doy` (sowing day of each season, 98_build_report_database.R of
2026-11-02 or later). `postprocessing/report_analysis/RW_70_sowing_maps.R` maps the median sowing date per grid cell over
many seasons (W5E5, historical, hist-nat), its year-to-year spread and the shift historical minus hist-nat, and writes a
table by country (`WA_SOW_RUN=autosow_std` or `adapt_autosow`).

`postprocessing/report_database/` builds the transfer database from a scenario package; `postprocessing/report_analysis/`
holds the analysis of each report (`R1_*`: calibration and climate-yield relations; `R2_*`: hist-nat against historical
ensemble statistics, agreement, probability maps, yield distributions). Each set starts with its `*_00_config.R`; set
the folders there or with the environment variables it names (`WA_PKG_ROOT`, `WA_HPC_ROOT`, ...), then run the scripts
in numbered order:

```bash
for f in postprocessing/report_analysis/R2_0[1-7]_*.R; do Rscript "$f"; done
```

`postprocessing/report_analysis/README.txt` describes each script's inputs and outputs.
