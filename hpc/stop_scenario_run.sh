#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-26 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/stop_scenario_run.sh
# =============================================================================
# STOP AND REMOVE ONE SCENARIO RUN (2026-10-26; written to replace the 380 ppm CO2 run by 284 ppm).
# Finds the SLURM jobs of the run, cancels them and deletes its result folder, W5E5 link tree and scratch folders.
# Default = the CO2 380 ppm run. Nothing is cancelled or deleted without --yes (first run it without, read the list).
#
#   bash slurm/stop_scenario_run.sh                                  # dry run: shows the jobs and folders it would remove
#   bash slurm/stop_scenario_run.sh --yes                            # cancel + delete
#   bash slurm/stop_scenario_run.sh --jobs=2712345,2712346 --yes     # give the job IDs yourself if the search finds none
#   options: --out=results_scen_co2380  --links=$WORK_BASE/co2380_links  --window=90 (seconds around the W5E5 submission)
#
# How the jobs are found: the W5E5 part of the run is the only job whose task logs (logs/scen_<job>_<task>.out) name the run's
# W5E5 link folder; its MIROC array and raster job were submitted by the same command within seconds, so every job of this user
# submitted within --window seconds of it belongs to the same run.
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env                                   # WORK_BASE and the other folders of this cluster
OUT="results_scen_co2380"; LT="$WORK_BASE/co2380_links"; WIN=90; YES=0; JOBS=""
for a in "$@"; do
  case "$a" in --out=*) OUT="${a#*=}" ;; --links=*) LT="${a#*=}" ;; --window=*) WIN="${a#*=}" ;; --jobs=*) JOBS="${a#*=}" ;; --yes) YES=1 ;;
    *) echo "unknown option $a"; exit 2 ;; esac
done
[[ "$OUT" == results_scen_* ]] || { echo "ERROR: --out must be a results_scen_* folder, got $OUT"; exit 2; }
echo "=== run to remove: $OUT (W5E5 links $LT) ==="

if [[ -z "$JOBS" ]]; then
  W5=$(grep -l -- "$LT" logs/scen_*.out 2>/dev/null | sed -E 's#.*/scen_([0-9]+)_[0-9]+\.out#\1#' | sort -u | head -1 || true)
  if [[ -n "$W5" ]]; then
    T0=$(sacct -n -X -j "$W5" --format=Submit%25 | head -1 | xargs)
    E0=$(date -d "$T0" +%s)
    echo "W5E5 job of this run: $W5 (submitted $T0); jobs submitted within ${WIN}s:"
    # select on the SUBMIT time (sacct -S/-E would select on activity and also catch older arrays that are still running)
    JOBS=$(sacct -n -X -u "$USER" -S "$(date -d "@$((E0 - 86400))" +%Y-%m-%dT%H:%M:%S)" --format=JobID%30,Submit%25 \
           | while read -r id t; do [[ -z "$t" || "$t" == Unknown ]] && continue; e=$(date -d "$t" +%s); d=$(( e > E0 ? e - E0 : E0 - e ))
               (( d <= WIN )) && echo "${id%%_*}"; done | sort -u | paste -sd, -)
  else
    echo "No task log names $LT (the W5E5 part never started?). Give the job IDs with --jobs=... (see: squeue -u \$USER)."
  fi
fi
if [[ -n "$JOBS" ]]; then
  echo; sacct -X -j "$JOBS" --format=JobID%22,JobName%20,Submit%20,State%12 | sed -E '/^-+/d' | awk 'NR==1 || !seen[$1]++' | head -60
fi
echo; echo "folders to delete:"
for d in "$OUT" "$LT" results_co2_verify; do [[ -e "$d" ]] && echo "  $d ($(find "$d" -type f 2>/dev/null | wc -l) files)"; done
ls -d $WORK_BASE/dssat_scratch/scen/"$(basename "$OUT")"_* 2>/dev/null | sed 's/^/  /' | head -5
n=$(ls -d $WORK_BASE/dssat_scratch/scen/"$(basename "$OUT")"_* 2>/dev/null | wc -l); (( n > 5 )) && echo "  ... $n scratch folders in total"

if [[ "$YES" != 1 ]]; then echo; echo "DRY RUN: nothing changed. If the jobs above are the $OUT run (and only those), rerun with --yes."; exit 0; fi
if [[ -n "$JOBS" ]]; then
  echo; echo "cancelling: $JOBS"; scancel ${JOBS//,/ } || true
  for i in $(seq 1 24); do left=$(squeue -h -j "$JOBS" 2>/dev/null | wc -l); (( left == 0 )) && break; sleep 5; done
  echo "jobs still listed: $(squeue -h -j "$JOBS" 2>/dev/null | wc -l)"
fi
rm -rf "$OUT" "$LT" results_co2_verify $WORK_BASE/dssat_scratch/scen/"$(basename "$OUT")"_*
echo "deleted. Remaining: $(ls -d "$OUT" "$LT" 2>/dev/null | wc -l) of the folders; logs/ kept."
