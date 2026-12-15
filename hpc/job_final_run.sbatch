#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-08 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_final_run.sbatch
# =============================================================================
#SBATCH --job-name=dssat_finalrun
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=100
#SBATCH --time=06:00:00
#SBATCH --array=1-5
#SBATCH --output=logs/finalrun_%A_%a.out
#SBATCH --error=logs/finalrun_%A_%a.err
#
# FINAL PRODUCTION RUN (2026-10-08): ONE ARRAY TASK PER CROP. Each task simulates every
# province once, with that province's finalized coefficients (calibration_db/<Crop>_final_run_db.csv,
# built by 77_build_final_run.R), on the province's own grid cells for every year. The runs are spread
# over the node's cores; the archived Summary.OUT of each lands in
# results_finalrun/<Crop>/summary_out/<run_id>/ together with the usual per-run scoring tables.
# The crop list comes from FINAL_CROPS (set by slurm/submit_final_run.sh).

set -euo pipefail
source "${SLURM_SUBMIT_DIR:-.}/slurm/config.env"
load_modules "$R_MODULE" "$DSSAT_MODULE"
cd "$PKG_ROOT"

IFS=',' read -ra CROPS <<< "${FINAL_CROPS:-Maize,Rice,Cassava,PearlMillet,Sorghum}"
i=$(( SLURM_ARRAY_TASK_ID - 1 ))
if (( i >= ${#CROPS[@]} )); then echo "task $SLURM_ARRAY_TASK_ID is beyond the ${#CROPS[@]} crop(s) - nothing to do"; exit 0; fi
CROP=${CROPS[$i]}
DB="calibration_db/${CROP}_final_run_db${FINAL_DB_TAG:+_$FINAL_DB_TAG}.csv"   # FINAL_DB_TAG=area: the run database of the study area (submit_final_run.sh --countries)
[[ -f "$DB" ]] || { echo "ERROR: missing $DB - run scripts/77_build_final_run.R first"; exit 1; }
N=$(( $(wc -l < "$DB") - 1 ))
export RESULTS_DIR=results_finalrun
echo "=== final run: $CROP, $N province run(s), $(date '+%F %T') on $(hostname) ==="
$R_BIN scripts/hpc_run_iterations.R "$CROP" --rows=1:$N --cores=${SLURM_CPUS_PER_TASK:-100} --db="$DB"
echo "=== done: $CROP $(date '+%F %T') ==="
