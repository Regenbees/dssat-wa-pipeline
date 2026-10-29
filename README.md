# DSSAT West Africa: crop model calibration and climate-scenario pipeline

Created by Ponraj. Version of 2026-10-29.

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
| `tools/` | `configure.sh`: point the scripts at your own cluster account and folders |
| `app.R`, `app_inputs.R` | Optional Shiny apps: calibration viewer and the map-based input editor |

Large inputs (weather, soils, observations) and results are not in the repository; `docs/DATA.md` says what they are and
where they are kept.

## Quick start

1. Read `docs/HOW_TO_RUN.md` from the top. It walks through the whole pipeline with the exact commands.
2. Install the R packages: `Rscript scripts/00_install_deps.R` (on a cluster: `--lib=~/R/library`).
3. Build DSSAT 4.8 on the cluster (steps in `docs/HOW_TO_RUN.md`, section 2). DSSAT is not part of this repository.
4. Point the scripts at your account: `bash tools/configure.sh --base=/p/tmp/<you> --project=/p/projects/<project> --account=<account> --apply`.
5. Build the cluster package (`scripts/42_build_hpc_package.R`), copy it to the cluster and follow the run order.

## Guides

| Guide | Read it for |
|---|---|
| [docs/HOW_TO_RUN.md](docs/HOW_TO_RUN.md) | Every step in order, with commands and what to check |
| [docs/PARALLEL.md](docs/PARALLEL.md) | How the work is split over SLURM arrays and cores, limits, scratch and file counts |
| [docs/DATA.md](docs/DATA.md) | Calibration databases, inputs, result folders, report database format, cluster paths |
| [docs/SCRIPT_INDEX.md](docs/SCRIPT_INDEX.md) | One line per script, grouped by pipeline stage |
| [docs/reference/cluster_package_notes.md](docs/reference/cluster_package_notes.md) | Detailed notes on the PIK cluster setup and the calibration work plan |

## Requirements

- DSSAT 4.8 (built from the open-source dssat-csm-os code), Linux.
- R 4.3 with the packages in `scripts/00_install_deps.R`.
- A SLURM cluster for calibration and scenarios (written for PIK HPC2024: 100 cores per node, 24 h tasks).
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
