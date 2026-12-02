#!/bin/bash
#SBATCH --job-name=dssat_sensr1
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=100
#SBATCH --time=08:00:00
#SBATCH --output=logs/sensr1_%x_%A_%a.out
#SBATCH --error=logs/sensr1_%x_%A_%a.err
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-01
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_autoplant_sensr1.sbatch
# =============================================================================
# Sensitivity test on the round-1 iterations: RUNS_PER_TASK rows of calibration_db/autoplant/<Crop>_sensr1_db.csv per array
# task (fixed and automatic sowing of every parameter set), one run per core, all cells (rice: non-irrigated cells only),
# W5E5 1979-2017. LEAN_OUTPUT=1: only the province table per run (file-count quota).
# Set by submit_autoplant_sens_round1.sh: AP_CROP, AP_MODE (rows/sets), RUNS_PER_TASK.
set -euo pipefail
source "${SLURM_SUBMIT_DIR:-.}/slurm/config.env"
load_modules "$R_MODULE" "$DSSAT_MODULE"
cd "$PKG_ROOT"
: "${AP_CROP:?}" "${AP_MODE:?}" "${RUNS_PER_TASK:?}"
unset AUTO_PLANT AUTO_WINDOW_FILE AUTO_PH2OL AUTO_PH2OU AUTO_PH2OD AUTO_PSTMN AUTO_PSTMX CELL_MGMT_FILE SENS_GRID_IDS
export AUTO_WINDOW_CENTER=calibrated LEAN_OUTPUT=1
[[ "$AP_MODE" == sets ]] && export CELL_MGMT_FILE="calibration_db/autoplant/${AP_CROP}_cell_mgmt.csv"
CF="calibration_db/autoplant/${AP_CROP}_sensr1_cells.txt"
[[ -f "$CF" ]] && export SENS_GRID_IDS="$(cat "$CF")"
export RESULTS_DIR="results_autoplant/sens_round1"
export SCRATCH_DIR="$PKG_ROOT/scratch/autoplant/sens_round1/${AP_CROP}_task$(printf %04d "$SLURM_ARRAY_TASK_ID")"
echo "=== round-1 sensitivity $AP_CROP ($AP_MODE) task $SLURM_ARRAY_TASK_ID, cells: ${SENS_GRID_IDS:+non-irrigated only}${SENS_GRID_IDS:-all}, $(date '+%F %T') on $(hostname) ==="
$R_BIN scripts/hpc_run_iterations.R "$AP_CROP" --task="$SLURM_ARRAY_TASK_ID" --runs-per-task="$RUNS_PER_TASK" \
    --cores=${SLURM_CPUS_PER_TASK:-100} --db="calibration_db/autoplant/${AP_CROP}_sensr1_db.csv"
rm -rf "$SCRATCH_DIR"
echo "=== done $(date '+%F %T') ==="
