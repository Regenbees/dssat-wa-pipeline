#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-14 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/repro_one_run.sh
# =============================================================================
# REPRODUCE ONE PROVINCE RUN, DIRECT R, NO SBATCH (2026-10-14). Six Cassava tasks of the MIROC ensemble lost cells in the same
# run (Ca_F_004), stopping at different cells. This re-runs that one province run on one realization with DSSAT's console output
# on and the scratch directory KEPT, then prints DSSAT's own files (the end of WARNING.OUT, ERROR.OUT, the last season rows).
#
#   bash slurm/repro_one_run.sh [--crop=Cassava] [--run=Ca_F_004] [--scenario=hist-nat] [--real=r34i1p1f1]
#                               [--links=/p/tmp/ponraj/miroc_weather_clean/links] [--out=results_repro]
# Output: logs/repro_<run>_<scenario>_<real>.log (full DSSAT console), kept scratch printed at the end.
set -eEuo pipefail
trap 'rc=$?; echo "ERROR: repro_one_run.sh stopped at line $LINENO (exit $rc): $BASH_COMMAND" >&2' ERR
cd "$(dirname "$0")/.."
source slurm/config.env
module load "$R_MODULE" "$DSSAT_MODULE"
CROP=Cassava; RUN=Ca_F_004; SCEN=hist-nat; REAL=r34i1p1f1; LINKS=/p/tmp/ponraj/miroc_weather_clean/links; OUT=results_repro
SUFFIX=6061; Y0=1960; Y1=2018
for a in "$@"; do
  case "$a" in --crop=*) CROP="${a#*=}" ;; --run=*) RUN="${a#*=}" ;; --scenario=*) SCEN="${a#*=}" ;; --real=*) REAL="${a#*=}" ;;
    --links=*) LINKS="${a#*=}" ;; --out=*) OUT="${a#*=}" ;; *) echo "unknown option $a"; exit 2 ;; esac
done
DB="calibration_db/${CROP}_final_run_db.csv"; [[ -f "$DB" ]] || { echo "ERROR: missing $DB"; exit 2; }
WD="$LINKS/$SCEN/$REAL"; [[ -d "$WD" ]] || { echo "ERROR: missing weather folder $WD"; exit 2; }
ln=$(grep -nE "(^|,)\"?${RUN}\"?(,|$)" "$DB" | sed -n 1p | cut -d: -f1)
[[ -n "$ln" ]] || { echo "ERROR: run $RUN not found in $DB"; exit 2; }
ROW=$(( ln - 1 ))
SC="${SCRATCH_BASE:-/p/tmp/ponraj/dssat_scratch}/repro_$(date +%Y%m%d_%H%M%S)"; mkdir -p "$SC" logs
LOG="logs/repro_${RUN}_${SCEN}_${REAL}.log"
echo "=== $CROP $RUN (database row $ROW) | $SCEN $REAL | weather $WD | $(date '+%F %T') ==="
( export WEATHER_DIR="$WD" WEATHER_SUFFIX="$SUFFIX" SIM_Y0="$Y0" SIM_Y1="$Y1" SIM_ONLY=1 RESULTS_DIR="$OUT/$SCEN/$REAL" SCRATCH_DIR="$SC" \
         HPC_KEEP_SCRATCH=1 DSSAT_VERBOSE=1
  ${R_BIN:-Rscript} scripts/hpc_run_iterations.R "$CROP" --rows="$ROW:$ROW" --cores=1 --db="$DB" ) > "$LOG" 2>&1 || echo "(the R process returned a non-zero code; see $LOG)"
echo "--- end of the console log ($LOG):"; tail -n 25 "$LOG"
f=$(find "$SC" -name Summary.OUT -print -quit 2>/dev/null || true)
echo; echo "################ DSSAT files of the kept run"
if [[ -n "$f" ]]; then ${R_BIN:-Rscript} scripts/86_show_dssat_run.R "$(dirname "$f")" 6 || true
else echo "(no Summary.OUT: DSSAT produced nothing; kept scratch: $SC)"; fi
n=$(find "$OUT/$SCEN/$REAL/$CROP" -name '*_simulated_grid_year.csv.gz' -print -quit 2>/dev/null || true)
[[ -n "$n" ]] && echo "result table: $n  (rows: $(zcat "$n" | tail -n +2 | wc -l); a complete run of a 240-cell province has 14160)"
echo "kept scratch (small, delete when done): $SC"
