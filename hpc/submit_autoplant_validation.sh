#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_autoplant_validation.sh
# =============================================================================
# Validation of automatic sowing (5 cm and 10 cm soil water check) with the calibrated best combinations on all cells:
# builds the run database, submits the 3 versions (fixed date, auto 5 cm, auto 10 cm) and then the validation summary.
#   bash slurm/submit_autoplant_validation.sh [--crop=Maize] [--dry-run]
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
load_modules "$R_MODULE"
CROP=Maize; DRY=0
for a in "$@"; do case "$a" in --crop=*) CROP="${a#*=}" ;; --dry-run) DRY=1 ;; *) echo "unknown option $a"; exit 2 ;; esac; done
grep -q "AUTO_WINDOW_CENTER" scripts/hpc_common.R || { echo "ERROR: scripts/hpc_common.R is the old version - copy the new scripts first"; exit 1; }
[[ -d "results_autoplant/validation/fixed_date/$CROP" ]] && { echo "ERROR: results_autoplant/validation/*/$CROP exists - move it away to run again"; exit 1; }
Rscript scripts/autoplant_validation_build.R . --crop="$CROP"
N=$(( $(wc -l < "calibration_db/autoplant/${CROP}_validation_db.csv") - 1 ))
if [[ "$DRY" == 1 ]]; then echo "(dry run) would submit 3 versions x $N province runs (one node each) and the summary"; exit 0; fi
mkdir -p logs
sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' slurm/job_autoplant_validation.sbatch > slurm/.job_apval.tmp
J1=$(sbatch --parsable --export=ALL,AP_CROP="$CROP" slurm/.job_apval.tmp); rm -f slurm/.job_apval.tmp
J2=$(sbatch --parsable --dependency=afterany:"$J1" ${HPC_ACCOUNT:+--account="$HPC_ACCOUNT"} ${HPC_PARTITION:+--partition="$HPC_PARTITION"} --ntasks=1 \
      --cpus-per-task=4 --mem=32G --time=02:00:00 --job-name=apval_summary --output="$PKG_ROOT/logs/apval_summary_%j.out" \
      --wrap="source $PKG_ROOT/slurm/config.env && load_modules \$R_MODULE && cd $PKG_ROOT && \$R_BIN scripts/autoplant_validation_summary.R . --crop=$CROP")
echo "simulations: job $J1 (logs/apval_${J1}_<1-3>.out); summary: job $J2 (logs/apval_summary_${J2}.out)"
echo "result: $PKG_ROOT/results_autoplant/validation/VALIDATION_SUMMARY.txt"
