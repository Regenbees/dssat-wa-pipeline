#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-30
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_pilot_autoplant.sh
# =============================================================================
# Submits the automatic-planting pilot (5 variants, maize) and, after it, the summary.
#   bash slurm/submit_pilot_autoplant.sh [--dry-run]
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
DRY=0; for a in "$@"; do case "$a" in --dry-run) DRY=1 ;; *) echo "unknown option $a"; exit 2 ;; esac; done
[[ -f calibration_db/Maize_final_run_db.csv ]] || { echo "ERROR: calibration_db/Maize_final_run_db.csv is missing"; exit 1; }
[[ -f inputs/sowing/sowing_window_combined.csv ]] || { echo "ERROR: inputs/sowing/sowing_window_combined.csv is missing (variant 5)"; exit 1; }
grep -q "apply_auto_plant" scripts/hpc_common.R || { echo "ERROR: scripts/hpc_common.R has no apply_auto_plant - copy the new scripts first"; exit 1; }
mkdir -p logs
fill() { sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' "$1"; }
fill slurm/job_pilot_autoplant.sbatch > slurm/.job_pilot_autoplant.tmp
if [[ "$DRY" == 1 ]]; then
  echo "(dry run) would submit: 5-task array job_pilot_autoplant ($(( $(wc -l < calibration_db/Maize_final_run_db.csv) - 1 )) province runs per task), then the summary"
  rm -f slurm/.job_pilot_autoplant.tmp; exit 0
fi
J1=$(sbatch --parsable slurm/.job_pilot_autoplant.tmp); rm -f slurm/.job_pilot_autoplant.tmp
J2=$(sbatch --parsable --dependency=afterany:"$J1" ${HPC_ACCOUNT:+--account="$HPC_ACCOUNT"} ${HPC_PARTITION:+--partition="$HPC_PARTITION"} \
      --ntasks=1 --cpus-per-task=4 --time=01:00:00 --job-name=pilot_summary \
      --output="$PKG_ROOT/logs/pilot_autoplant_summary_%j.out" \
      --wrap="source $PKG_ROOT/slurm/config.env && load_modules \$R_MODULE && cd $PKG_ROOT && \$R_BIN scripts/pilot_autoplant_summary.R .")
echo "pilot array: job $J1   (logs/pilot_autoplant_${J1}_<1-5>.out)"
echo "summary:     job $J2   (logs/pilot_autoplant_summary_${J2}.out), starts when the pilot has ended"
echo "result:      $PKG_ROOT/results_pilot_autoplant/PILOT_SUMMARY.txt"
