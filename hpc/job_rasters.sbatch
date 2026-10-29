#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_rasters.sbatch
# =============================================================================
#SBATCH --job-name=dssat_rasters
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --qos=short                 # 4h comfortably fits short QOS's 24h limit
#SBATCH --nodes=1
#SBATCH --cpus-per-task=100
#SBATCH --time=04:00:00
#SBATCH --output=/p/tmp/ponraj/dssat_wa/logs/rasters_%j.out
#SBATCH --error=/p/tmp/ponraj/dssat_wa/logs/rasters_%j.err

set -euo pipefail
source "/p/tmp/ponraj/dssat_wa/slurm/config.env"
module load "$R_MODULE" "$GDAL_MODULE" "$PROJ_MODULE" "$SQLITE_MODULE" "$GEOS_MODULE"
# terra (used only here, by hpc_rasterize_best.R) needs GDAL/PROJ/SQLite3/
# GEOS at RUNTIME, not just to install - the module loads above cover it
# (confirmed real modules exist on this cluster, unlike Levante, which
# needed hand-wired GDAL_HOME/PROJ_LIB/LD_LIBRARY_PATH instead).
cd "$PKG_ROOT"

# rank the finished calibration, then rasterise the winner for every year -
# reads the archived Summary.OUT that hpc_run_iterations.R already saved for
# every iteration (results/<Crop>/summary_out/<run_id>/), NO DSSAT re-run,
# so DSSAT_MODULE does not need to be loaded here.
$R_BIN scripts/hpc_collect.R
$R_BIN scripts/hpc_rasterize_best.R
