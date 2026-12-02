#!/bin/bash
#SBATCH --job-name=dssat_pilot_autoplant
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=100
#SBATCH --time=06:00:00
#SBATCH --array=1-5
#SBATCH --output=logs/pilot_autoplant_%A_%a.out
#SBATCH --error=logs/pilot_autoplant_%A_%a.err
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-30
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_pilot_autoplant.sbatch
# =============================================================================
# PILOT for the recalibration with automatic planting (PLANT=F: plant when the soil conditions are met inside the
# sowing window, forced on its last day). Maize, W5E5, 1979-2017, the current best parameters of every province
# (calibration_db/Maize_final_run_db.csv). One array task per variant:
#   1 fixed_date        reference: calibrated sowing date, as in the final run (PLANT=R)
#   2 forced_only       PLANT=F with a soil temperature that never occurs: every season must be planted on the last day
#                       of the window (proves forced planting works in this DSSAT build)
#   3 auto_20pct_10cm   PLANT=F, soil water >= 20 % of available water in the top 10 cm, FAO window (30 days)
#   4 auto_10pct_5cm    PLANT=F, >= 10 % in the top 5 cm (values of automatic_management.csv), FAO window
#   5 auto_20pct_10cm_wb  as 3, with the wider ISIMIP + World Bank window (sowing_window_combined.csv, median 50 days)
# Results: results_pilot_autoplant/<variant>/Maize/ (summary_out/<run_id>/Summary.OUT and the usual scoring tables).
# Submit with slurm/submit_pilot_autoplant.sh; summarise with scripts/pilot_autoplant_summary.R.

set -euo pipefail
source "${SLURM_SUBMIT_DIR:-.}/slurm/config.env"
load_modules "$R_MODULE" "$DSSAT_MODULE"
cd "$PKG_ROOT"

VARIANTS=(fixed_date forced_only auto_20pct_10cm auto_10pct_5cm auto_20pct_10cm_wb)
V=${VARIANTS[$(( SLURM_ARRAY_TASK_ID - 1 ))]}
unset AUTO_PLANT AUTO_WINDOW_FILE AUTO_PH2OL AUTO_PH2OU AUTO_PH2OD AUTO_PSTMN AUTO_PSTMX
case "$V" in
  fixed_date)         ;;
  forced_only)        export AUTO_PLANT=F AUTO_PSTMN=50 AUTO_PSTMX=60 ;;
  auto_20pct_10cm)    export AUTO_PLANT=F AUTO_PH2OL=20 AUTO_PH2OU=100 AUTO_PH2OD=10 AUTO_PSTMN=10 AUTO_PSTMX=40 ;;
  auto_10pct_5cm)     export AUTO_PLANT=F AUTO_PH2OL=10 AUTO_PH2OU=100 AUTO_PH2OD=5  AUTO_PSTMN=10 AUTO_PSTMX=40 ;;
  auto_20pct_10cm_wb) export AUTO_PLANT=F AUTO_PH2OL=20 AUTO_PH2OU=100 AUTO_PH2OD=10 AUTO_PSTMN=10 AUTO_PSTMX=40 AUTO_WINDOW_FILE=sowing_window_combined.csv ;;
esac

DB="calibration_db/Maize_final_run_db.csv"
[[ -f "$DB" ]] || { echo "ERROR: missing $DB"; exit 1; }
N=$(( $(wc -l < "$DB") - 1 ))
export RESULTS_DIR="results_pilot_autoplant/$V"
export SCRATCH_DIR="$PKG_ROOT/scratch/pilot_autoplant/$V"
echo "=== pilot $V: Maize, $N province run(s), AUTO_PLANT=${AUTO_PLANT:-unset} PH2OL=${AUTO_PH2OL:-file} PH2OD=${AUTO_PH2OD:-file}" \
     "PSTMN=${AUTO_PSTMN:-file} window=${AUTO_WINDOW_FILE:-SOWING_FILE}, $(date '+%F %T') on $(hostname) ==="
$R_BIN scripts/hpc_run_iterations.R Maize --rows=1:$N --cores=${SLURM_CPUS_PER_TASK:-100} --db="$DB"
rm -rf "$SCRATCH_DIR"
echo "=== done: $V $(date '+%F %T') ==="
