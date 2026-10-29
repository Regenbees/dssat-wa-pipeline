# How to run the pipeline

Created by Ponraj. Version of 2026-10-29.

The pipeline runs in two places. Input preparation, the calibration design and the report analysis run on a laptop
(R only). All DSSAT simulations of the full domain run on a SLURM cluster. Commands below marked **laptop** run from
the repository root on your computer; commands marked **cluster** run from the package folder on the cluster
(`/p/tmp/<you>/dssat_wa`, called the *package* below).

Every step can be repeated: submit scripts skip tables that already exist, so rerunning the same command only fills
the gaps.

---

## 1. Set up the laptop

```bash
git clone <this repository> dssat-wa-pipeline && cd dssat-wa-pipeline
Rscript scripts/00_install_deps.R
bash tools/configure.sh --base=/p/tmp/<you> --project=/p/projects/<project> --account=<slurm account>            # dry run
bash tools/configure.sh --base=/p/tmp/<you> --project=/p/projects/<project> --account=<slurm account> --apply
```

`configure.sh` replaces the PIK paths and account written into the scripts. Partition, QOS and module versions are in
`hpc/config.env`; check them against your cluster (`sinfo -s`, `module avail R gdal proj geos sqlite3 gcc`).

## 2. Set up the cluster (once)

**Build DSSAT 4.8** in persistent project storage (not in scratch, which is cleaned automatically):

```bash
mkdir -p /p/projects/<project>/dssat485 && cd /p/projects/<project>/dssat485
git clone https://github.com/DSSAT/dssat-csm-os.git .
git clone https://github.com/DSSAT/dssat-csm-data.git /p/tmp/<you>/dssat-csm-data
cp -r /p/tmp/<you>/dssat-csm-data/* Data/ && rm -rf /p/tmp/<you>/dssat-csm-data
grep -n '\-static' cmake/Modules/SetFortranFlags.cmake      # comment that line out if static libc/libm is missing
module load cmake gcc/15.2.0
mkdir build && cd build
cmake .. -DCMAKE_INSTALL_PREFIX=/p/projects/<project>/dssat485 -DCMAKE_Fortran_COMPILER=$(which gfortran) -DCMAKE_BUILD_TYPE=RELEASE
make -j4 && cp bin/dscsm048 /p/projects/<project>/dssat485/
cp -r /p/projects/<project>/dssat485/Data/* /p/projects/<project>/dssat485/
sed -i "s#/usr/local#/p/projects/<project>/dssat485#g" /p/projects/<project>/dssat485/DSSATPRO.L48
cd /p/projects/<project>/dssat485/Maize && ../dscsm048 A UFGA8201.MZX && tail -5 Summary.OUT   # a real Summary.OUT = it works
```

**Install the R packages** into a personal library (the system library is read-only):

```bash
module load R/4.3.2 gcc/15.2.0 gdal/3.13.0 proj/9.5.1 sqlite3/3.44.2 geos/3.12.1
echo 'R_LIBS_USER=~/R/library' >> ~/.Renviron
Rscript scripts/00_install_deps.R --lib=~/R/library
```

`data.table`, `R.utils` (to read `.csv.gz`) and `writexl` are needed by the checks and the report databases; `terra`
by the rasters. A missing package shows as `there is no package called ...`: install it with the same command.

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
rsync -av <package folder>/ <user>@<login host>:/p/tmp/<you>/dssat_wa/
```

Afterwards, after a code change, copy only the code folders, one command per folder (never use `--delete` on the
whole package, it would remove results):

```bash
rsync -av <package folder>/scripts/ <user>@<login host>:/p/tmp/<you>/dssat_wa/scripts/
rsync -av <package folder>/slurm/   <user>@<login host>:/p/tmp/<you>/dssat_wa/slurm/
rsync -av <package folder>/R/       <user>@<login host>:/p/tmp/<you>/dssat_wa/R/
```

## 5. Smoke test on the cluster

```bash
cd /p/tmp/<you>/dssat_wa && source slurm/config.env
srun --account=$HPC_ACCOUNT --partition=$HPC_PARTITION --qos=short --time=01:00:00 --cpus-per-task=3 --pty bash
module load "$R_MODULE" "$DSSAT_MODULE"
Rscript scripts/hpc_run_iterations.R Maize --rows=1:3 --cores=3
```

Expect one line per iteration with `d=`, `RMSE=`, `PBIAS=`, and result files in `results/Maize/`.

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

Always run the `--verify` step first: it simulates one province directly in a few minutes and prints what DSSAT
applied (CO2, irrigation, nitrogen, sowing day). Submit no more than two runs at the same time (see
`docs/PARALLEL.md`, file-count limit). `slurm/stop_scenario_run.sh` cancels a run and deletes its folders (dry run
unless `--yes`).

## 10. Check every run (cluster)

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
| Tasks failed in 0-3 s, exit `0:53`, no log file | SLURM could not write the log (file-count limit). Empty `/p/tmp/<you>/dssat_scratch/*` when nothing runs, then resubmit the same command |
| `FEW_GRIDS` (cassava: one very dry cell crashes DSSAT and the rest of the batch is lost) | `bash slurm/repair_few_grids.sh --dry-run`, then `--submit` (one DSSAT process per cell) |
| Rasters missing for some realizations | `sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" slurm/job_scenario_rasters.sbatch > slurm/.rast.tmp && sbatch --export=ALL,SCEN_OUT=<results folder> slurm/.rast.tmp` |

Run the check again until only `YEARS` flags remain.

## 11. Report databases and data index (cluster)

```bash
bash slurm/submit_report_db.sh --force               # as a job
```

or directly on the login node (moderate load: it reads the tables one at a time), inside `tmux`:

```bash
source slurm/config.env && module load "$R_MODULE"
LANG=C nice -n 10 Rscript scripts/98_build_report_database.R . --force 2>&1 | tee logs/report_db_direct.log
```

It writes `database_reports/<run>/<Crop>/<Crop>_grid_year_<scenario>.csv.gz` and the master catalogue
`database_reports/CATALOGUE.xlsx` (every simulation table and raster folder with its cluster path). The data index of
all folders (calibration rounds, accuracy per iteration, final run, scenarios) is built with
`bash slurm/submit_data_index.sh`, result `DATA_INDEX/DATA_INDEX.xlsx`.

Copy the databases to the laptop:

```bash
rsync -av <user>@<login host>:/p/tmp/<you>/dssat_wa/database_reports ~/ClusterSync/
rsync -av <user>@<login host>:/p/tmp/<you>/dssat_wa/run_checks ~/ClusterSync/
```

## 12. Report analysis (laptop)

`postprocessing/report_database/` builds the transfer database from a scenario package; `postprocessing/report_analysis/`
holds the analysis of each report (`R1_*`: calibration and climate-yield relations; `R2_*`: hist-nat against historical
ensemble statistics, agreement, probability maps, yield distributions). Each set starts with its `*_00_config.R`; set
the folders there or with the environment variables it names (`WA_PKG_ROOT`, `WA_HPC_ROOT`, ...), then run the scripts
in numbered order:

```bash
for f in postprocessing/report_analysis/R2_0[1-7]_*.R; do Rscript "$f"; done
```

`postprocessing/report_analysis/README.txt` describes each script's inputs and outputs.
