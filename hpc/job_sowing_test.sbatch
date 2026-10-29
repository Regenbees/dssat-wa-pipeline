#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_sowing_test.sbatch
# =============================================================================
#SBATCH --job-name=dssat_sowing_test
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --qos=short                 # 6h comfortably fits short QOS's 24h limit
#SBATCH --nodes=1
#SBATCH --cpus-per-task=28          # 4 x 1 core (fast crops) + 24 cores (Cassava chunk-parallel)
#SBATCH --time=06:00:00
#SBATCH --output=/p/tmp/ponraj/dssat_wa/logs/sowing_test_%j.out
#SBATCH --error=/p/tmp/ponraj/dssat_wa/logs/sowing_test_%j.err

set -euo pipefail
cd "/p/tmp/ponraj/dssat_wa"

# run_sowing_test_parallel.sh sources slurm/config.env and loads R_MODULE/
# DSSAT_MODULE itself (same as if run interactively) - nothing else needed
# here. Its own per-crop logs (logs/sowing_test_<Crop>.log) are separate
# from this job's own #SBATCH --output/--error above.
bash scripts/run_sowing_test_parallel.sh
