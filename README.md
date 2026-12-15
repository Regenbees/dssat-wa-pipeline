# DSSAT West Africa: crop model calibration and climate-scenario pipeline

Created by Ponraj. Version of 2026-12-02 (runs on any SLURM cluster: docs/PORTING.md).

This repository holds the complete code used to calibrate the DSSAT 4.8 crop models for five crops across West Africa
and to run them under observed and simulated climate:

| Crop | DSSAT model | Grid cells |
|---|---|---|
| Maize | CERES-Maize (MZCER048) | about 2,080 |
| Rice | CERES-Rice (RICER048) | about 2,160 |
| Sorghum | CERES-Sorghum (SGCER048) | about 2,230 |
| Pearl millet | CERES-Millet (MLCER048) | about 2,080 |
| Cassava | CSYCA (CSYCA048) | about 2,030 |

Cells are 0.5 degree grid cells; every cell belongs to one province (admin-1 unit), and the genetic coefficients and
management are calibrated per province against detrended subnational yield statistics.

## What the pipeline does

```
 1. Inputs        grid database, soils, W5E5 weather, sowing calendar, fertiliser, cultivars, observed yields   (laptop)
 2. Design        calibration databases: one row per candidate run (coefficients x fertiliser x sowing offset)  (laptop)
 3. Calibration   every candidate simulated on every cell, 1979-2017, scored against observations             (cluster)
 4. Refinement    round 2 and literature-constrained rounds per province; rice water practice                 (cluster)
 5. Final run     one calibrated set per province, validation at cell, province, country and domain scale     (cluster)
 6. Scenarios     MIROC6 hist-nat and historical (50 realizations, 1960-2018), CO2 at 284 ppm,                (cluster)
                  adaptation (irrigation, nitrogen, both), sowing date shifts (-20, -10, +10, +20 days)
 7. Checks        completeness and plausibility of every table, repair of incomplete tables                     (cluster)
 8. Databases     report databases (one file per run, crop, scenario) and a master catalogue                  (cluster)
 9. Reports       statistics, maps and tables for the research articles                                        (laptop)
```

## Repository layout

| Folder | Contents |
|---|---|
| `R/` | Core R library: FileX writer, DSSAT runner, output parsers, metrics, sampling, soils, cultivars |
| `scripts/` | Numbered R scripts for every step (input preparation, calibration design, analyses) |
| `hpc/` | Cluster code: the array worker, SLURM job files (`*.sbatch`), submit scripts (`submit_*.sh`), checks and repairs |
| `calibration_db/` | Calibration databases (all candidate runs per crop), rice water-practice allocation, final calibrated parameters and their accuracy |
| `postprocessing/` | Report databases and the report analysis scripts (statistics, figures, maps) |
| `config/` | Crop registry, coefficient ranges, example project configuration |
| `data/` | Small reference tables (DSSAT codes, coefficient ranges, grid templates, management templates) |
| `docs/` | Guides: how to run, parallel computing, data and paths, the full script index |
| `hpc/sites/` | Site files: everything that belongs to one cluster (`TEMPLATE.env`, `pik_hpc2024.env`); the active one is `hpc/config.env` |
| `container/` | Container recipe (`Dockerfile`, Apptainer `dssat_wa.def`, `build.sh`); published by `.github/workflows/container.yml` |
| `tests/` | Unit tests and the reference yields of the reproduction check (`slurm/smoke_test.sh`) |
| `tools/` | `configure.sh`: choose or write the site file of your cluster |
| `app.R`, `app_inputs.R` | Optional Shiny apps: calibration viewer and the map-based input editor |

The input data is in the repository: `inputs/` (soils, genotype files, templates, grid and sowing tables, observations),
`shp/` and `calibration_db/`. Only the W5E5 weather (1.3 GB) is not: it is sent separately, and `tools/setup_cluster.sh`
asks for the folder you copied it to on the cluster. Results stay on the cluster; `docs/DATA.md` says where.

**Extra input, ready-made DSSAT runs for all 2,359 cells:** `inputs/allgrid/<Crop>/` holds, for Maize, Rice, Sorghum,
PearlMillet and Cassava, the FileX files (`WA<cr><nnnn>.SNX`, 99 cells each), the cultivar file with every province's
best calibrated set, `WA.SOL` and `DSSBatch.v48`. Add the W5E5 weather and run DSSAT; see `inputs/allgrid/README.md`.

## Quick start

Everything happens on the cluster, from a git clone (no laptop step):

```bash
git clone https://github.com/Regenbees/dssat-wa-pipeline.git && cd dssat-wa-pipeline
bash tools/setup_cluster.sh                 # asks for your folders, container, module and weather folder, with suggestions
cd <your package folder> && bash slurm/menu.sh
```

`setup_cluster.sh` writes your own site file from your answers, pulls the container, builds the package and checks it
(`docs/HOW_TO_RUN.md`, "Set up on the cluster"). Later, after `git pull`: `bash tools/setup_cluster.sh --site=<name> --code-only`.

1. Read `docs/HOW_TO_RUN.md` from the top. It walks through the whole pipeline with the exact commands.
2. Easiest on any machine: the container (`docs/CONTAINER.md`): `apptainer pull dssat_wa.sif docker://ghcr.io/regenbees/dssat-wa-pipeline:<tag>`,
   set `CONTAINER=` in the site file (and `SCHEDULER=local` on a machine without SLURM).
   On a new cluster follow `docs/PORTING.md`: write the site file (`bash tools/configure.sh --site=<name> ...`), copy the
   data, build the package, then on the cluster `bash slurm/check_site.sh`, `bash slurm/build_dssat.sh`,
   `Rscript scripts/00_install_deps.R --pinned` and `bash slurm/smoke_test.sh --submit` (reproduces the project's yields).
3. Then run the pipeline steps of `docs/HOW_TO_RUN.md`, or let the menu guide you: `bash slurm/menu.sh` on the cluster
   (0 study area and crops, 1 calibration: rows of each crop -> input files -> simulations on the study area,
   2 best calibration, 3 final run: input files, simulations, validation and rasters for W5E5, MIROC6 historical and
   hist-nat, 4 other scenarios, 7 smoke test); it shows what each crop has done and what comes
   next, lets you set the parallel settings of every job (cores, runs per task, tasks at once, time), and keeps a log in
   `runs/pipeline_log.csv`.

## Guides

| Guide | Read it for |
|---|---|
| [docs/HOW_TO_RUN.md](docs/HOW_TO_RUN.md) | Every step in order, with commands and what to check |
| [docs/PORTING.md](docs/PORTING.md) | Setting up any SLURM cluster: site file, data, DSSAT build, pinned R packages, reproduction check |
| [docs/CONTAINER.md](docs/CONTAINER.md) | The container with DSSAT, R and all packages (GitHub, Apptainer, Docker), and running without SLURM |
| [CHANGELOG.md](CHANGELOG.md) | What changed when |
| [docs/PARALLEL.md](docs/PARALLEL.md) | How the work is split over SLURM arrays and cores, limits, scratch and file counts |
| [docs/DATA.md](docs/DATA.md) | Calibration databases, inputs, result folders, report database format, cluster paths |
| [docs/SCRIPT_INDEX.md](docs/SCRIPT_INDEX.md) | One line per script, grouped by pipeline stage |
| [docs/reference/cluster_package_notes.md](docs/reference/cluster_package_notes.md) | Detailed notes on the PIK cluster setup and the calibration work plan |

## Requirements

- DSSAT 4.8 (built from the open-source dssat-csm-os code), Linux.
- R 4.3 or later with the packages in `scripts/00_install_deps.R` (exact versions: `config/r_packages.csv`, `--pinned`).
- A SLURM cluster for calibration and scenarios (any; the project ran on PIK HPC2024: 100 cores per node, 24 h tasks), or any
  Linux machine with `SCHEDULER=local` (slower: only its own cores).
- Or instead of DSSAT and R: Apptainer/Singularity, Docker or Podman with the pipeline container (`docs/CONTAINER.md`).
  Single cells and single provinces run on a laptop.

## Every script carries

```
# Created by : Ponraj
# Dated on   : <date of the last update>
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : <path in this repository>
```

## Licence

MIT, see `LICENSE`. DSSAT itself is distributed under its own licence by the DSSAT Foundation.
