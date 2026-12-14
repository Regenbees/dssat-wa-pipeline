#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-25 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_scenarios.sh
# =============================================================================
# SCENARIO ENSEMBLE RUN (2026-10-11): build the task list and submit one SLURM array.
#
#   bash slurm/submit_scenarios.sh --links=<renamed weather tree> [--scenarios=hist-nat,historicalssp245]
#        [--realizations=r1i1p1f1,r2i1p1f1 | --first=N] [--crops=Maize,Rice,Cassava,PearlMillet,Sorghum]
#        [--suffix=6061] [--y0=1960] [--y1=2018] [--max-parallel=20] [--out=results_scen] [--dry-run]
#        [--after=<jobid> --assume-links]
#
#   --links           the tree built by scripts/miroc_weather_audit_link.sh --apply  (<out>/links)
#   --realizations    explicit list, or --first=N for the first N realizations (r1i1p1f1 ... rNi1p1f1)
#   --suffix/--y0/--y1  YY+NN of the weather files, first and last simulated year. The weather record
#                     must be at least 2 years longer than the last simulated year (a long season at the
#                     end otherwise crashes the batch), so y1 = last weather year - 2.
#   --max-parallel    how many array tasks may run at the same time (one node each)
#   --after=<jobid>   start only when that job has finished successfully (the weather-link job)
#   --assume-links    do not look for the links now (they are still being built): realizations are
#                     taken as r1i1p1f1 ... r<N>i1p1f1 and the folder checks are skipped
#
# One task = (scenario, realization, crop). Resubmitting skips tasks whose output file already exists.
set -eEuo pipefail
# never exit silently (2026-10-12): the first CO2-swap submission printed nothing and submitted nothing
trap 'rc=$?; echo "ERROR: submit_scenarios.sh stopped at line $LINENO (exit $rc): $BASH_COMMAND" >&2' ERR
cd "$(dirname "$0")/.."
echo "=== submit_scenarios: package $PWD"
source slurm/config.env
load_modules "$R_MODULE"
LINKS=""; SCEN="hist-nat,historicalssp245"; REAL=""; FIRST=""; CROPS="Maize,Rice,Cassava,PearlMillet,Sorghum"
SUFFIX="6061"; Y0=1960; Y1=2018; PAR=20; OUT="results_scen"; DRY=0; AFTER=""; ASSUME=0
for a in "$@"; do
  case "$a" in
    --links=*) LINKS="${a#*=}" ;; --scenarios=*) SCEN="${a#*=}" ;; --realizations=*) REAL="${a#*=}" ;; --first=*) FIRST="${a#*=}" ;;
    --crops=*) CROPS="${a#*=}" ;; --suffix=*) SUFFIX="${a#*=}" ;; --y0=*) Y0="${a#*=}" ;; --y1=*) Y1="${a#*=}" ;;
    --max-parallel=*) PAR="${a#*=}" ;; --out=*) OUT="${a#*=}" ;; --dry-run) DRY=1 ;;
    --after=*) AFTER="${a#*=}" ;; --assume-links) ASSUME=1 ;;
    *) echo "unknown option $a"; exit 2 ;;
  esac
done
[[ -n "$LINKS" ]] || { echo "ERROR: --links=<dir> is required"; exit 2; }
[[ "$ASSUME" == 1 || -d "$LINKS" ]] || { echo "ERROR: $LINKS does not exist (build it with miroc_weather_audit_link.sh --apply, or use --assume-links with --after=<job>)"; exit 2; }
IFS=',' read -ra SL <<< "$SCEN"; IFS=',' read -ra CL <<< "$CROPS"
mkdir -p logs slurm/scenario_manifests
MAN="slurm/scenario_manifests/manifest_$(date +%Y%m%d_%H%M%S)_$$.csv"; : > "$MAN"   # one file per submission: running tasks keep reading theirs
for s in "${SL[@]}"; do
  [[ "$ASSUME" == 1 || -d "$LINKS/$s" ]] || { echo "ERROR: no scenario folder $LINKS/$s"; exit 2; }
  if [[ -n "$REAL" ]]; then IFS=',' read -ra RL <<< "$REAL"
  elif [[ "$ASSUME" == 1 ]]; then RL=(); for ((i = 1; i <= ${FIRST:-50}; i++)); do RL+=("r${i}i1p1f1"); done
  else mapfile -t RL < <(ls "$LINKS/$s" | sort -V); if [[ -n "$FIRST" ]]; then RL=("${RL[@]:0:$FIRST}"); fi; fi
  for r in "${RL[@]}"; do
    d="$LINKS/$s/$r"
    if [[ "$ASSUME" != 1 ]]; then
      [[ -d "$d" ]] || { echo "ERROR: no folder $d"; exit 2; }
      # no pipes here: find does the counting and takes the first name by itself
      # "$d/" (trailing slash): find follows a symlinked weather folder (the W5E5 link of the CO2 and adaptation runs, 2026-10-25)
      n=$(find "$d/" -maxdepth 1 -name '*.WTH' | wc -l); smp=$(find "$d/" -maxdepth 1 -name '*.WTH' -print -quit); smp="${smp##*/}"
      echo "  $s/$r: $n weather files, first $smp"
      [[ -n "$smp" ]] || { echo "ERROR: $d contains no *.WTH files"; exit 2; }
      [[ "$smp" == *"${SUFFIX}.WTH" ]] || { echo "ERROR: $d contains $smp - does not end in ${SUFFIX}.WTH (check --suffix)"; exit 2; }
      (( n >= 2359 )) || echo "WARNING: $d has only $n weather files (expected 2359)"
    fi
    for c in "${CL[@]}"; do
      # SCEN_MISSING_ONLY=1 (2026-11-04): leave out tasks whose table exists, so a resubmission creates no logs for finished tasks
      [[ "${SCEN_MISSING_ONLY:-0}" == 1 && -f "$OUT/$s/$r/$c/${c}_simulated_grid_year.csv.gz" ]] && continue
      echo "$s,$r,$c" >> "$MAN"; done
  done
done
N=$(wc -l < "$MAN"); PAR=${JOB_AT_ONCE:-$PAR}   # JOB_AT_ONCE, JOB_CPUS, JOB_TIME: set by the menu (plan_parallel)
if (( N == 0 )); then echo "tasks: 0 - every table of $OUT ($SCEN) exists already, nothing submitted"; rm -f "$MAN"; exit 0; fi
echo "tasks: $N  (scenarios: $SCEN | crops: $CROPS | years $Y0-$Y1 | suffix $SUFFIX | max $PAR in parallel${AFTER:+ | starts after job $AFTER})"
head -3 "$MAN"; if [[ $N -gt 3 ]]; then echo "..."; fi
fill() { sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' "$1"; }
fill slurm/job_scenario.sbatch > slurm/.job_scenario.tmp
export SCEN_MANIFEST="$PWD/$MAN" SCEN_LINKS="$LINKS" SCEN_SUFFIX="$SUFFIX" SCEN_Y0="$Y0" SCEN_Y1="$Y1" SCEN_OUT="$OUT"
DEP=(); if [[ -n "$AFTER" ]]; then DEP=(--dependency=afterok:"$AFTER"); fi
JX=(${JOB_CPUS:+--cpus-per-task=$JOB_CPUS} ${JOB_TIME:+--time=$JOB_TIME})   # menu: plan_parallel
if [[ "$DRY" == 1 ]]; then echo "(dry run) sbatch --array=1-$N%$PAR ${JX[*]:-} ${DEP[*]:-} slurm/job_scenario.sbatch"; rm -f slurm/.job_scenario.tmp; exit 0; fi
J=$(sbatch --parsable --array=1-"$N"%"$PAR" ${JX[@]+"${JX[@]}"} "${DEP[@]}" --export=ALL slurm/.job_scenario.tmp); rm -f slurm/.job_scenario.tmp
echo "submitted job $J"
echo "watch:   squeue -u \$USER        logs: $PKG_ROOT/logs/scen_${J}_<task>.out"
echo "results: $PKG_ROOT/$OUT/<scenario>/<realization>/<Crop>/<Crop>_simulated_grid_year.csv.gz"
echo "check:   Rscript scripts/81_check_scenario_output.R . $OUT"
