#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_sowing_test.sh
# =============================================================================
# Fill in account/partition and submit job_sowing_test.sbatch - separate
# from submit_all.sh since this is a one-off go/no-go check, not part of
# the production chain. Usage: bash slurm/submit_sowing_test.sh
set -euo pipefail
cd "$(dirname "$0")"
source ./config.env
sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' \
    job_sowing_test.sbatch > .job_sowing_test.tmp
ID=$(sbatch --parsable .job_sowing_test.tmp); rm -f .job_sowing_test.tmp
echo "submitted job_sowing_test.sbatch as job $ID"
echo 'watch with:   squeue -u $USER'
echo "job's own stdout/stderr:  ${PKG_ROOT}/logs/sowing_test_${ID}.out / .err"
echo "per-crop logs (once running):  ${PKG_ROOT}/logs/sowing_test_<Crop>.log"
