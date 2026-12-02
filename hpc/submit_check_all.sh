#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-26 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_check_all.sh
# =============================================================================
# Submit the check of all scenario outcomes (scripts/97_check_all_runs.R). Report: logs/check_all_<job>.out; tables: run_checks/.
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
mkdir -p logs
sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' slurm/job_check_all.sbatch > slurm/.job_check_all.tmp
J=$(sbatch --parsable slurm/.job_check_all.tmp); rm -f slurm/.job_check_all.tmp
echo "check job $J submitted; when it has finished: cat logs/check_all_${J}.out"
