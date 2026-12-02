#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-23
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : run_all.sh (of the DSSAT West Africa run package)
# =============================================================================
# RUN MANY SIMULATION FOLDERS, several at the same time (each folder = one DSSAT process on one core).
#
#   bash run_all.sh [--match=<text>] [--weather=<folder>] [-j N] [--force] [--list]
#
#   --match     only folders whose path contains this text, e.g. --match=A_fixed_sowing_date/standard/w5e5   or   --match=Maize
#               (several: --match=standard/w5e5,adapt_irr/w5e5)
#   --weather   weather folder for all chosen folders; needed for miroc6 folders, e.g. --weather=weather/MIROC6_hist-nat_r1i1p1f1
#               (w5e5 folders use weather/W5E5 by default; without --weather the miroc6 folders are skipped)
#   -j N        folders at the same time (default 4)
#   --list      only list the folders that would run
# Log: outputs/RUN_ALL_<date>_<time>.log, one line per folder (OK / FAILED).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MATCH=""; WTH=""; J=4; FORCE=""; LIST=0
while [[ $# -gt 0 ]]; do case "$1" in
  --match=*) MATCH="${1#*=}" ;; --weather=*) WTH="${1#*=}" ;; -j) J="$2"; shift ;; -j*) J="${1#-j}" ;; --force) FORCE="--force" ;; --list) LIST=1 ;;
  -h|--help) sed -n '8,19p' "$0"; exit 0 ;; *) echo "unknown option $1"; exit 2 ;; esac; shift; done
[[ -n "$WTH" ]] && { [[ -d "$WTH" ]] || { echo "ERROR: weather folder $WTH not found"; exit 2; }; WTH="$(cd "$WTH" && pwd)"; }
ALL=(); while IFS= read -r d; do ALL+=("$d"); done < <(find "$HERE/simulations" -name DSSBatch.v48 | sed 's#/DSSBatch\.v48$##' | sort)
SEL=()
for d in "${ALL[@]}"; do
  if [[ -n "$MATCH" ]]; then ok=0; IFS=',' read -ra M <<< "$MATCH"; for m in "${M[@]}"; do [[ "$d" == *"$m"* ]] && ok=1; done; [[ $ok == 1 ]] || continue; fi
  [[ "$d" == *miroc6* && -z "$WTH" ]] && continue
  SEL+=("$d")
done
[[ ${#SEL[@]} -gt 0 ]] || { echo "no folder chosen (miroc6 folders need --weather)"; exit 2; }
if [[ $LIST == 1 ]]; then printf '%s\n' "${SEL[@]#$HERE/}"; echo "${#SEL[@]} folders"; exit 0; fi
mkdir -p "$HERE/outputs"; LOG="$HERE/outputs/RUN_ALL_$(date +%Y%m%d_%H%M%S).log"
echo "${#SEL[@]} folders, $J at a time; log $LOG"
run1() { local d="$1" w="$2" f="$3" l="$4" o
  o=$(bash "$HERE/run_dssat.sh" "$d" ${w:+--weather="$w"} $f 2>&1); local rc=$?
  echo "$(date '+%F %T') $([[ $rc == 0 ]] && echo OK || echo FAILED) ${d#$HERE/}  $(echo "$o" | tail -1)" | tee -a "$l"; }
export -f run1; export HERE
printf '%s\0' "${SEL[@]}" | xargs -0 -P "$J" -I{} bash -c 'run1 "$@"' _ {} "$WTH" "$FORCE" "$LOG"
echo "finished: $(grep -c ' OK ' "$LOG") OK, $(grep -c ' FAILED ' "$LOG") FAILED  ($LOG)"
