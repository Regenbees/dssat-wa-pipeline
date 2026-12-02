#!/bin/bash
#SBATCH --job-name=dssat_sowtest
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=48
#SBATCH --time=06:00:00
#SBATCH --output=logs/sowtest_%j.out
#SBATCH --error=logs/sowtest_%j.err
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_sowing_conditions.sbatch
# =============================================================================
# Sowing-condition test: every row of calibration_db/autoplant/<Crop>_sowtest_db.csv (soil water threshold x depth x
# window shift, PLANT=A, no forced sowing) on all cells, one run per core. AP_CROP is set by submit_sowing_checks.sh.
set -euo pipefail
source "${SLURM_SUBMIT_DIR:-.}/slurm/config.env"
load_modules "$R_MODULE" "$DSSAT_MODULE"
cd "$PKG_ROOT"
: "${AP_CROP:?}"
DB="calibration_db/autoplant/${AP_CROP}_sowtest_db.csv"
N=$(( $(wc -l < "$DB") - 1 ))
unset AUTO_PLANT AUTO_WINDOW_FILE AUTO_PH2OL AUTO_PH2OU AUTO_PH2OD AUTO_PSTMN AUTO_PSTMX   # the rows carry the conditions
export RESULTS_DIR="results_autoplant/sowing_test" SCRATCH_DIR="$PKG_ROOT/scratch/autoplant/sowing_test"
echo "=== sowing-condition test: $AP_CROP, $N runs, $(date '+%F %T') on $(hostname) ==="
$R_BIN scripts/hpc_run_iterations.R "$AP_CROP" --rows=1:$N --cores=${SLURM_CPUS_PER_TASK:-48} --db="$DB"
rm -rf "$SCRATCH_DIR"
echo "=== done $(date '+%F %T') ==="
