#!/bin/bash
#SBATCH --job-name=dssat_apsens
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=100
#SBATCH --time=08:00:00
#SBATCH --output=logs/apsens_%A_%a.out
#SBATCH --error=logs/apsens_%A_%a.err
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_autoplant_sensitivity.sbatch
# =============================================================================
# Coefficient sensitivity under fixed and automatic sowing: RUNS_PER_TASK rows of calibration_db/autoplant/<Crop>_sens_db.csv
# per array task, one run per core, all cells, W5E5 1979-2017. Every cell keeps its calibrated management (CELL_MGMT_FILE).
# Rows of mode "auto" carry auto_plant=F: window = calibrated date +/- 15 days, soil water >= 20 % in the top 5 cm,
# forced on the last day. AP_CROP and RUNS_PER_TASK are set by submit_autoplant_sensitivity.sh.
set -euo pipefail
source "${SLURM_SUBMIT_DIR:-.}/slurm/config.env"
load_modules "$R_MODULE" "$DSSAT_MODULE"
cd "$PKG_ROOT"
: "${AP_CROP:?}" "${RUNS_PER_TASK:?}"
unset AUTO_PLANT AUTO_WINDOW_FILE
export CELL_MGMT_FILE="calibration_db/autoplant/${AP_CROP}_cell_mgmt.csv"
export AUTO_WINDOW_CENTER=calibrated AUTO_WINDOW_HALF=15 AUTO_PH2OL=20 AUTO_PH2OU=100 AUTO_PH2OD=5 AUTO_PSTMN=10 AUTO_PSTMX=40
export RESULTS_DIR="results_autoplant/sensitivity"
export SCRATCH_DIR="$PKG_ROOT/scratch/autoplant/sensitivity/task$(printf %04d "$SLURM_ARRAY_TASK_ID")"
echo "=== coefficient sensitivity $AP_CROP task $SLURM_ARRAY_TASK_ID, $(date '+%F %T') on $(hostname) ==="
$R_BIN scripts/hpc_run_iterations.R "$AP_CROP" --task="$SLURM_ARRAY_TASK_ID" --runs-per-task="$RUNS_PER_TASK" \
    --cores=${SLURM_CPUS_PER_TASK:-100} --db="calibration_db/autoplant/${AP_CROP}_sens_db.csv"
rm -rf "$SCRATCH_DIR"
echo "=== done $(date '+%F %T') ==="
