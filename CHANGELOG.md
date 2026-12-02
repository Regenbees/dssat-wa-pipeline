# Changelog

Created by Ponraj. The comments inside the scripts still carry the dated notes of how each step came about; this file is the
short version, newest first.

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
