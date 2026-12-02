#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-20 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/run_lit_rounds.sh
# =============================================================================
# LITERATURE-CONSTRAINED REFINEMENT, ALL ROUNDS IN ONE GO (2026-10-06).
# Starts from each province's best in-range round-1 run and repeats
#   design  ->  simulate (SLURM arrays, waits for them)  ->  collect
# until no province improves any more (a province stops after --patience rounds without gain)
# or --max-rounds is reached. Every candidate keeps all genetic coefficients
# inside the published range (see scripts/75_literature_refine.R).
#
# Run it on the cluster login node inside tmux or with nohup, because it stays
# alive for the whole loop (it only waits on jobs, it does no heavy computing):
#   tmux new -s lit      then      bash slurm/run_lit_rounds.sh --crops=Sorghum
#   nohup bash slurm/run_lit_rounds.sh --crops=Sorghum > logs/lit_rounds.log 2>&1 &
#
#   --max-rounds=N      last round to run (default 10). It normally ends earlier, when no province improves. To run ONE round at a time use --max-rounds=3, then --start-round=4 --no-init --max-rounds=4, and so on.
#   --start-round=K     start/resume at round K (default 3: round 1 = original sweep, round 2 = existing refinement, so the first new in-range round is 3)
#   --crops=A,B,...     default all five
#   --levels=N          new values per refined coefficient (default 3 -> at most 27 runs per province and round)
#   --level=envelope|core   literature range to respect (default envelope)
#   --patience=N        rounds without gain before a province is frozen (default 1 = stop as soon as a round brings no improvement)
#   --max-nodes=N       node ceiling per round across crops (default 100)
#   --no-init           do not (re)build the starting state - needed to resume
#   --run-name=NAME     give THIS run its own job/manifest names (e.g. --run-name=rice). Needed to start a second
#   --variant=NAME      a separate calibration line (e.g. --variant=irr, the irrigated rice variant): its own state calibration_db/lit_NAME/ and results
#                       results_lit_NAME/. Its starting state comes from 92_irrigation_recalibration.R (seed, collect0), so use --start-round=3 --no-init.
#   --reinit            discard the saved state of the listed crops and start them again from scratch (by default a finished crop is skipped and an unfinished one makes the script stop)
#                       loop for other crops while the first is still running; never share a name between two live loops.
#
# Needs in calibration_db/literature_screen/: <Crop>_database_screen.csv and
# literature_envelope.csv (from 73_literature_coefficient_screen.R on the PC).
set -uo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
load_modules "$R_MODULE"
RUNNAME=""; VARIANT=""; REINIT=0; MAXR=10; START=3; CROPS="Maize,Rice,Cassava,PearlMillet,Sorghum"; LEVELS=3; LEVEL=envelope; PATIENCE=1; NODES=100; INIT=1
for a in "$@"; do
  case "$a" in
    --max-rounds=*) MAXR="${a#*=}" ;; --start-round=*) START="${a#*=}" ;; --crops=*) CROPS="${a#*=}" ;;
    --levels=*) LEVELS="${a#*=}" ;; --level=*) LEVEL="${a#*=}" ;; --patience=*) PATIENCE="${a#*=}" ;;
    --max-nodes=*) NODES="${a#*=}" ;; --no-init) INIT=0 ;; --run-name=*) RUNNAME="${a#*=}" ;; --variant=*) VARIANT="${a#*=}" ;; --reinit) REINIT=1 ;;
    *) echo "unknown option $a"; exit 2 ;;
  esac
done
VSUF=""; [[ -n "$VARIANT" ]] && VSUF="_$VARIANT"
OPT="--level=$LEVEL --patience=$PATIENCE${VARIANT:+ --variant=$VARIANT}"
TAGS="${VARIANT}${RUNNAME}"   # job/manifest tag: a variant loop never collides with the standard loop
fill() { sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' -e "s/__TIME__/$HPC_TIME/" "$1"; }
IFS=',' read -ra CL <<< "$CROPS"
mkdir -p logs

if [[ -n "$VARIANT" ]]; then
  for c in "${CL[@]}"; do [[ -f "calibration_db/lit${VSUF}/${c}_incumbent.csv" ]] || { echo "ERROR: no state calibration_db/lit${VSUF}/${c}_incumbent.csv: run 92_irrigation_recalibration.R seed and collect0 first"; exit 1; }; done
elif [[ "$INIT" == 1 && "$START" == 3 ]]; then
  # Crops that already have literature-run state are never silently restarted:
  #   all provinces converged  -> finished, kept exactly as they are (skipped here)
  #   still open               -> a loop for that crop is unfinished or was interrupted: stop and say how to resume
  #   --reinit                 -> start every listed crop again from scratch (discards its state)
  FRESH=()
  for c in "${CL[@]}"; do
    f="calibration_db/lit/${c}_incumbent.csv"
    if [[ -f "$f" && "$REINIT" != 1 ]]; then
      st=$(Rscript -e "i <- read.csv('$f'); cat(if (all(i\$converged)) 'done' else 'open')")
      if [[ "$st" == "done" ]]; then echo "$c: already finished (every province converged) - kept as it is, not run again"
      else
        echo "ERROR: $c has an UNFINISHED literature run (state in $f)."
        echo "  - if its loop is still running in tmux, wait for it;"
        echo "  - if it was interrupted, resume it:  bash slurm/run_lit_rounds.sh --crops=$c --start-round=N --no-init   (N = first round not yet scored);"
        echo "  - to throw its state away and start over, add --reinit."
        exit 1
      fi
    else FRESH+=("$c"); fi
  done
  if (( ${#FRESH[@]} == 0 )); then echo "nothing to run: every listed crop is already finished"; exit 0; fi
  CL=("${FRESH[@]}"); CROPS=$(IFS=,; echo "${FRESH[*]}")
  echo "crops to run now: $CROPS"
  if [[ -d results2 ]]; then
    echo "=== in-range runs of the existing round 2 (extra starting candidates) ==="
    Rscript scripts/76_round2_within_range.R . "$CROPS" --level=$LEVEL || echo "(76_round2_within_range.R failed - continuing from round 1 only)"
  fi
  echo "=== init: starting from the best in-range runs of rounds 1 and 2 ($(date '+%F %T')) ==="
  Rscript scripts/75_literature_refine.R init . "$CROPS" $OPT || { echo "init failed"; exit 1; }
fi

for (( k=START; k<=MAXR; k++ )); do
  echo; echo "=== round $k: design ($(date '+%F %T')) ==="
  Rscript scripts/75_literature_refine.R design . "$CROPS" --round=$k --levels-per-param=$LEVELS $OPT || { echo "design failed"; exit 1; }
  ACTIVE=()
  for c in "${CL[@]}"; do
    if [[ -n "$(find "calibration_db/lit${VSUF}/R$k/$c" -name '*.csv' 2>/dev/null | head -1)" ]]; then ACTIVE+=("$c"); fi
  done
  if (( ${#ACTIVE[@]} == 0 )); then echo "every province has converged - nothing left to simulate"; break; fi
  ACT=$(IFS=,; echo "${ACTIVE[*]}")
  echo "round $k: simulating ${ACT}"
  Rscript scripts/49_build_round2_slurm.R . --design-subdir=lit${VSUF}/R$k --results-dir=results_lit${VSUF}/R$k --tag=litR${k}${TAGS} --post=none \
      --max-total-nodes=$NODES --cores-per-node=${CORES_PER_NODE:-100} || { echo "SLURM build failed"; exit 1; }
  PIDS=()
  for f in slurm/job_*_litR${k}${TAGS}.sbatch; do
    fill "$f" > "slurm/.$(basename "$f").tmp"
    ( sbatch --wait --parsable "slurm/.$(basename "$f").tmp" > "logs/lit_R${k}_$(basename "$f" .sbatch).jobid" 2>&1; rm -f "slurm/.$(basename "$f").tmp" ) &
    PIDS+=($!)
  done
  for p in "${PIDS[@]}"; do wait "$p"; done
  echo "round $k: simulations finished ($(date '+%F %T')); collecting"
  Rscript scripts/75_literature_refine.R collect . "$ACT" --round=$k $OPT || { echo "collect failed"; exit 1; }
done

echo; echo "=== final status ==="
Rscript scripts/75_literature_refine.R status . "$CROPS" $OPT
echo "best in-range sets: calibration_db/lit${VSUF}/<Crop>_litfinal_best_per_region.csv"
echo "round log:          calibration_db/lit${VSUF}/lit_round_log.csv"
