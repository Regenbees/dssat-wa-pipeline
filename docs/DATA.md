# Data: what is in the repository, what is on the cluster

Created by Ponraj. Version of 2026-10-29.

## In this repository

### `calibration_db/`

| File | Contents |
|---|---|
| `<Crop>_calibration_db.csv` | The calibration design of round 1: one row per candidate run (`run_id`), with the cultivar, the value of every genetic coefficient, the fertiliser level and factor, and the sowing offset. Maize 9,765 runs, rice 9,003, sorghum 7,257, pearl millet 11,808, cassava 16,587. The accuracy columns (`R2`, `r`, `d`, `MAE`, `RMSE`, `nRMSE`, `NSE`, `PBIAS`) and phenology means are filled by the cluster run; the scored tables stay on the cluster (see below). |
| `Rice_practice_evidence.csv` | Rice: per province and water practice (rainfed, bunds, supplement 250/350 mm, bunds + supplement, flood 30/50 mm) the best runs and their accuracy |
| `Rice_practice_allocation*.csv` | Rice: the practice allocated to each province under each allocation rule (`tie2`, `tie5`, all bunds, all bunds + 250 mm) |
| `_work_plan.csv` | Node and time budget per crop used to size the SLURM arrays |
| `final_parameters/R1_calibrated_parameters_by_unit.csv` | **The final calibrated set of every province**: coefficients, sowing offset, fertiliser factor, and its accuracy (d, r, nRMSE) |
| `final_parameters/R1_calibrated_parameters_by_country.csv` | The same, summarised per country |
| `final_parameters/R1_calibration_performance_by_country.csv` | Accuracy of the final run per country |
| `final_accuracy/validation_<scale>_<actual or detrended>.csv` | Accuracy of the final run at cell (`grid`), `province`, `country` and `domain` scale, against the actual and the detrended observed yields |
| `final_accuracy/phenology_province.csv` | Simulated anthesis and maturity per province |
| `final_accuracy/verification_vs_calibration.csv` | Final run against the calibration score of the same set (reproduction check) |

### `config/` and `data/`

Crop registry (`config/crops.csv`), coefficient ranges and sensitivities, DSSAT code tables, grid and management
templates. Observed yields are not included (`data/observations/` holds only the templates).

## Not in this repository (inputs)

| Input | Source | Where the scripts expect it |
|---|---|---|
| Grid and provinces | 2,359 cells of 0.5 degree, GADM admin-1 | `inputs/lookup/grid_admin_lookup.csv`, `inputs/project/<Crop>/grid_main.csv` |
| Weather, observed | W5E5, 1979-2019, DSSAT `.WTH` per cell | `inputs/weather/W5E5/` |
| Weather, scenarios | MIROC6 hist-nat and historicalssp245, 50 realizations, 1960-2020, cleaned (`scripts/miroc_weather_clean.sh`) | `/p/tmp/<you>/miroc_weather_clean/links/<scenario>/<realization>/` |
| Soils | ISRIC SoilGrids profiles converted to DSSAT | `inputs/soil/WAF.SOL` |
| Cultivars | DSSAT 4.8 genotype files | `inputs/genotype/*.CUL, *.ECO, *.SPE` |
| Sowing calendar | FAO crop calendar, ISIMIP, literature | `inputs/sowing/` |
| Observed yields | subnational yield statistics, de-duplicated and detrended | `inputs/obs/observations_dedup.csv`, `observations_dedup_detrended.csv` |
| Shapefiles | GADM West Africa | `shp/` |

`scripts/42_build_hpc_package.R` copies these into the cluster package.

## On the cluster (package `/p/tmp/<you>/dssat_wa`)

| Folder | Contents |
|---|---|
| `results/<Crop>/` | Calibration round 1: `summary_task<NNNN>_core<NN>.csv` (one row per run: coefficients and accuracy) and per-run tables in `grid/`, `subnational/`, `national/` |
| `results2/`, `calibration_db/lit*/` | Round 2 and the literature-constrained rounds (design and state per round) |
| `accuracy_database/<Crop>/<round>_run_accuracy.csv`, `<round>_run_province_accuracy.csv` | Accuracy of every run of every round, overall and per province (built by `scripts/96_build_data_index.R`) |
| `calibration_db/<Crop>_final_run_db.csv` | One row per province: the final set used by the final run and by every scenario |
| `results_finalrun/` | Final run on W5E5: `validation/` (cell-year simulated and observed yields, accuracy at every scale), `rasters_final/` |
| `results_scen_<label>/<scenario>/<realization>/<Crop>/<Crop>_simulated_grid_year.csv.gz` | Scenario yields, one table per scenario, realization and crop (columns include `GridID`, `Year`, `sim`, `PDOY`, `MDAP`) |
| `results_scen_<label>/rasters/realizations/<scenario>/<realization>/` | GeoTIFFs per realization and crop; ensemble mean, spread and differences in `rasters/` |
| `run_checks/` | Output of the last check (`tables.csv`, per-run summaries, effects) |
| `database_reports/` | Report databases and the master catalogue (below) |
| `DATA_INDEX/DATA_INDEX.xlsx` | What every folder holds, its path, and the number of files and subfolders; `all_file_paths.csv.gz` lists every file |

Scenario runs (`<label>`):

| Label | Run |
|---|---|
| `clean` | Standard: calibrated management, CO2 from the weather files (hist-nat 284.7 ppm; historical 316 to 414 ppm) |
| `clean_rice2` | Standard rice after the rice water-practice recalibration (use instead of `clean` for rice) |
| `co2_284` | Historical climate with CO2 fixed at 284 ppm |
| `adapt_irr`, `adapt_fert_L2`, `adapt_both_L2` | Supplemental irrigation, nitrogen at level L2, both |
| `sow_m20`, `sow_m10`, `sow_p10`, `sow_p20` | Sowing 20 and 10 days earlier, 10 and 20 days later |

Scenarios: `hist-nat` (natural forcing only), `historicalssp245` (historical forcing, SSP2-4.5 after 2014), `w5e5`
(observed weather, 1979-2017). Realizations `r1i1p1f1` to `r50i1p1f1`, sowing years 1960-2018.

## Report databases

Built by `scripts/98_build_report_database.R`:

```
database_reports/<run>/<Crop>/<Crop>_grid_year_<scenario>.csv.gz
```

Columns: `GridID, Yield, scenario, gcm, crop, year`. One row per cell, harvest year, scenario and realization
(`gcm` = `miroc6_<realization>` or `w5e5`); a failed season has yield 0. Where two seasons share a harvest year, the one
with the earlier sowing plus maturity is kept. Run `standard` combines `results_scen_clean`, rice from
`results_scen_clean_rice2` and W5E5 from the final run.

`database_reports/CATALOGUE.xlsx` (sheet `all_simulations`) lists every simulation table with its cluster path, its
raster folder and number of rasters, and the report database that contains it; sheet `overview` summarises per run,
scenario and crop. `database_summary.csv` gives rows, realizations, cells and years per database file.

Join cells to coordinates and provinces with `inputs/lookup/grid_admin_lookup.csv` (`GridID, lon, lat, country_shp,
region`).
