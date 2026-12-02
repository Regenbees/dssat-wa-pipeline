#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-13
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_final_wrapup.sh
# =============================================================================
# FINAL WRAP-UP: one database of all simulations, rebuild of WA_final_cluster, final check, zip of both folders (job_final_wrapup.sbatch).
# Options (environment): ZIP_FULL=1 (zip everything, incl. calibration and per-realization tables), ZIP_ANYWAY=1 (zip even if a check fails)
# Arguments are passed to 98b_build_combined_database.R, e.g. --levels=ensemble,country or --force.
# Result: $PKG_ROOT/WA_DSSAT_results_<date>.zip; log logs/final_wrapup_<job>.out
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
mkdir -p logs
export ALLDB_ARGS="$*" ZIP_FULL="${ZIP_FULL:-0}" ZIP_ANYWAY="${ZIP_ANYWAY:-0}"
sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' slurm/job_final_wrapup.sbatch > slurm/.job_final_wrapup.tmp
J=$(sbatch --parsable --export=ALL slurm/.job_final_wrapup.tmp); rm -f slurm/.job_final_wrapup.tmp
echo "final wrap-up job $J submitted; follow it with: tail -f logs/final_wrapup_${J}.out"
