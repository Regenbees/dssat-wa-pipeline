#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-08 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_final_post.sbatch
# =============================================================================
#SBATCH --job-name=dssat_finalpost
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --qos=short
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=4
#SBATCH --mem=48G
#SBATCH --time=04:00:00
#SBATCH --output=/p/tmp/ponraj/dssat_wa/logs/finalpost_%j.out
#SBATCH --error=/p/tmp/ponraj/dssat_wa/logs/finalpost_%j.err
#
# FINAL PRODUCTION RUN, after the simulations: rasters, validation metrics, then the package.
#   1. rasters      hpc_rasterize_best.R --by=final with FINAL_TABLE=finalrun   -> results_finalrun/rasters_final/<Crop>/
#   2. validation   77_final_validation.R                                       -> results_finalrun/validation/
#   3. package      78_collect_final_package.R                                  -> final_package/ and final_package.tar.gz
# Always run for ALL crops together: step 3 rebuilds the package folder from scratch.

set -uo pipefail
source "/p/tmp/ponraj/dssat_wa/slurm/config.env"
module load "$R_MODULE" "$GDAL_MODULE" "$PROJ_MODULE" "$SQLITE_MODULE" "$GEOS_MODULE"
export R_LIBS_USER="${R_LIBS_USER:-$HOME/R/library}"
cd "$PKG_ROOT"
export RESULTS_DIR=results_finalrun
CROPS="${FINAL_CROPS:-Maize,Rice,Cassava,PearlMillet,Sorghum}"
IFS=',' read -ra CL <<< "$CROPS"

echo "=== 1/3 rasters ($(date '+%F %T')) ==="
for c in "${CL[@]}"; do
  if [[ ! -d "results_finalrun/$c/summary_out" ]]; then echo "WARNING: no simulation output for $c (results_finalrun/$c/summary_out) - skipping its rasters"; continue; fi
  FINAL_TABLE=finalrun $R_BIN scripts/hpc_rasterize_best.R "$c" --by=final || echo "WARNING: rasters failed for $c"
done
echo "=== 1b/3 raster inspection ($(date '+%F %T')) ==="
$R_BIN scripts/79_inspect_rasters.R results_finalrun/rasters_final --png || echo "WARNING: raster inspection reported an error"
echo "=== 2/3 validation ($(date '+%F %T')) ==="
$R_BIN scripts/77_final_validation.R . "$CROPS" || echo "WARNING: validation reported an error"
echo "=== 3/3 package ($(date '+%F %T')) ==="
$R_BIN scripts/78_collect_final_package.R . "$CROPS" || echo "WARNING: packaging reported an error"
echo "=== finished $(date '+%F %T') - copy final_package.tar.gz (or the final_package folder) to your PC ==="
