#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_PearlMillet.sbatch
# =============================================================================
#SBATCH --job-name=dssat_pearlmillet
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --qos=short                 # 4h comfortably fits short QOS's 24h limit
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=1
#SBATCH --cpus-per-task=100
#SBATCH --time=04:00:00
#SBATCH --array=1-30%6
#SBATCH --output=/p/tmp/ponraj/dssat_wa/logs/PearlMillet_%A_%a.out
#SBATCH --error=/p/tmp/ponraj/dssat_wa/logs/PearlMillet_%A_%a.err

set -euo pipefail
source "/p/tmp/ponraj/dssat_wa/slurm/config.env"
module load "$R_MODULE"
module load "$DSSAT_MODULE"   # dscsm048 needs its runtime libs, same as at build time
cd "$PKG_ROOT"

# PearlMillet: 6 nodes dedicated to this crop, 30 array tasks chaining
# through 394 rows each (4h/task cap, ~2.1h actually needed) - 6 of them run at once.
$R_BIN scripts/hpc_run_iterations.R PearlMillet \
    --task=$SLURM_ARRAY_TASK_ID \
    --runs-per-task=394 \
    --cores=${SLURM_CPUS_PER_TASK:-100}
