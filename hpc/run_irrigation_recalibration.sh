#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-23 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/run_irrigation_recalibration.sh
# =============================================================================
# RICE RECALIBRATION, RAINFED AND IRRIGATED, ONE COMMAND (2026-10-20). For every province the irrigated variant is calibrated from the
# same starting material as the rainfed one and the better of the two (on the accuracy metrics) is kept. See scripts/92_irrigation_recalibration.R.
#   1 seed       the K best eligible rainfed runs of every province, re-simulated with supplemental irrigation (same coefficients)
#   2 simulate   SLURM arrays, waits for them (same machinery as the literature rounds)
#   3 collect0   scores them (province-pooled d, r, MAE, nRMSE) and writes the state of the irrigated variant
#   4 rounds     optional refinement rounds of the irrigated variant inside the literature range (--rounds=N, default 3), as for rainfed
#   5 choose     per province rainfed or irrigated, by the weighted improvement index; writes the choice table and the chosen sets
#   6 database   77_build_final_run.R --table=litirr -> calibration_db/Rice_final_run_db.csv with the column irr_mode
# Run it in tmux or with nohup on the login node (it only waits on jobs):
#   tmux new -s rice     then     bash slurm/run_irrigation_recalibration.sh
#
#   bash slurm/run_irrigation_recalibration.sh [--crop=Rice] [--variant=irr|flood|auto] [--mode=supplemental|flood|automatic] [--top=10] [--pick=top|spread] [--rounds=3] [--tol=0.002] [--max-nodes=100] [--dry-run]
#   --rounds=0   seed round only (no refinement)      --skip-seed   resume after the seed round has been simulated (collect0 onwards)
# Variants: irr = fixed supplement (default), flood = rice paddy flood of 50 mm held by bunds (FLOOD_DEPTH_MM), auto = DSSAT automatic irrigation (never triggers
# for rice). Each has its own state calibration_db/lit_<variant>; step 5 lets every variant that has a state compete with the rainfed calibration.
# Needs: the rainfed literature state (calibration_db/lit/<Crop>_evaluated.csv and _incumbent.csv) and inputs/adaptation/phenology_by_run.csv
# (the irrigation days come from each province's simulated phenology; 93_build_adaptation_inputs.R writes it).
set -uo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
load_modules "$R_MODULE"
CROP=Rice; MODE=""; V=irr; TOP=10; PICK=top; ROUNDS=3; TOL=0.002; NODES=100; DRY=0; SKIPSEED=0
for a in "$@"; do
  case "$a" in --crop=*) CROP="${a#*=}" ;; --mode=*) MODE="${a#*=}" ;; --top=*) TOP="${a#*=}" ;; --pick=*) PICK="${a#*=}" ;; --rounds=*) ROUNDS="${a#*=}" ;; --tol=*) TOL="${a#*=}" ;;
    --max-nodes=*) NODES="${a#*=}" ;; --variant=*) V="${a#*=}" ;; --dry-run) DRY=1 ;; --skip-seed) SKIPSEED=1 ;; *) echo "unknown option $a"; exit 2 ;; esac
done
[[ -n "$MODE" ]] || { case "$V" in flood) MODE=flood ;; auto) MODE=automatic ;; *) MODE=supplemental ;; esac; }
[[ -f "calibration_db/lit/${CROP}_incumbent.csv" && -f "calibration_db/lit/${CROP}_evaluated.csv" ]] || { echo "ERROR: no rainfed literature state for $CROP in calibration_db/lit/ (run the literature rounds first)"; exit 1; }
[[ -f inputs/adaptation/phenology_by_run.csv ]] || { echo "ERROR: inputs/adaptation/phenology_by_run.csv is missing (Rscript scripts/93_build_adaptation_inputs.R .)"; exit 1; }
fill() { sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' -e "s/__TIME__/$HPC_TIME/" "$1"; }
mkdir -p logs
echo "=== irrigation recalibration: $CROP | mode $MODE | top $TOP | refinement rounds $ROUNDS | tol $TOL | $(date '+%F %T') ==="
if [[ "$SKIPSEED" == 0 ]]; then
  echo "--- 1/6 seed"; Rscript scripts/92_irrigation_recalibration.R seed . --crop=$CROP --variant=$V --mode=$MODE --top=$TOP --pick=$PICK || exit 1
  [[ "$DRY" == 1 ]] && { echo "(dry run) stopping after the seed design"; exit 0; }
  echo "--- 2/6 simulate the seed round ($(date '+%T'))"
  Rscript scripts/49_build_round2_slurm.R . --design-subdir=lit_$V/R0 --results-dir=results_lit_$V/R0 --tag=${V}R0 --post=none \
      --max-total-nodes=$NODES --cores-per-node=${CORES_PER_NODE:-100} || { echo "SLURM build failed"; exit 1; }
  PIDS=()
  for f in slurm/job_*_${V}R0.sbatch; do
    fill "$f" > "slurm/.$(basename "$f").tmp"
    ( sbatch --wait --parsable "slurm/.$(basename "$f").tmp" > "logs/irr_R0_$(basename "$f" .sbatch).jobid" 2>&1; rm -f "slurm/.$(basename "$f").tmp" ) &
    PIDS+=($!)
  done
  for p in "${PIDS[@]}"; do wait "$p"; done
  echo "    simulations finished ($(date '+%T'))"
fi
echo "--- 3/6 collect0"; Rscript scripts/92_irrigation_recalibration.R collect0 . --crop=$CROP --variant=$V --mode=$MODE || exit 1
if (( ROUNDS > 0 )); then
  echo "--- 4/6 refinement rounds of the irrigated variant (up to $ROUNDS)"
  bash slurm/run_lit_rounds.sh --variant=$V --crops=$CROP --start-round=3 --max-rounds=$(( 2 + ROUNDS )) --no-init --max-nodes=$NODES || { echo "refinement failed; the seed state is still usable (rerun with --rounds=0 --skip-seed)"; }
else echo "--- 4/6 refinement rounds skipped (--rounds=0)"; fi
echo "--- 5/6 choose rainfed or irrigated per province"; VARS=""; for pr in irr:supplemental flood:flood auto:automatic "$V:$MODE"; do nm=${pr%%:*}; [[ -f "calibration_db/lit_${nm}/${CROP}_incumbent.csv" && ",$VARS," != *",$pr,"* ]] && VARS="${VARS:+$VARS,}$pr"; done
echo "    variants competing with the rainfed calibration: $VARS"
Rscript scripts/92_irrigation_recalibration.R choose . --crop=$CROP --variants=$VARS --tol=$TOL || exit 1
echo "--- 6/6 final run database"; Rscript scripts/77_build_final_run.R . $CROP --table=litirr || exit 1
echo
echo "done $(date '+%F %T'). Results:  calibration_db/${CROP}_irrigation_choice.csv   calibration_db/lit/${CROP}_litirr_best_per_region.csv   calibration_db/${CROP}_final_run_db.csv (column irr_mode)"
echo "next:   bash slurm/submit_final_run.sh --crops=$CROP --table-for=$CROP:litirr      (W5E5 final run of $CROP with its chosen water management)"
