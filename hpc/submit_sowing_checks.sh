#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_sowing_checks.sh
# =============================================================================
# Two checks before the recalibration with automatic planting:
#   1 sowing-condition test (all cells, no forced sowing): soil water threshold x depth x window shift, then its summary
#   2 which coefficients depend on the sowing date, from round 1 of the first calibration (no new simulation)
#   bash slurm/submit_sowing_checks.sh [--crop=Maize] [--only=test|analysis] [--dry-run]
#   (threshold, depth and shift levels: edit the call of sowing_conditions_build.R below, e.g. --ph2ol=5,10,20,40,60)
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
load_modules "$R_MODULE"
CROP=Maize; ONLY=""; DRY=0
for a in "$@"; do case "$a" in --crop=*) CROP="${a#*=}" ;; --only=*) ONLY="${a#*=}" ;; --dry-run) DRY=1 ;; *) echo "unknown option $a"; exit 2 ;; esac; done
grep -q "auto_ph2ol" scripts/hpc_common.R || { echo "ERROR: scripts/hpc_common.R is the old version - copy the new scripts first"; exit 1; }
mkdir -p logs
W() { sbatch --parsable ${HPC_ACCOUNT:+--account="$HPC_ACCOUNT"} ${HPC_PARTITION:+--partition="$HPC_PARTITION"} --ntasks=1 "$@"; }

if [[ "$ONLY" != analysis ]]; then
  [[ -d "results_autoplant/sowing_test/$CROP" ]] && { echo "ERROR: results_autoplant/sowing_test/$CROP exists - move it away to run the test again"; exit 1; }
  Rscript scripts/sowing_conditions_build.R . --crop="$CROP" --ph2ol=5,10,20,40,60 --ph2od=5,10,30 --shifts=-30,0,30
  N=$(( $(wc -l < "calibration_db/autoplant/${CROP}_sowtest_db.csv") - 1 ))
  if [[ "$DRY" == 1 ]]; then echo "(dry run) would submit the sowing test ($N runs on one node) and its summary"
  else
    sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' slurm/job_sowing_conditions.sbatch > slurm/.job_sowtest.tmp
    J1=$(sbatch --parsable --export=ALL,AP_CROP="$CROP" slurm/.job_sowtest.tmp); rm -f slurm/.job_sowtest.tmp
    J2=$(W --dependency=afterany:"$J1" --cpus-per-task=4 --mem=32G --time=02:00:00 --job-name=sowtest_summary \
         --output="$PKG_ROOT/logs/sowtest_summary_%j.out" \
         --wrap="source $PKG_ROOT/slurm/config.env && load_modules \$R_MODULE && cd $PKG_ROOT && \$R_BIN scripts/sowing_conditions_summary.R . --crop=$CROP")
    echo "sowing test:     job $J1 (logs/sowtest_${J1}.out), summary job $J2 (logs/sowtest_summary_${J2}.out)"
    echo "   result: $PKG_ROOT/results_autoplant/sowing_test/SOWING_TEST_SUMMARY.txt and map_pct_sown_shift*.png"
  fi
fi
if [[ "$ONLY" != test ]]; then
  [[ -d "results/$CROP/subnational" ]] || { echo "ERROR: results/$CROP/subnational not found (round 1 of the first calibration)"; exit 1; }
  if [[ "$DRY" == 1 ]]; then echo "(dry run) would submit the sowing-interaction analysis of results/$CROP ($(ls results/$CROP/subnational | wc -l) runs)"
  else
    J3=$(W --cpus-per-task=4 --mem=48G --time=04:00:00 --job-name=sow_interaction --output="$PKG_ROOT/logs/sow_interaction_%j.out" \
         --wrap="source $PKG_ROOT/slurm/config.env && load_modules \$R_MODULE && cd $PKG_ROOT && \$R_BIN scripts/sowing_interaction_analysis.R . --crop=$CROP")
    echo "interaction analysis: job $J3 (logs/sow_interaction_${J3}.out)"
    echo "   result: $PKG_ROOT/results_autoplant/sowing_interaction/$CROP/SOWING_INTERACTION.txt"
  fi
fi
