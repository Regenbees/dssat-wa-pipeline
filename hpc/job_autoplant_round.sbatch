#!/bin/bash
#SBATCH --job-name=dssat_autoplant
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=100
#SBATCH --time=08:00:00
#SBATCH --output=logs/autoplant_%x_%A_%a.out
#SBATCH --error=logs/autoplant_%x_%A_%a.err
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_autoplant_round.sbatch
# =============================================================================
# One calibration round with automatic planting. Each array task runs RUNS_PER_TASK rows of the round database, one run
# per core, every run on all grid cells, W5E5 1979-2017. The window shift of each run is in its database row (win_shift). Set by slurm/submit_autoplant_round1.sh (--export):
#   AP_CROP, AP_ROUND (R1, R2 ...), AP_DB (round database), RUNS_PER_TASK
# Planting: PLANT=F (soil condition inside the FAO window, forced on its last day), soil water >= 20 % of available
# water in the top 10 cm, soil temperature 10 to 40 C - the choice from the pilot of 2026-10-31.
set -euo pipefail
source "${SLURM_SUBMIT_DIR:-.}/slurm/config.env"
load_modules "$R_MODULE" "$DSSAT_MODULE"
cd "$PKG_ROOT"
: "${AP_CROP:?}" "${AP_ROUND:?}" "${AP_DB:?}" "${RUNS_PER_TASK:?}"

export AUTO_PLANT=F AUTO_PH2OL=20 AUTO_PH2OU=100 AUTO_PH2OD=10 AUTO_PSTMN=10 AUTO_PSTMX=40
unset AUTO_WINDOW_FILE                      # window = the sowing file of the calibration (FAO, 30 days)
export RESULTS_DIR="results_autoplant/$AP_ROUND"
export SCRATCH_DIR="$PKG_ROOT/scratch/autoplant/$AP_ROUND/${AP_CROP}_task$(printf %04d "$SLURM_ARRAY_TASK_ID")"
echo "=== autoplant $AP_ROUND $AP_CROP task $SLURM_ARRAY_TASK_ID ($RUNS_PER_TASK runs per task), $(date '+%F %T') on $(hostname) ==="
$R_BIN scripts/hpc_run_iterations.R "$AP_CROP" --task="$SLURM_ARRAY_TASK_ID" --runs-per-task="$RUNS_PER_TASK" \
    --cores=${SLURM_CPUS_PER_TASK:-100} --db="$AP_DB"
rm -rf "$SCRATCH_DIR"
echo "=== done: task $SLURM_ARRAY_TASK_ID $(date '+%F %T') ==="
