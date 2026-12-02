#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-24 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/run_allocated_calibration.sh
# =============================================================================
# ALLOCATED-PRACTICE CALIBRATION, ONE COMMAND (2026-10-23). Every province keeps ONE water practice (the one with the lowest MAE in the practice screening, see
# scripts/94_allocate_practice.R); the practice is NOT a calibration parameter. The calibration itself is the usual literature-constrained search of the genetic
# coefficients (and the sowing / fertilizer-factor management of the sweep), repeated automatically until the provinces stop improving or the run budget is used.
#   1 seed      per province the best K/2 rainfed sets + K/2 evenly spaced sets of its pool, re-simulated with the province's ALLOCATED practice  (K = --top)
#   2 simulate  SLURM arrays, waits for them
#   3 collect0  scores them (province-pooled d, r, MAE, nRMSE against the detrended observations) and writes the state calibration_db/lit_<variant>/
#   4 rounds    design -> simulate -> collect, round after round, inside the published coefficient range; a province freezes after --patience rounds without
#               improvement; the loop ends when every province is frozen, at --max-rounds, or when the next round would exceed --budget (total runs, soft cap:
#               the size of the next round is predicted by the size of the last one)
#   5 finalize  best set + allocated practice per province -> calibration_db/lit/<Crop>_litirr_best_per_region.csv and <Crop>_allocated_calibration_summary.csv
#   6 database  77_build_final_run.R --table=litirr -> calibration_db/<Crop>_final_run_db.csv (column irr_mode = the allocated practice)
# Run it in tmux (it only waits on jobs):   tmux new -s alloc    then    bash slurm/run_allocated_calibration.sh
# If the loop dies (closed terminal) the cluster jobs still finish: rerun the same command with --resume, which collects the finished round and continues.
#
#   bash slurm/run_allocated_calibration.sh [--alloc=calibration_db/Rice_practice_allocation.csv] [--crop=Rice] [--variant=alloc] [--top=20] [--pick=spread|top]
#                                           [--budget=10000] [--max-rounds=15] [--patience=1] [--levels=3] [--max-nodes=100] [--dry-run] [--resume]
#   --budget=0   no cap          --resume   continue an interrupted run (skips the seed round if the state exists, continues with the next round)
#   --dry-run    writes the seed design only and prints the number of runs
# Needs: the rainfed literature state (calibration_db/lit/<Crop>_evaluated.csv, _incumbent.csv), inputs/adaptation/phenology_by_run.csv, the allocation table.
set -uo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
load_modules "$R_MODULE"
CROP=Rice; V=alloc; ALLOC=calibration_db/Rice_practice_allocation.csv; TOP=20; PICK=spread; BUDGET=10000; MAXR=15; PAT=1; LEVELS=3; NODES=100; DRY=0; RESUME=0; ALLOC_SET=0
for a in "$@"; do
  case "$a" in --alloc=*) ALLOC="${a#*=}"; ALLOC_SET=1 ;; --crop=*) CROP="${a#*=}" ;; --variant=*) V="${a#*=}" ;; --top=*) TOP="${a#*=}" ;; --pick=*) PICK="${a#*=}" ;;
    --budget=*) BUDGET="${a#*=}" ;; --max-rounds=*) MAXR="${a#*=}" ;; --patience=*) PAT="${a#*=}" ;; --levels=*) LEVELS="${a#*=}" ;; --max-nodes=*) NODES="${a#*=}" ;;
    --dry-run) DRY=1 ;; --resume) RESUME=1 ;; *) echo "unknown option $a"; exit 2 ;; esac
done
[[ "$ALLOC_SET" == 0 ]] && ALLOC="calibration_db/${CROP}_practice_allocation.csv"
STATE="calibration_db/lit_${V}"; INC="$STATE/${CROP}_incumbent.csv"; LOGCSV="$STATE/lit_round_log.csv"
[[ -f "calibration_db/lit/${CROP}_incumbent.csv" && -f "calibration_db/lit/${CROP}_evaluated.csv" ]] || { echo "ERROR: no rainfed literature state for $CROP in calibration_db/lit/"; exit 1; }
[[ -f inputs/adaptation/phenology_by_run.csv ]] || { echo "ERROR: inputs/adaptation/phenology_by_run.csv is missing (Rscript scripts/93_build_adaptation_inputs.R .)"; exit 1; }
[[ -f "$ALLOC" ]] || { echo "ERROR: allocation table $ALLOC not found (Rscript scripts/94_allocate_practice.R .)"; exit 1; }
if [[ -f "$INC" && "$RESUME" == 0 && "$DRY" == 0 ]]; then echo "ERROR: $INC exists (an earlier run of variant '$V'). Use --resume to continue it, or --variant=<new name>, or move $STATE and results_lit_$V away."; exit 1; fi
fill() { sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' -e "s/__TIME__/$HPC_TIME/" "$1"; }
runs_so_far() { Rscript -e "f <- '$LOGCSV'; n <- 0; if (file.exists(f)) { x <- read.csv(f); n <- sum(x\$runs_scored[x\$crop == '$CROP'], na.rm = TRUE) }; cat(n)"; }
last_round_runs() { Rscript -e "f <- '$LOGCSV'; n <- 0; if (file.exists(f)) { x <- read.csv(f); x <- x[x\$crop == '$CROP', ]; if (nrow(x)) n <- x\$runs_scored[which.max(x\$round)] }; cat(n)"; }
all_converged() { Rscript -e "i <- read.csv('$INC'); cat(if (all(i\$converged)) 'yes' else 'no')"; }
next_round() { Rscript -e "f <- '$LOGCSV'; k <- 2; if (file.exists(f)) { x <- read.csv(f); x <- x[x\$crop == '$CROP', ]; if (nrow(x)) k <- max(x\$round) }; cat(k + 1)"; }
mkdir -p logs
echo "=== allocated-practice calibration: $CROP | allocation $ALLOC | seed $PICK $TOP per province | budget $BUDGET runs | max rounds $MAXR | patience $PAT | $(date '+%F %T') ==="

if [[ "$RESUME" == 0 || ! -f "$INC" ]]; then
  echo "--- 1/6 seed"; Rscript scripts/92_irrigation_recalibration.R seed . --crop=$CROP --variant=$V --alloc="$ALLOC" --top=$TOP --pick=$PICK || exit 1
  [[ "$DRY" == 1 ]] && { echo "(dry run) stopping after the seed design"; exit 0; }
  echo "--- 2/6 simulate the seed round ($(date '+%T'))"
  Rscript scripts/49_build_round2_slurm.R . --design-subdir=lit_$V/R0 --results-dir=results_lit_$V/R0 --tag=${V}R0 --post=none \
      --max-total-nodes=$NODES --cores-per-node=${CORES_PER_NODE:-100} || { echo "SLURM build failed"; exit 1; }
  PIDS=()
  for f in slurm/job_*_${V}R0.sbatch; do
    fill "$f" > "slurm/.$(basename "$f").tmp"
    ( sbatch --wait --parsable "slurm/.$(basename "$f").tmp" > "logs/alloc_R0_$(basename "$f" .sbatch).jobid" 2>&1; rm -f "slurm/.$(basename "$f").tmp" ) &
    PIDS+=($!)
  done
  for p in "${PIDS[@]}"; do wait "$p"; done
  echo "    simulations finished ($(date '+%T'))"
  echo "--- 3/6 collect0"; Rscript scripts/92_irrigation_recalibration.R collect0 . --crop=$CROP --variant=$V --alloc="$ALLOC" || exit 1
else
  echo "--- resuming: state $INC exists, seed round skipped"
fi

SEEDRUNS=$(Rscript -e "x <- list.files('calibration_db/lit_${V}/R0/${CROP}', full.names = TRUE); cat(sum(sapply(x, function(f) nrow(read.csv(f)))))")
echo "--- 4/6 refinement rounds (automatic; seed round = $SEEDRUNS runs)"
K=$(next_round)
# RECOVERY: if an earlier loop died (closed terminal, no tmux) while round K was already simulated on the cluster, collect that round instead of redesigning and simulating it again
if [[ "$RESUME" == 1 && -d "calibration_db/lit_${V}/R$K/$CROP" && -n "$(ls "results_lit_${V}/R$K/$CROP" 2>/dev/null | head -1)" ]]; then
  while squeue -h -u "$USER" -o "%j" 2>/dev/null | grep -qi "lit.\?r${K}${V}"; do echo "round $K jobs are still queued or running ($(date +%T)); waiting"; sleep 60; done
  echo "--- round $K was simulated but not collected (an earlier loop stopped): collecting it now"
  Rscript scripts/75_literature_refine.R collect . "$CROP" --round=$K --level=envelope --patience=$PAT --variant=$V || { echo "collect of round $K failed"; exit 1; }
  K=$(next_round)
fi
while (( K <= MAXR )); do
  if [[ "$(all_converged)" == "yes" ]]; then echo "every province has converged: stop"; break; fi
  USED=$(( SEEDRUNS + $(runs_so_far) )); LAST=$(last_round_runs); (( LAST == 0 )) && LAST=0
  if (( BUDGET > 0 && USED + LAST > BUDGET )); then echo "budget: $USED runs used, the last round had $LAST runs, a further round could pass the budget of $BUDGET: stop"; break; fi
  echo; echo "--- round $K (runs so far $USED of budget $BUDGET) $(date '+%F %T')"
  bash slurm/run_lit_rounds.sh --variant=$V --crops=$CROP --start-round=$K --max-rounds=$K --no-init --patience=$PAT --levels=$LEVELS --max-nodes=$NODES || { echo "round $K failed; rerun with --resume"; exit 1; }
  NEW=$(next_round); if (( NEW == K )); then echo "round $K produced no new runs: stop"; break; fi
  K=$NEW
done
echo "total runs: seed $SEEDRUNS + rounds $(runs_so_far) = $(( SEEDRUNS + $(runs_so_far) ))"

echo "--- 5/6 finalize"; Rscript scripts/92_irrigation_recalibration.R finalize . --crop=$CROP --variant=$V || exit 1
echo "--- 6/6 final run database"; Rscript scripts/77_build_final_run.R . $CROP --table=litirr || exit 1
echo
echo "done $(date '+%F %T'). Results: calibration_db/${CROP}_allocated_calibration_summary.csv  calibration_db/lit/${CROP}_litirr_best_per_region.csv  calibration_db/${CROP}_final_run_db.csv (irr_mode = allocated practice)"
echo "next:   bash slurm/submit_final_run.sh --crops=$CROP --table-for=$CROP:litirr"
