#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-11 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_scenario_rasters.sbatch
# =============================================================================
#SBATCH --job-name=miroc_rasters
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --qos=short
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=4
#SBATCH --mem=48G
#SBATCH --time=04:00:00
#SBATCH --output=/p/tmp/ponraj/dssat_wa/logs/miroc_rasters_%j.out
#SBATCH --error=/p/tmp/ponraj/dssat_wa/logs/miroc_rasters_%j.err
#
# MIROC ensemble, last step (2026-10-11): rasters and ensemble products from the finished simulation array
# (scripts/82_scenario_rasters.R), then the output check (81_check_scenario_output.R).
# Starts after the simulation array has ended (successfully or not); tasks that failed simply have no file and
# are listed by the check - resubmit slurm/submit_miroc_all.sh to run them and then rerun this job.
set -uo pipefail
source "/p/tmp/ponraj/dssat_wa/slurm/config.env"
module load "$R_MODULE" "$GDAL_MODULE" "$PROJ_MODULE" "$SQLITE_MODULE" "$GEOS_MODULE"
export R_LIBS_USER="${R_LIBS_USER:-$HOME/R/library}"
cd "$PKG_ROOT"
OUT="${SCEN_OUT:-results_scen}"
echo "=== rasters from $OUT $(date '+%F %T') ==="
$R_BIN scripts/82_scenario_rasters.R . "$OUT"
echo "=== output check $(date '+%F %T') ==="
$R_BIN scripts/81_check_scenario_output.R . "$OUT" | tail -25
echo "=== finished $(date '+%F %T'): rasters in $OUT/rasters ==="
