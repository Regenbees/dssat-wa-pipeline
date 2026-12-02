#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-16
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_scenario_csv.sh
# =============================================================================
# Submit the per-scenario CSVs (scripts/98c_export_scenario_csv.R): W5E5, hist, hist-nat, hist_lowCO2 with the columns
# GridID, YEAR, YIELDTHA, CROP, GCM, SCENARIO, for the fixed and the automatic sowing date. Options are passed on, e.g. --run=adapt_fert_L2, --gzip, --force.
# Result: $PKG_ROOT/database_reports/scenario_csv/<sowing>_sowing_date/<run>/WA_<SCENARIO>.csv and EXPORT_CHECK.csv
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
mkdir -p logs
export SCENCSV_ARGS="$*"
sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' slurm/job_scenario_csv.sbatch > slurm/.job_scenario_csv.tmp
J=$(sbatch --parsable --export=ALL slurm/.job_scenario_csv.tmp); rm -f slurm/.job_scenario_csv.tmp
echo "scenario CSV job $J submitted; log: logs/scenario_csv_${J}.out; result: $PKG_ROOT/database_reports/scenario_csv/"
