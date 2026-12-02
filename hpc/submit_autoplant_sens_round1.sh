#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-01
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_autoplant_sens_round1.sh
# =============================================================================
# Sensitivity test on the round-1 iterations of the first calibration, for every crop except cassava: each parameter set
# is run with fixed and with automatic sowing, then autoplant_sensitivity_compare.R decides per crop whether the genetic
# coefficients are insensitive to the sowing mode (then only the automatic-sowing settings are calibrated).
#   bash slurm/submit_autoplant_sens_round1.sh [--crops=Maize,Rice,Sorghum,PearlMillet] [--mode=rows|sets] [--sample=0]
#        [--runs-per-task=400] [--max-nodes=8] [--dry-run]
#   --mode=rows (default): ALL round-1 iterations (~76,000 runs for the four crops - several days);
#   --mode=sets: every unique coefficient set once with calibrated management (~2,700 runs - a few hours).
#   The dry run prints the runs and the node-hours of each crop before anything is submitted.
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
load_modules "$R_MODULE"
CROPS="Maize,Rice,Sorghum,PearlMillet"; MODE=rows; NS=0; RPT=400; NODES=8; DRY=0
for a in "$@"; do case "$a" in --crops=*) CROPS="${a#*=}" ;; --mode=*) MODE="${a#*=}" ;; --sample=*) NS="${a#*=}" ;; --runs-per-task=*) RPT="${a#*=}" ;;
  --max-nodes=*) NODES="${a#*=}" ;; --dry-run) DRY=1 ;; *) echo "unknown option $a"; exit 2 ;; esac; done
grep -q "LEAN_OUTPUT" scripts/hpc_run_iterations.R || { echo "ERROR: scripts/hpc_run_iterations.R is the old version - push the scripts first"; exit 1; }
grep -q "auto_window_half" scripts/hpc_common.R || { echo "ERROR: scripts/hpc_common.R is the old version - push the scripts first"; exit 1; }
mkdir -p logs; TOT=0
IFS=',' read -ra CL <<< "$CROPS"
for c in "${CL[@]}"; do
  [[ "$c" == Cassava ]] && { echo "Cassava is tested with slurm/submit_cassava_sowing.sh - skipped here"; continue; }
  [[ -d "results_autoplant/sens_round1/$c" ]] && { echo "ERROR: results_autoplant/sens_round1/$c exists - move it away to run $c again"; exit 1; }
  if [[ "$MODE" == sets && ! -f "calibration_db/autoplant/${c}_validation_cells.csv" ]]; then Rscript scripts/autoplant_validation_build.R . --crop="$c"; fi
  Rscript scripts/autoplant_sens_round1_build.R . --crop="$c" --mode="$MODE" --sample="$NS"
  N=$(( $(wc -l < "calibration_db/autoplant/${c}_sensr1_db.csv") - 1 )); NT=$(( (N + RPT - 1) / RPT )); TOT=$(( TOT + N ))
  echo "  $c: $N runs -> $NT array task(s), about $(( (N + 99) / 100 )) node-hours"
  [[ "$DRY" == 1 ]] && continue
  sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' slurm/job_autoplant_sensr1.sbatch > slurm/.job_sensr1.tmp
  J1=$(sbatch --parsable --job-name="sensr1_$c" --array=1-"$NT"%"$NODES" --export=ALL,AP_CROP="$c",AP_MODE="$MODE",RUNS_PER_TASK="$RPT" slurm/.job_sensr1.tmp)
  rm -f slurm/.job_sensr1.tmp
  J2=$(sbatch --parsable --dependency=afterany:"$J1" ${HPC_ACCOUNT:+--account="$HPC_ACCOUNT"} ${HPC_PARTITION:+--partition="$HPC_PARTITION"} --ntasks=1 \
        --cpus-per-task=4 --mem=64G --time=04:00:00 --job-name="sensr1_cmp_$c" --output="$PKG_ROOT/logs/sensr1_compare_${c}_%j.out" \
        --wrap="source $PKG_ROOT/slurm/config.env && load_modules \$R_MODULE && cd $PKG_ROOT && \$R_BIN scripts/autoplant_sensitivity_compare.R . --crop=$c --set=sens_round1 --db=sensr1")
  echo "    runs: job $J1;  comparison: job $J2 -> results_autoplant/sens_round1/$c/COEF_SENSITIVITY.txt"
done
echo "total: $TOT runs (about $(( (TOT + 99) / 100 )) node-hours; with $NODES nodes per crop at once)${DRY:+}"
[[ "$DRY" == 1 ]] && echo "(dry run) nothing submitted"
