# Script index

Every script in this repository, grouped by pipeline stage. The description is the script's own first comment line; open the script for its usage line and options. Generated 2026-10-29.

On the cluster, `hpc/*.sh` and `hpc/*.sbatch` are deployed to `slurm/`, and `hpc/*.R` together with `scripts/*.R` to `scripts/` (see docs/HOW_TO_RUN.md).

## 0. Core R library (R/)

| Script | What it does |
|---|---|
| `R/calibration_setup.R` | Calibration setup: from a crop's coefficient_ranges + grid databases, generate
 |
| `R/coefficients.R` | Connect the genetic-coefficient database (data/coefficients/, built by |
| `R/config.R` | Load and normalise the YAML project configuration. |
| `R/crops.R` | Crop registry: maps a crop name to its DSSAT codes, run module, cultivar file |
| `R/cul_read.R` | Read every cultivar out of a DSSAT .CUL file: code, name, ecotype and all of
 |
| `R/cul_write.R` | Write ONE coefficient set into a copy of a crop's .CUL as a new cultivar, so a |
| `R/descriptions.R` | DSSAT column/variable descriptions, for the "descriptions" sheet of the |
| `R/dssat_codes.R` | DSSAT code database: parse DETAIL.CDE (the file DSSAT itself uses for the |
| `R/dssat_soil.R` | Convert an APSIM `soil_profile` (apsimx; ISRIC SoilGrids-derived) into a DSSAT |
| `R/filex.R` | Build a DSSAT experiment file (FileX) for one crop from the grid database. |
| `R/filex_batch.R` | Build multiple FileX (<= `chunk` treatments each) for a large grid database, |
| `R/filex_extract.R` | Extract inputs from an existing DSSAT FileX into grid-database columns. |
| `R/fixedwidth.R` | Helpers for reading and editing DSSAT fixed-width files. |
| `R/generate_inputs.R` | Generate the full per-crop input-database folder from a grid + options. |
| `R/genotype.R` | Edit DSSAT cultivar (.CUL) / ecotype (.ECO) coefficient files in place. |
| `R/grid_database.R` | Load and validate the grid input database (one row per grid cell x crop). |
| `R/grid_database_build.R` | Build a grid database (for FileX generation) AND an aligned observations file |
| `R/history.R` | Persist a validation history: one row per simulation with its parameter |
| `R/input_editor.R` | Grid Input Editor helpers: map-driven editing of the per-grid DSSAT input CSVs. |
| `R/management_db.R` | Build the full set of per-grid DSSAT input databases for one crop, with every |
| `R/metrics.R` | Goodness-of-fit statistics comparing simulated vs observed vectors. |
| `R/observations.R` | Load gridwise / trial observations. |
| `R/observations_prep.R` | Turn the combined West-Africa observed-yield table into a framework-ready |
| `R/outputs.R` | Parse DSSAT output files. |
| `R/phenology.R` | Phenology from Summary.OUT: emergence, anthesis, maturity and the durations |
| `R/pipeline.R` | Orchestrates the run -> validate -> (re-parameterise) -> run -> validate loop. |
| `R/rasterize_yield.R` | Write simulated crop yields to a GeoTIFF (single band = yield, kg/ha). |
| `R/run_grid.R` | Run the DSSAT crop model over a whole grid database and return simulated |
| `R/runner.R` | Stage inputs into a working directory and run the DSSAT CSM in batch mode. |
| `R/sampling.R` | Generate the parameter sets to simulate. |
| `R/soil.R` | Edit a single soil profile inside a DSSAT SOIL.SOL file. |
| `R/validate_scales.R` | Validate simulated vs observed yields at three scales: grid cell, region |
| `R/variety_cul.R` | Write the Excel varieties into a working DSSAT cultivar (.CUL) file, and read |
| `R/variety_screen.R` | Variety screening: run every variety of a crop across all grids ("each variety |

## A. Setup and single-site prototype

| Script | What it does |
|---|---|
| `scripts/00_install_deps.R` | Install the R packages this project needs. Run once. |
| `scripts/01_run_baseline.R` | Run the model ONCE with the current (unedited) cultivar/soil files and report |
| `scripts/02_calibrate.R` | Run the full automated loop: baseline + every sampled parameter set, logging a |
| `scripts/03_report.R` | Summarise a validation history: rank simulations by the objective and print |

## B. Experiment files, grid database, observations

| Script | What it does |
|---|---|
| `scripts/10_build_filex.R` | Generate DSSAT experiment files (FileX) and batch files from the grid |
| `scripts/11_seed_database.R` | Seed the grid database from existing DSSAT template FileX files (a check). |
| `scripts/12_prepare_observations.R` | Build a GridID-keyed observed-yield file for one crop from the combined |
| `scripts/13_build_grid_db_from_obs.R` | Build a per-crop grid database + aligned observations from the observed-yield |

## C. Coefficients, management, fertiliser and crop calendars

| Script | What it does |
|---|---|
| `scripts/20_extract_coefficients.R` | Extract the genetic-coefficient database from Variety_data.xlsx into two CSVs: |
| `scripts/21_screen_varieties.R` | Variety screening: run every known variety of a crop across the grids and |
| `scripts/22_build_management_db.R` | Generate fillable per-grid management databases from the shapefile grid names |
| `scripts/23_extract_codes.R` | Extract the DSSAT FileX pick-list codes from DETAIL.CDE into a shareable CSV |
| `scripts/24_apply_isimip_fertilizer.R` | Apply ISIMIP / GGCMI Phase 3 nitrogen application rates to the per-grid |
| `scripts/25_apply_isimip_histsoc_fertilizer.R` | Apply ISIMIP histsoc N fertilizer (LUH2 NetCDF) to the per-grid fertilizer |
| `scripts/26_map_isimip_fertilizer.R` | Map the ISIMIP histsoc N-fertilizer NetCDF over West Africa: median 1979-2014 |
| `scripts/27_extract_isimip_crop_calendar.R` | Extract sowing (planting) dates from the ISIMIP3b / GGCMI Phase 3 2015soc crop |
| `scripts/28_wire_planting_window.R` | Wire the ISIMIP 2015soc sowing dates into the per-grid inputs and build the
 |
| `scripts/29_master_sowing_table.R` | Master sowing-date table: one row per grid, ONE COLUMN PER CROP, so the sowing |

## D. Sowing windows, multi-year FileX, soils, local test runs

| Script | What it does |
|---|---|
| `scripts/30_run_and_rasterize.R` | Run the crop model over a grid database and write yields to a GeoTIFF. |
| `scripts/30_sowing_window_clean.R` | Sowing window sheet: SOWING DATE, FIRST DATE, LAST DATE per grid x crop,
 |
| `scripts/31_build_multiyear_filex.R` | Generate multi-year (seasonal) FileX for a crop into an output folder, WITHOUT |
| `scripts/31_combine_sowing_sources.R` | Combine the TWO independent sowing sources into one optimal set of sowing |
| `scripts/32_apply_fao_sowing_calendar.R` | APPLY UPDATED FAO SOWING CALENDAR (2026-09-28 request): merges the user's |
| `scripts/32_build_snx_all_crops.R` | Build seasonal-analysis FileX (.SNX) for every crop, from the per-grid input
 |
| `scripts/32_run_multiyear.R` | Run a multi-year (seasonal) simulation over the grid and write: |
| `scripts/33_build_dssat_soil.R` | Convert the per-grid APSIM soil profiles (soil/<GridID>.rds, apsimx
 |
| `scripts/34_run_snx_and_rasterize.R` | Run the seasonal (.SNX) simulations for every crop and write a yield raster. |
| `scripts/35_run_parallel_rasterize.R` | Run every crop's seasonal (.SNX) simulations IN PARALLEL and write yield
 |

## E. Calibration databases, sensitivity screens, cluster package build

| Script | What it does |
|---|---|
| `scripts/36_build_calibration_db.R` | Build the CALIBRATION DATABASE for each crop: one row per simulation the
 |
| `scripts/37_planting_details.R` | Make the PLANTING DETAILS explicit for every crop, and report them. |
| `scripts/38_planting_details_literature.R` | Set the PLANTING DETAILS from the peer-reviewed West African literature, |
| `scripts/39_run_calibration.R` | Run calibration rows from each crop's database and build the VALIDATION
 |
| `scripts/40_build_validation_lookups.R` | Build the two lookups the validation needs, once, so every calibration run |
| `scripts/40_setup_calibration.R` | Set up a calibration: generate coefficient combinations and one FileX folder |
| `scripts/41_diagnose.R` | Targeted diagnostics for the two crops whose baseline is badly biased.
 |
| `scripts/41_run_calibration.R` | Run every combination folder of a calibration and rank them against observed |
| `scripts/42_build_hpc_package.R` | Assemble the HPC migration package: every input, the calibration |
| `scripts/42_three_step_calibration.R` | Three-step calibration for one crop over ALL grids: |
| `scripts/43_smoke_test_new_params.R` | Smoke test for the 3 new sensitivity parameters (2026-07-22 request): |
| `scripts/44_build_sensitivity_test.R` | Build a one-factor-at-a-time SENSITIVITY TEST calibration_db per crop, for a |
| `scripts/45_build_full_permutation.R` | Build a FULL PERMUTATION (cartesian product) calibration_db per crop across |
| `scripts/46_merge_full_permutation.R` | Merge the full-permutation rows (scripts/45) into each crop's production |
| `scripts/47_biophysical_filter.R` | Biophysical PLAUSIBILITY filter for the full-permutation design (2026-07-29 |

## F. Calibration round 2 and regional validation

| Script | What it does |
|---|---|
| `scripts/48_detrend_observations.R` | De-trend the de-duplicated observed yields (Outputs/calibration/ |
| `scripts/48_second_round_refinement.R` | SECOND ROUND OF CALIBRATION (2026-08-25, simplified per explicit request |
| `scripts/49_build_round2_slurm.R` | Build SLURM job arrays for the SECOND-ROUND refinement (2026-09-30 |
| `scripts/50_classify_region_variance.R` | SPATIAL RESOLUTION CLASSIFICATION for round-2 calibration (2026-08-24 |
| `scripts/51_regional_validation_report.R` | VALIDATION REPORT, region OR country level (2026-08-25, generalized same |
| `scripts/52_plot_regional_maps.R` | VALIDATION MAPS, region OR country level (2026-08-25, generalized same day |
| `scripts/53_compare_rounds.R` | ROUND 1 vs ROUND 2 COMPARISON, per region per crop (2026-08-28 request): |
| `scripts/55_merge_round2_best.R` | MERGE ROUND-2 WINNERS (2026-09-30 request: "merge the best parameters |
| `scripts/56_finalize_round2.R` | FINALISE ROUND 2 (2026-10-04): decide, per region per crop, which run is the |
| `scripts/57_plot_round_comparison_maps.R` | ROUND 1 vs ROUND 2 COMPARISON MAPS (2026-10-06 request: "where can I get the |
| `scripts/58_collect_report_package.R` | COLLECT EVERYTHING NEEDED FOR REPORTING INTO ONE PACKAGE (2026-10-06 request: |
| `scripts/59_make_report_maps.R` | DRAW ALL THE REPORT MAPS LOCALLY (2026-10-06). Run on your PC against the |

## G. Climate indicators, climate-yield regression, observed vs simulated

| Script | What it does |
|---|---|
| `scripts/60_extract_climate_indicators.R` | CLIMATE INDICATORS FOR THE YIELD-vs-CLIMATE CHECK (2026-10-04). For every |
| `scripts/61_climate_yield_regression.R` | OBSERVED YIELD vs CLIMATE (2026-10-04): the independent data-quality check |
| `scripts/62_extract_final_sim_yields.R` | SIMULATED GRID-YEAR YIELDS OF THE FINAL WINNERS (2026-10-06). Run on the
 |
| `scripts/63_regional_climate_regression.R` | TWO REGIONAL YIELD-vs-CLIMATE REGRESSIONS: OBSERVED and SIMULATED (2026-10-06). |
| `scripts/64_observed_climate_regression.R` | OBSERVED YIELD vs OBSERVED CLIMATE, region-year level (2026-10-06). Runs |
| `scripts/65_observation_quality_assessment.R` | FITNESS-FOR-PURPOSE ASSESSMENT OF THE OBSERVED YIELDS (2026-10-06). Local, |
| `scripts/66_make_quality_report_assets.R` | FIGURES, TABLES AND KEY-NUMBER MACROS FOR THE OBSERVATION-QUALITY REPORT |
| `scripts/67_obs_vs_sim_comparison.R` | OBSERVED vs SIMULATED YIELD AGAINST CLIMATE (2026-10-06). Local. Same treatment |
| `scripts/68_make_comparison_report_assets.R` | FIGURES, TABLES AND NUMBER MACROS FOR THE OBSERVED-vs-SIMULATED REPORT (2026-10-06).
 |
| `scripts/69_plot_interannual_timeseries.R` | INTERANNUAL TIME SERIES, observed vs simulated, with the best-correlated climate |
| `scripts/70_extract_climate_indicators_v2.R` | CLIMATE INDICATORS v2 (2026-10-06): season totals, CROP-STAGE windows, CO2 and the |
| `scripts/71_obs_vs_sim_models_v2.R` | OBSERVED vs SIMULATED YIELD vs CLIMATE, version 2 (2026-10-06), following the review |
| `scripts/72_make_report_assets_v2.R` | FIGURES, TABLES, TIME SERIES AND NUMBER MACROS for the revised observed-vs-simulated report
 |

## H. Literature-range screening and final run

| Script | What it does |
|---|---|
| `scripts/73_literature_coefficient_screen.R` | LITERATURE PLAUSIBILITY OF THE GENETIC COEFFICIENTS (2026-10-06), independent
 |
| `scripts/74_best_within_literature_range.R` | BEST COEFFICIENT COMBINATION WITHIN THE LITERATURE RANGE (2026-10-06). |
| `scripts/75_literature_refine.R` | LITERATURE-CONSTRAINED MULTI-ROUND REFINEMENT (2026-10-06 request: "take best
 |
| `scripts/76_round2_within_range.R` | HOW MANY PROVINCES IMPROVED FROM ROUND 1 TO ROUND 2 WHILE STAYING INSIDE THE
 |
| `scripts/77_build_final_run.R` | FINAL PRODUCTION RUN, STEP 1: build the run database (2026-10-08).
 |
| `scripts/77_final_validation.R` | FINAL PRODUCTION RUN, STEP 3: validation metrics of the final simulation (2026-10-08). |
| `scripts/78_collect_final_package.R` | FINAL PRODUCTION RUN, STEP 4: compile everything into ONE folder for the local computer |

## I. Climate scenarios (MIROC6): rasters, diagnostics, repairs

| Script | What it does |
|---|---|
| `scripts/79_inspect_rasters.R` | INSPECT THE FINAL YIELD RASTERS (2026-10-08): what is in them, how many grid cells |
| `scripts/81_check_scenario_output.R` | CHECK THE SCENARIO ENSEMBLE OUTPUT (2026-10-11): one line per (scenario, realization, crop) file. |
| `scripts/82_scenario_rasters.R` | RASTERS FOR THE SCENARIO ENSEMBLE (2026-10-11, year handling fixed 2026-10-14). Reads the compact grid-year yield tables |
| `scripts/83_diagnose_scenario_failures.R` | WHY DO SOME SCENARIO RUNS FAIL? (2026-10-11) Compares the grid-year yield tables of two scenarios for the same |
| `scripts/84_compare_swap_subset.R` | CO2 SWAP TEST, SUBSET (2026-10-12): the swap run covers only a few provinces. Compares, on exactly those grid-years, |
| `scripts/85_summarize_one_province_test.R` | SUMMARY OF THE ONE-PROVINCE TEST (2026-10-13): per crop, the share of valid (yield > 0) seasons and the mean valid |
| `scripts/86_show_dssat_run.R` | WHAT DID DSSAT DO IN THIS RUN? (2026-10-13) Reads the files DSSAT left in a kept scratch directory (HPC_KEEP_SCRATCH=1): |
| `scripts/87_summarize_bisect.R` | WEATHER BISECT SUMMARY (2026-10-13): per weather variant, the share of valid (yield > 0) seasons and the mean valid |
| `scripts/88_scenario_yield_range.R` | YIELD RANGE OF THE MIROC SCENARIO SIMULATIONS (2026-10-14): per scenario and crop, how many seasons are valid, and the |
| `scripts/90_merge_repaired_run.R` | MERGE A REPAIRED PROVINCE RUN INTO A SCENARIO TABLE (2026-10-14). Replaces all rows of one run_id in an incomplete |

## J. FileX export, rice water practice, adaptation inputs, data index, checks

| Script | What it does |
|---|---|
| `hpc/96_build_data_index.R` | INDEX of all data on the cluster (nothing is copied or combined: every per-run file stays where it is) |
| `hpc/97_check_all_runs.R` | ONE CHECK OF ALL SCENARIO OUTCOMES (2026-10-26): are all tables there, are they complete and plausible, |
| `hpc/98_build_report_database.R` | REPORT DATABASES and the MASTER CATALOGUE of all scenario simulations (2026-10-28). |
| `scripts/91_export_filex.R` | EXPORT THE DSSAT EXPERIMENT FILES (FileX, .SNX) AND COEFFICIENT FILES (.CUL) OF A SET OF SIMULATIONS (2026-10-14). |
| `scripts/92_irrigation_recalibration.R` | IRRIGATION RECALIBRATION (2026-10-20 request: "recalibrate rice, rainfed and irrigated, and for every region choose the variant
 |
| `scripts/93_build_adaptation_inputs.R` | ADAPTATION INPUTS (2026-10-20): the phenology that places the supplemental irrigation events by crop stage. |
| `scripts/94_allocate_practice.R` | ALLOCATE THE WATER PRACTICE OF EACH PROVINCE (2026-10-23, request: "list all the practices and which has the lowest MAE in each province, allocate tha |
| `scripts/94b_collect_practice_evidence.R` | PRACTICE EVIDENCE (2026-10-23). Turns the single-scenario pilots (the same coefficient sets simulated under several water practices in each province,
 |
| `scripts/95_compare_calibrations.R` | COMPARE TWO ALLOCATED CALIBRATIONS PROVINCE BY PROVINCE (2026-10-24). Both must have been finalized (92_irrigation_recalibration.R finalize --variant= |
| `scripts/96_generate_inputs.R` | INPUT GENERATION (2026-12-14; menu steps 1 and 3): one ready-to-run folder per run (FileX, .CUL, WA.SOL, weather links, DSSATPRO, DSSBatch.v48), made by prepare_row() and stage_iteration() of hpc_common.R; nothing is run. Study area by country (--countries, --list-countries); cells of provinces without a set take the nearest covered cell's set (--fill=nearest, all 2,359 cells). --write-cells / --write-db: only the cells, or the run database, of the study area (menu steps 1 and 3). |

## K. Cluster jobs and submit scripts (hpc/ -> slurm/)

| Script | What it does |
|---|---|
| `tools/fresh_install.sh` | FRESH INSTALLATION (2026-12-15): deletes the clone, package and scratch folder of one site file (asks; keeps site files and weather), clones from GitHub, downloads or compiles the container, builds and checks the package. |
| `container/dssat_wa_source.def` | Apptainer recipe (2026-12-15) that compiles the runtime from source on the cluster: DSSAT 4.8 from github.com/DSSAT and R 4.3.2 with every package (same steps as container/Dockerfile). |
| `hpc/generate_inputs.sh` | INPUT GENERATION (2026-12-14; menu steps 1 and 3): writes every DSSAT input file of a set of runs and the batch files that run them (run_<Crop>.sbatch, submit_all.sh, run_local.sh, run_one.sh), with chosen parallel settings; here or as a SLURM job. Options --countries= (numbers or names), --list-countries, --fill=nearest|none. |
| `hpc/collect_filex_calibration.sh` | FILEX + CALIBRATION DATABASES FOR THE LOCAL COMPUTER (2026-10-14). Run on the CLUSTER. Builds one arranged folder: |
| `hpc/collect_scenario_package.sh` | COLLECT EVERYTHING FOR THE LOCAL COMPUTER IN ONE ARRANGED FOLDER (2026-10-14). Run on the CLUSTER after the scenario tables are |
| `hpc/hpc_benchmark_maize.R` | STANDALONE, INTERACTIVE timing benchmark for Maize -- run inside a `salloc` |
| `hpc/hpc_collect.R` | Merge the per-worker result files into one ranked table per crop, and report |
| `hpc/hpc_common.R` | Shared machinery for the HPC scripts. Sourced by hpc_run_iterations.R and |
| `hpc/hpc_export_yields_xlsx.R` | Run a handful of calibration rows in full and export the complete grid x year |
| `hpc/hpc_ranking.R` | Shared ranking/eligibility logic - used by BOTH hpc_collect.R (picks one |
| `hpc/hpc_rasterize_best.R` | Build rasters + region/country validation summaries per crop, straight from |
| `hpc/hpc_run_iterations.R` | SLURM ARRAY-TASK WORKER: run a slice of a crop's calibration database, one |
| `hpc/job_Cassava.sbatch` | Cassava: 80 nodes dedicated to this crop, 166 array tasks chaining |
| `hpc/job_Maize.sbatch` | Maize: 5 nodes dedicated to this crop, 25 array tasks chaining |
| `hpc/job_PearlMillet.sbatch` | PearlMillet: 6 nodes dedicated to this crop, 30 array tasks chaining |
| `hpc/job_Rice.sbatch` | Rice: 5 nodes dedicated to this crop, 23 array tasks chaining |
| `hpc/job_Sorghum.sbatch` | Sorghum: 4 nodes dedicated to this crop, 19 array tasks chaining |
| `hpc/job_check_all.sbatch` | CHECK OF ALL SCENARIO OUTCOMES (2026-10-26): scripts/97_check_all_runs.R (report in logs/check_all_<job>.out, tables in run_checks/) |
| `hpc/job_data_index.sbatch` | DATA INDEX (2026-10-26): scripts/96_build_data_index.R with the arguments in INDEX_ARGS |
| `hpc/job_final_post.sbatch` | FINAL PRODUCTION RUN, after the simulations: rasters, validation metrics, then the package. |
| `hpc/job_final_run.sbatch` | FINAL PRODUCTION RUN (2026-10-08): ONE ARRAY TASK PER CROP. Each task simulates every |
| `hpc/job_miroc_clean.sbatch` | MIROC ensemble, cleaning step (2026-10-13): ONE ARRAY TASK = ONE (scenario, realization) folder of 2,359 weather files. |
| `hpc/job_miroc_links.sbatch` | Step 1 of the MIROC ensemble run (2026-10-11): audit every weather file (first and last date) and build the |
| `hpc/job_rasters.sbatch` | terra (used only here, by hpc_rasterize_best.R) needs GDAL/PROJ/SQLite3/ |
| `hpc/job_rasters_array.sbatch` | ONE ARRAY TASK PER (MODE, CROP) so the raster work runs in parallel instead |
| `hpc/job_report_db.sbatch` | REPORT DATABASES + MASTER CATALOGUE (2026-10-28): scripts/98_build_report_database.R (log logs/report_db_<job>.out) |
| `hpc/job_scenario.sbatch` | SCENARIO ENSEMBLE RUN (2026-10-11): ONE ARRAY TASK = ONE (scenario, realization, crop). |
| `hpc/job_scenario_rasters.sbatch` | MIROC ensemble, last step (2026-10-11): rasters and ensemble products from the finished simulation array |
| `hpc/job_sowing_test.sbatch` | run_sowing_test_parallel.sh sources slurm/config.env and loads R_MODULE/ |
| `hpc/lit_reset.sh` | CLEAN START of the literature-constrained rounds (2026-10-07). Moves the old |
| `hpc/repair_few_grids.sh` | REPAIR ALL SHORT TABLES FOUND BY THE CHECK (2026-10-28). Reads run_checks/tables.csv (scripts/97_check_all_runs.R), takes every |
| `hpc/repair_incomplete_runs.sh` | REPAIR INCOMPLETE SCENARIO TABLES (2026-10-14), direct R, no sbatch. Six Cassava tables of the MIROC ensemble lost cells because |
| `hpc/repro_one_run.sh` | REPRODUCE ONE PROVINCE RUN, DIRECT R, NO SBATCH (2026-10-14). Six Cassava tasks of the MIROC ensemble lost cells in the same |
| `hpc/run_allocated_calibration.sh` | ALLOCATED-PRACTICE CALIBRATION, ONE COMMAND (2026-10-23). Every province keeps ONE water practice (the one with the lowest MAE in the practice screeni |
| `hpc/run_irrigation_recalibration.sh` | RICE RECALIBRATION, RAINFED AND IRRIGATED, ONE COMMAND (2026-10-20). For every province the irrigated variant is calibrated from the |
| `hpc/run_lit_rounds.sh` | LITERATURE-CONSTRAINED REFINEMENT, ALL ROUNDS IN ONE GO (2026-10-06). |
| `hpc/stop_scenario_run.sh` | STOP AND REMOVE ONE SCENARIO RUN (2026-10-26; written to replace the 380 ppm CO2 run by 284 ppm). |
| `hpc/submit_adaptation.sh` | ADAPTATION MEASURES: SUPPLEMENTAL IRRIGATION AND FERTILIZER FOR ALL GRIDS (2026-10-20). Runs W5E5, historical and hist-nat with the |
| `hpc/submit_all.sh` | Submit all five crop arrays (the '5 computers') - each already has its own |
| `hpc/submit_check_all.sh` | Submit the check of all scenario outcomes (scripts/97_check_all_runs.R). Report: logs/check_all_<job>.out; tables: run_checks/. |
| `hpc/submit_co2_sensitivity.sh` | CO2 SENSITIVITY RUN (2026-10-20; --ppm added 2026-10-26, default 284 ppm = the hist-nat level). Reruns ALL experiments at ONE |
| `hpc/submit_data_index.sh` | Submit the data index job (scripts/96_build_data_index.R). Options are passed on, for example: |
| `hpc/submit_final_run.sh` | FINAL PRODUCTION RUN (2026-10-08): build the one-run-per-province database from the |
| `hpc/submit_miroc_all.sh` | MIROC ENSEMBLE, ONE COMMAND (2026-10-11, cleaning step added 2026-10-13): hist-nat and historicalssp245, all realizations, all crops. |
| `hpc/submit_rasters.sh` | Submit the raster / simulated-yield jobs as a SLURM array (one task per mode x |
| `hpc/submit_report_db.sh` | Submit the report databases + master catalogue job (scripts/98_build_report_database.R). Options are passed on, e.g. --force. |
| `hpc/submit_scenarios.sh` | SCENARIO ENSEMBLE RUN (2026-10-11): build the task list and submit one SLURM array. |
| `hpc/submit_sowing_shift.sh` | SOWING-DATE ANALYSIS (2026-10-26): every province is simulated with its CALIBRATED coefficients and management, but with the |
| `hpc/submit_sowing_test.sh` | Fill in account/partition and submit job_sowing_test.sbatch - separate |
| `hpc/sync_scripts_to_cluster.sh` | Copy ALL scripts (scripts/, slurm/ job files, transfer/) from the local package |
| `hpc/test_one_province_per_crop.sh` | ONE-PROVINCE TEST PER CROP (2026-10-13), direct R, no sbatch, one core per crop. |
| `hpc/test_weather_bisect.sh` | WEATHER BISECT (2026-10-13), direct R, no sbatch. Finds WHICH weather column makes DSSAT return zero yield on the |

## L. Post-processing: report databases (laptop)

| Script | What it does |
|---|---|
| `postprocessing/report_database/00_config.R` | the only place with paths and labels. Sourced by the other scripts. |
| `postprocessing/report_database/01_build_database.R` | the yield database in the agreed table format.
 |
| `postprocessing/report_database/02_build_rasters.R` | rasters in the same file structure as the W5E5 final run. |
| `postprocessing/report_database/03_check_transfer.R` | checks the transfer folder against the sources and writes |

## M. Post-processing: report analysis and figures (laptop)

| Script | What it does |
|---|---|
| `postprocessing/report_analysis/R1_00_config.R` | R1_00_config.R - paths and constants shared by the Report 1 scripts (R1_*.R). |
| `postprocessing/report_analysis/R1_01_climate_indicators.R` | R1_01_climate_indicators.R - growing-season climate indicators for every grid cell, crop and harvest year |
| `postprocessing/report_analysis/R1_02_climate_vs_yield.R` | R1_02_climate_vs_yield.R - Results 1 of Report 1: how much of the observed AND the simulated yield is explained
 |
| `postprocessing/report_analysis/R1_03_numbers_for_report.R` | R1_03_numbers_for_report.R - turns the outputs of R1_02, R1_04 and R1_05 into LaTeX macros (numbers_r1.tex) so that
 |
| `postprocessing/report_analysis/R1_04_country_timeseries.R` | R1_04_country_timeseries.R - Results 2 of Report 1: interannual variability of reported, FAOSTAT and simulated yield, |
| `postprocessing/report_analysis/R1_05_cell_metrics_maps.R` | R1_05_cell_metrics_maps.R - Supplementary figure of Report 1: grid-cell agreement between simulated and observed yield.
 |
| `postprocessing/report_analysis/R1_06_faostat_yields.R` | R1_06_faostat_yields.R - extracts country-level FAOSTAT crop yields for the 16 West African countries and the five crops.
 |
| `postprocessing/report_analysis/R1_07_mean_yield_maps_boxplot.R` | R1_07_mean_yield_maps_boxplot.R - Results of Report 1: spatial distribution of the mean observed (reported) and simulated |
| `postprocessing/report_analysis/R1_08_calibrated_parameters.R` | R1_08_calibrated_parameters.R - calibrated coefficients by country and crop (Results of Report 1).
 |
| `postprocessing/report_analysis/R1_09_simulated_rasters_all_cells.R` | R1_09_simulated_rasters_all_cells.R - Results of Report 1: simulated mean yield for ALL grid cells of West Africa, irrespective
 |
| `postprocessing/report_analysis/R1_10_grid_significance.R` | R1_10_grid_significance.R - spatial distribution of the significance of the yield-weather relationship at grid level (Report 1).
 |
| `postprocessing/report_analysis/R2_00_config.R` | R2_00_config.R - paths and constants for the Report 2 scripts (R2_*.R): factual (MIROC historical + ssp245) against |
| `postprocessing/report_analysis/R2_01_ensemble_statistics.R` | R2_01_ensemble_statistics.R - factual (historical + ssp245) against counterfactual (hist-nat) yield, MIROC, 50 realizations each.
 |
| `postprocessing/report_analysis/R2_02_figures.R` | R2_02_figures.R - figures and tables of Report 2 (factual against counterfactual yield). Run after R2_01. |
| `postprocessing/report_analysis/R2_03_numbers_for_report.R` | R2_03_numbers_for_report.R - turns the outputs of R2_01 into LaTeX macros (tables/numbers_r2.tex) so that every number in the |
| `postprocessing/report_analysis/R2_04_agreement.R` | R2_04_agreement.R - agreement between the W5E5 simulation (Report 1 final run) and the factual MIROC6 ensemble (historical + SSP2-4.5), |
| `postprocessing/report_analysis/R2_05_probability_maps.R` | R2_05_probability_maps.R - probability distribution of seasonal yield, factual against counterfactual (MIROC6, 50 + 50 realizations).
 |
| `postprocessing/report_analysis/R2_06_yield_distribution.R` | R2_06_yield_distribution.R - distribution of seasonal yield in kg/ha, factual against counterfactual, recent period (1990-2018),
 |
| `postprocessing/report_analysis/R2_07_country_distribution.R` | R2_07_country_distribution.R - distribution of seasonal yield (kg/ha) by country, factual against counterfactual, recent period (1990-2018), |

## N. Helpers, tests and diagnostics

| Script | What it does |
|---|---|
| `scripts/build_default_ranges.R` | Build the DEFAULT genetic-coefficient range database for ALL DSSAT crops by |
| `scripts/diag_round2_no_winner.R` |  |
| `scripts/extract_region_best.R` | EXTRACT ONE REGION'S ROUND-2 WINNER (2026-09-30 request: "do simulation and |
| `scripts/miroc_co2_swap.sh` | WEATHER COLUMN SWAP TEST (2026-10-11, generalized 2026-10-13): copy one realization of a scenario's weather files, |
| `scripts/miroc_weather_audit_link.sh` | MIROC WEATHER ENSEMBLE: audit the files and build DSSAT-style names (2026-10-11). |
| `scripts/miroc_weather_clean.sh` | MIROC WEATHER CLEANING (2026-10-13). DSSAT ends a season at the first invalid weather value, and the hist-nat files hold |
| `scripts/miroc_weather_scan_values.sh` | WEATHER VALUE AND FORMAT SCAN (2026-10-13). The first audit checked dates and structure only. DSSAT then ended every hist-nat |
| `scripts/obs_prep_helpers.R` | OBSERVATION PREPARATION SHARED BY 65 AND 67 (2026-10-06). |
| `scripts/package_input_editor.R` | Assemble a SELF-CONTAINED, shareable copy of the map-based input editor so a |
| `scripts/run_regional_maps.sh` | Generates the 6-panel validation map (r/d/MAE/NSE + grid-scale obs/sim |
| `scripts/run_sowing_test.sh` | END-TO-END TEST for the updated FAO sowing calendar (2026-09-28 request): |
| `scripts/run_sowing_test_parallel.sh` | PARALLEL variant of run_sowing_test.sh (2026-09-28 request: "run one |
| `scripts/setup_project.R` | setup_project.R  --  build a full DSSAT calibration project FROM SCRATCH. |
| `scripts/test_sowing_calendar.R` | FAST SANITY CHECK for the updated FAO sowing calendar (2026-09-28 request) - |
| `scripts/verify_sowing_in_summary.R` | REAL end-to-end check for the updated FAO sowing calendar (2026-09-28 |
