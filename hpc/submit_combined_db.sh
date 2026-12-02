#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-13
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_combined_db.sh
# =============================================================================
# Submit ONE database of all simulations (scripts/98b_build_combined_database.R). Options are passed on, e.g. --levels=ensemble,country or --force.
# Result: $PKG_ROOT/database_reports/combined/ (ALL_SIMULATIONS_*.csv(.gz), COLUMNS.csv, ROW_COUNTS.csv)
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
mkdir -p logs
export ALLDB_ARGS="$*"
sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' slurm/job_combined_db.sbatch > slurm/.job_combined_db.tmp
J=$(sbatch --parsable --export=ALL slurm/.job_combined_db.tmp); rm -f slurm/.job_combined_db.tmp
echo "combined database job $J submitted; log: logs/combined_db_${J}.out; result: $PKG_ROOT/database_reports/combined/"
