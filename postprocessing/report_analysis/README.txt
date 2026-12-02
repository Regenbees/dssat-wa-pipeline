SCRIPTS FOR REPORT 1 (calibration and validation): CLIMATE INDICATORS AND OBSERVED YIELD
=========================================================================================
Run in this order with R 4.4.3 (Rscript). Paths are set in R1_00_config.R (override with environment variables).

  R1_00_config.R                  paths and constants
  R1_01_climate_indicators.R      season and stage climate indicators per grid cell, crop and harvest year, 1979-2017
                                  (adapted from dssat-autocal/scripts/70_extract_climate_indicators_v2.R; stage windows from
                                  the phenology of the final simulation). Output: results_report1/climate/<Crop>_climate_indicators.csv
  R1_02_climate_vs_yield.R        screening of the observed yield (raw zeros dropped BEFORE detrending), province-year means,
                                  Model A (actual yield ~ actual climate) and Model B (detrended yield ~ climate anomalies,
                                  province fixed effects) per country and crop. Output: results_report1/R1_*.csv and the
                                  LaTeX table bodies for the report
  R1_03_numbers_for_report.R      macros (numbers_r1.tex) so that numbers in the report text come from the tables

Inputs read: 5_w5e5_final_run/simulation/<Crop>/<Crop>_grid_year_sim_obs.csv (phenology), 6_inputs/observations_dedup_detrended.csv,
6_inputs/sowing_window_fao_2026.csv, transfer/lookup/grid_lookup.csv, and the W5E5 weather files and grid_main.csv in hpc_pik/inputs.
Outputs are written to transfer/results_report1 and to reports/Report 1/tables.

Added for Results 2 and the supplementary maps (run after R1_02):
  R1_04_country_timeseries.R      country and West Africa series of observed and simulated actual yield, r, d, nRMSE,
                                  one figure per crop (figures/R1_fig_timeseries_<Crop>.pdf)
  R1_05_cell_metrics_maps.R       d, r, nRMSE per grid cell (cells with >= 8 matched years), 15-panel map figure
Run R1_03_numbers_for_report.R last, after R1_02, R1_04 and R1_05. R1_02 now fits the observed AND the simulated (final run)
yield on the same matched cell-years and writes the matched table results_report1/matched/<Crop>_cell_year.csv.

SCRIPTS FOR REPORT 2 (factual and counterfactual simulated yield, MIROC6 historical + SSP2-4.5 against hist-nat)
================================================================================================================
Run in this order with R 4.4.3 (Rscript). R2_00_config.R sources R1_00_config.R.

  R2_00_config.R                  paths, periods (early 1961-1989, recent 1990-2018), productive-grid thresholds
  R2_01_ensemble_statistics.R     per crop: per-grid ensemble means, Welch t test over 50 + 50 realization means, failure and
                                  low-yield frequency, CV; domain time series; country means with bootstrap interval;
                                  factual ensemble against the W5E5 run. Reads transfer/database/<Crop>/<Crop>_grid_year_{historical,hist-nat}.csv,
                                  writes transfer/results_report2/*.csv
  R2_02_figures.R                 maps (mean, difference with significance, absolute difference, low-yield ratio), time series,
                                  country figure, and the LaTeX table bodies (reports/Report 2/figures and tables)
  R2_03_numbers_for_report.R      macros (reports/Report 2/tables/numbers_r2.tex) so that numbers in the text come from the tables
  R2_04_agreement.R               agreement of the W5E5 simulation with the factual ensemble mean (all 50 realizations), 1979-2017: grid means,
                                  domain series, r, d, bias; figures R2_fig_agreement_scatter.png and R2_fig_agreement_timeseries.pdf
  R2_05_probability_maps.R        per grid probability of seasons below the counterfactual P10, above the median and above P90 (factual and
                                  counterfactual), maps of the change in percentage points and pooled distribution of relative yield
  (run R2_03 last, after R2_04 and R2_05)
  R2_06_yield_distribution.R      distribution of seasonal yield in kg/ha (kernel smoothed, pooled over productive grids, realizations, seasons)
  R2_07_country_distribution.R    seasonal yield distribution (kg/ha) by country, one figure per crop (supplement)

UPDATE 2026-10-25: RICE PART OF REPORT 1 RERUN ON THE MACBOOK (Report1_v13)
============================================================================
Rice was recalibrated with a water practice per province (bunds, supplement, flood; hybrid table) and the rice W5E5 final run
was redone on 2026-10-24. Report 1 was regenerated for rice with the scripts above, unchanged, on the MacBook (R 4.5.2):
  - paths through environment variables (WA_PKG_ROOT, WA_HPC_ROOT, WA_REPORT_TABLES, WA_REPORT_FIGURES, LANG=en_US.UTF-8)
    pointing to a staging folder: 5_w5e5_final_run/simulation/<Crop>/<Crop>_grid_year_sim_obs.csv = the final_package validation
    files (rice new, other crops unchanged), 6_inputs = hpc_pik/inputs/obs + sowing, shp = PIK_Crop_Modeling/shp,
    HPC_ROOT = hpc_pik (W5E5 weather);
  - R1_01 was NOT rerun: the regressions use only season indicators, which do not depend on the simulated phenology;
  - R1_08: rice from final_package/calibration (Rice_final_parameters_per_province.csv, Rice_final_run_database.csv); the other
    crops were rebuilt from the v12 R1_calibrated_parameters_by_unit.csv and reproduce v12 exactly;
  - R1_09: rice mean raster from final_package/rasters/Rice/Rice_yield_mean.tif (transfer/rasters/w5e5 still holds the OLD rice);
  - order: R1_02, R1_04, R1_05, R1_07, R1_08, R1_09, R1_10, R1_03.
Checks: maize, cassava and pearl millet reproduce v12 (differences < 1e-8); every changed table cell is a rice column. Sorghum keeps
2 more observations on the Mac (Bono East, Ghana, 2011 and 2012, both exactly 1000 kg/ha, at a screening boundary that R 4.5 treats
differently from R 4.4); no printed sorghum number changes, and the macro ScreenKept was set back to the v12 value 128,225.
Build on the Mac: build.sh uses pdflatex of TeX Live (BasicTeX + `tlmgr --usermode install sfmath siunitx helvetic`).

SCRIPTS FOR REPORTS 3, 4 AND 5 (CO2, adaptation and sowing dates, automatic sowing)
===================================================================================
Run from this folder with LANG=en_US.UTF-8 (Rscript). Every folder is set in RW_00_config.R and can be overridden:
  WA_BASE          folder that holds CLIMAKID_PIK/ and PIK_Crop_Modeling/ (default: your home folder)
  WA_DB            report databases copied from the cluster (database_reports/, default ~/ClusterSync/database_reports)
  WA_TRANSFER      CLIMAKID_PIK/WA_simulations/transfer (grid lookup, shapes)      WA_SHP  West Africa shapefile
  WA_WORK          reports working folder (summaries/, figures_review/, tables/, reports/Report N/)
  WA_AUTOSOW_DATA  Report 5 data written on the cluster by scripts/98e_autosow_report_data.R (default ~/ClusterSync/autosow_report_data)

  RW_00_config.R              paths, periods, labels, colours, map helpers
  RW_01_summaries.R           compact summaries of every report database (about 6 minutes)
  RW_30_report3_co2.R         Report 3: hist-nat, historical and historicalLowCO2
  RW_40_report4_adaptation.R  Report 4: irrigation, nitrogen, both, sowing-date shifts
  RW_50_slide_maps.R          slide versions of the maps (WA_FONT="Google Sans" WA_FIG_PREFIX="gs_")
  RW_60_numbers.R             number macros numbers_r3.tex, numbers_r4.tex
  RW_70_sowing_maps.R         sowing-date maps of an automatic-sowing run (WA_SOW_RUN=autosow_std | adapt_autosow)
  RW_80_report5_autosow.R     Report 5: windows, settings, sowing dates, climate shift, accuracy, factual vs counterfactual,
                              adaptation; figures, tables and numbers_r5.tex straight into reports/Report 5/
