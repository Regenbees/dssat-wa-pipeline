#!/bin/bash
#SBATCH --job-name=dssat_apval
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=100
#SBATCH --time=06:00:00
#SBATCH --array=1-3
#SBATCH --output=logs/apval_%A_%a.out
#SBATCH --error=logs/apval_%A_%a.err
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_autoplant_validation.sbatch
# =============================================================================
# Validation of automatic sowing with the calibrated best combinations, ALL cells, W5E5 1979-2017. One array task per version:
#   1 fixed_date   calibrated sowing date (PLANT=R), the reference
#   2 auto_5cm     PLANT=F, soil water >= 20 % of available water in the top 5 cm (surface)
#   3 auto_10cm    PLANT=F, >= 20 % in the top 10 cm
# Automatic versions: window = calibrated sowing date +/- 15 days, forced sowing on its last day; soil temperature 10-40 C.
# AP_CROP is set by submit_autoplant_validation.sh. Results: results_autoplant/validation/<version>/<Crop>/.
set -euo pipefail
source "${SLURM_SUBMIT_DIR:-.}/slurm/config.env"
load_modules "$R_MODULE" "$DSSAT_MODULE"
cd "$PKG_ROOT"
: "${AP_CROP:?}"
VERSIONS=(fixed_date auto_5cm auto_10cm)
V=${VERSIONS[$(( SLURM_ARRAY_TASK_ID - 1 ))]}
unset AUTO_PLANT AUTO_WINDOW_FILE AUTO_WINDOW_CENTER AUTO_WINDOW_HALF AUTO_PH2OL AUTO_PH2OU AUTO_PH2OD AUTO_PSTMN AUTO_PSTMX
AUTO="AUTO_PLANT=F AUTO_WINDOW_CENTER=calibrated AUTO_WINDOW_HALF=15 AUTO_PH2OL=20 AUTO_PH2OU=100 AUTO_PSTMN=10 AUTO_PSTMX=40"
case "$V" in
  fixed_date) ;;
  auto_5cm)   export $AUTO AUTO_PH2OD=5 ;;
  auto_10cm)  export $AUTO AUTO_PH2OD=10 ;;
esac
DB="calibration_db/autoplant/${AP_CROP}_validation_db.csv"
N=$(( $(wc -l < "$DB") - 1 ))
export RESULTS_DIR="results_autoplant/validation/$V" SCRATCH_DIR="$PKG_ROOT/scratch/autoplant/validation/$V/$AP_CROP"   # 2026-11-05: crop in the path (crops running together)
echo "=== validation $V: $AP_CROP, $N province runs, all cells, PLANT=${AUTO_PLANT:-R} PH2OD=${AUTO_PH2OD:--}, $(date '+%F %T') on $(hostname) ==="
$R_BIN scripts/hpc_run_iterations.R "$AP_CROP" --rows=1:$N --cores=${SLURM_CPUS_PER_TASK:-100} --db="$DB"
rm -rf "$SCRATCH_DIR"
echo "=== done: $V $(date '+%F %T') ==="
