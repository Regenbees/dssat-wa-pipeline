#!/bin/bash
#SBATCH --job-name=dssat_apwin
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=100
#SBATCH --time=08:00:00
#SBATCH --output=logs/apwin_%j.out
#SBATCH --error=logs/apwin_%j.err
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_autoplant_window.sbatch
# =============================================================================
# Window tuning for automatic sowing: every row of calibration_db/autoplant/<Crop>_window_db.csv (province best combination
# x check depth x soil water threshold x window shift), one run per core, province cells only, W5E5 1979-2017. The rows carry the sowing settings;
# the window is centred on the calibrated sowing date (AUTO_WINDOW_CENTER=calibrated; half-width from the row, else 15 days).
# AP_CROP and AP_SET (run set, default window) are set by submit_autoplant_window.sh.
set -euo pipefail
source "${SLURM_SUBMIT_DIR:-.}/slurm/config.env"
load_modules "$R_MODULE" "$DSSAT_MODULE"
cd "$PKG_ROOT"
: "${AP_CROP:?}"; AP_SET=${AP_SET:-window}
unset AUTO_PLANT AUTO_WINDOW_FILE CELL_MGMT_FILE AUTO_PH2OL AUTO_PH2OU AUTO_PH2OD AUTO_PSTMN AUTO_PSTMX
export AUTO_WINDOW_CENTER=calibrated AUTO_WINDOW_HALF=15   # the database column auto_window_center (fao) overrides the centre per run
DB="calibration_db/autoplant/${AP_CROP}_${AP_SET}_db.csv"
N=$(( $(wc -l < "$DB") - 1 ))
export RESULTS_DIR="results_autoplant/$AP_SET" SCRATCH_DIR="$PKG_ROOT/scratch/autoplant/$AP_SET/$AP_CROP"   # 2026-11-05: crop in the path, crops run at the same time used to share (and delete) each other's folders
echo "=== window tuning [$AP_SET]: $AP_CROP, $N runs, $(date '+%F %T') on $(hostname) ==="
$R_BIN scripts/hpc_run_iterations.R "$AP_CROP" --rows=1:$N --cores=${SLURM_CPUS_PER_TASK:-100} --db="$DB"
rm -rf "$SCRATCH_DIR"
echo "=== done $(date '+%F %T') ==="
