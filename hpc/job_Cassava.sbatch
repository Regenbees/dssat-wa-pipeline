#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_Cassava.sbatch
# =============================================================================
#SBATCH --job-name=dssat_cassava
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --qos=short                 # 7h comfortably fits short QOS's 24h limit
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=1
#SBATCH --cpus-per-task=100
#SBATCH --time=07:00:00
#SBATCH --array=1-166%80
#SBATCH --output=/p/tmp/ponraj/dssat_wa/logs/Cassava_%A_%a.out
#SBATCH --error=/p/tmp/ponraj/dssat_wa/logs/Cassava_%A_%a.err

set -euo pipefail
source "/p/tmp/ponraj/dssat_wa/slurm/config.env"
module load "$R_MODULE"
module load "$DSSAT_MODULE"   # dscsm048 needs its runtime libs, same as at build time
cd "$PKG_ROOT"

# Cassava: 80 nodes dedicated to this crop, 166 array tasks chaining
# through 100 rows each (7h/task cap, ~5.1h actually needed) - 80 of them run at once.
$R_BIN scripts/hpc_run_iterations.R Cassava \
    --task=$SLURM_ARRAY_TASK_ID \
    --runs-per-task=100 \
    --cores=${SLURM_CPUS_PER_TASK:-100}
