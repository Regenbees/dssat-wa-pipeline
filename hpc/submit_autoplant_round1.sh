#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_autoplant_round1.sh
# =============================================================================
# Round 1 of the recalibration with automatic planting: builds the run database, submits the simulations (SLURM array,
# one node of 100 cores per task, one run per core) and, after them, the accuracy database and best run per province.
#   bash slurm/submit_autoplant_round1.sh [--crop=Maize] [--runs-per-task=400] [--max-nodes=8] [--dry-run]
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
load_modules "$R_MODULE"
CROP=Maize; RPT=400; NODES=8; DRY=0
for a in "$@"; do case "$a" in --crop=*) CROP="${a#*=}" ;; --runs-per-task=*) RPT="${a#*=}" ;; --max-nodes=*) NODES="${a#*=}" ;; --dry-run) DRY=1 ;; *) echo "unknown option $a"; exit 2 ;; esac; done
grep -q "apply_auto_plant" scripts/hpc_common.R || { echo "ERROR: scripts/hpc_common.R has no apply_auto_plant - copy the new scripts first"; exit 1; }
[[ -d "results_autoplant/R1/$CROP" ]] && { echo "ERROR: results_autoplant/R1/$CROP exists already - round 1 was run; move it away before running again"; exit 1; }
DB="calibration_db/autoplant/${CROP}_R1_db.csv"
if [[ -f "$DB" ]]; then echo "using the existing $DB"; else Rscript scripts/autoplant_build_round1.R . --crop="$CROP"; fi
N=$(( $(wc -l < "$DB") - 1 )); NT=$(( (N + RPT - 1) / RPT ))
echo "$CROP round 1: $N runs, $RPT per task -> $NT array task(s), at most $NODES node(s) at once"
mkdir -p logs
fill() { sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' "$1"; }
fill slurm/job_autoplant_round.sbatch > slurm/.job_autoplant_round.tmp
if [[ "$DRY" == 1 ]]; then echo "(dry run) would submit: sbatch --array=1-$NT%$NODES job_autoplant_round, then the best-per-province job"; rm -f slurm/.job_autoplant_round.tmp; exit 0; fi
J1=$(sbatch --parsable --job-name="ap_R1_$CROP" --array=1-"$NT"%"$NODES" \
      --export=ALL,AP_CROP="$CROP",AP_ROUND=R1,AP_DB="$DB",RUNS_PER_TASK="$RPT" slurm/.job_autoplant_round.tmp)
rm -f slurm/.job_autoplant_round.tmp
J2=$(sbatch --parsable --dependency=afterany:"$J1" ${HPC_ACCOUNT:+--account="$HPC_ACCOUNT"} ${HPC_PARTITION:+--partition="$HPC_PARTITION"} \
      --ntasks=1 --cpus-per-task=4 --time=02:00:00 --job-name="ap_R1_best_$CROP" \
      --output="$PKG_ROOT/logs/autoplant_R1_best_${CROP}_%j.out" \
      --wrap="source $PKG_ROOT/slurm/config.env && load_modules \$R_MODULE && cd $PKG_ROOT && \$R_BIN scripts/autoplant_round_best.R . --crop=$CROP --round=R1")
echo "simulations:       job $J1   (logs/autoplant_ap_R1_${CROP}_${J1}_<task>.out)"
echo "best per province: job $J2   (logs/autoplant_R1_best_${CROP}_${J2}.out), starts when the simulations have ended"
echo "result:            $PKG_ROOT/results_autoplant/R1/$CROP/ROUND_SUMMARY.txt"
