#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-28 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_report_db.sh
# =============================================================================
# Submit the report databases + master catalogue job (scripts/98_build_report_database.R). Options are passed on, e.g. --force.
# Result: $PKG_ROOT/database_reports/ (CATALOGUE.xlsx, <run>/<Crop>/<Crop>_grid_year_<scenario>.csv.gz)
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
mkdir -p logs
export REPDB_ARGS="$*"
sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' slurm/job_report_db.sbatch > slurm/.job_report_db.tmp
J=$(sbatch --parsable --export=ALL slurm/.job_report_db.tmp); rm -f slurm/.job_report_db.tmp
echo "report database job $J submitted; log: logs/report_db_${J}.out; result: $PKG_ROOT/database_reports/"
