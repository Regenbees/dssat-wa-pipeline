#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_Sorghum.sbatch
# =============================================================================
#SBATCH --job-name=dssat_sorghum
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=1
#SBATCH --cpus-per-task=100
#SBATCH --time=04:00:00
#SBATCH --array=1-19%4
#SBATCH --output=logs/Sorghum_%A_%a.out
#SBATCH --error=logs/Sorghum_%A_%a.err

set -euo pipefail
source "${SLURM_SUBMIT_DIR:-.}/slurm/config.env"
load_modules "$R_MODULE"
load_modules "$DSSAT_MODULE"   # dscsm048 needs its runtime libs, same as at build time
cd "$PKG_ROOT"

# Sorghum: 4 nodes dedicated to this crop, 19 array tasks chaining
# through 382 rows each (4h/task cap, ~2.1h actually needed) - 4 of them run at once.
$R_BIN scripts/hpc_run_iterations.R Sorghum \
    --task=$SLURM_ARRAY_TASK_ID \
    --runs-per-task=382 \
    --cores=${SLURM_CPUS_PER_TASK:-100}
