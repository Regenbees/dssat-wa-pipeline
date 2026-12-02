#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-09-28 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/run_regional_maps.sh
# =============================================================================
# Generates the 6-panel validation map (r/d/MAE/NSE + grid-scale obs/sim
# yield) for every crop, region level - run directly from the PACKAGE ROOT
# on the cluster (not via sbatch: this is a few minutes of plotting, not a
# compute job). Loads exactly the modules 52_plot_regional_maps.R needs
# (sf's compiled dependencies + the newer libstdc++ Rcpp/sf need) on top of
# whatever a fresh login shell already has. Runs 51_regional_validation_
# report.R first - 52 reads its <Crop>_region_validation_top10.csv output,
# so this script is self-contained rather than assuming 51 was already run.
#
#   cd <PKG_ROOT>   (PKG_ROOT of slurm/config.env)
#   bash scripts/run_regional_maps.sh
set -euo pipefail

source slurm/config.env

load_modules "$R_MODULE"
load_modules "$GDAL_MODULE" "$PROJ_MODULE" "$SQLITE_MODULE" "$GEOS_MODULE"
load_modules "${UDUNITS_MODULE:-}"          # udunits for the R package units (sf); UDUNITS_MODULE in slurm/config.env
load_modules "$DSSAT_MODULE"   # newer gcc's libstdc++ - Rcpp/sf need CXXABI_1.3.15

cd "$PKG_ROOT"
Rscript scripts/51_regional_validation_report.R . --level=region
Rscript scripts/52_plot_regional_maps.R . --level=region

echo "maps written to $PKG_ROOT/results/maps/ - copy them back with:"
echo "  scp $(whoami)@hpc.pik-potsdam.de:'$PKG_ROOT/results/maps/*.png' <local_dir>/"
