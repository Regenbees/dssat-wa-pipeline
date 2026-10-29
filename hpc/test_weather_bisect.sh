#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-13 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/test_weather_bisect.sh
# =============================================================================
# WEATHER BISECT (2026-10-13), direct R, no sbatch. Finds WHICH weather column makes DSSAT return zero yield on the
# hist-nat files. The CO2 swap alone did not help, so the cause is in SRAD, TMAX, TMIN or RAIN (or in how the files read).
#
# Variants of realization r1 (hist-nat weather, chosen columns taken from historicalssp245, rest unchanged):
#   hist-nat                  as delivered                         (expected: ~0% valid)
#   col_SRAD                  SRAD from historical
#   col_TMAX_TMIN             TMAX and TMIN from historical
#   col_RAIN                  RAIN from historical
#   col_SRAD_TMAX_TMIN_RAIN   all four weather columns from historical, CO2 stays hist-nat  (expected: valid)
#   historical                as delivered                         (expected: ~97% valid)
# Each variant simulates provinces ROWS of the crop with its finalized coefficients, 1960-2018, one core per province.
# For hist-nat and historical the scratch directory is KEPT, and DSSAT's own WARNING/ERROR/Overview/Summary files are shown.
#
#   bash slurm/test_weather_bisect.sh [--crop=Maize] [--rows=1:6] [--links=/p/tmp/ponraj/miroc_weather/links]
#                                     [--work=/p/tmp/ponraj/miroc_bisect] [--real=r1i1p1f1] [--out=results_bisect]
set -eEuo pipefail
trap 'rc=$?; echo "ERROR: test_weather_bisect.sh stopped at line $LINENO (exit $rc): $BASH_COMMAND" >&2' ERR
cd "$(dirname "$0")/.."
source slurm/config.env
module load "$R_MODULE" "$DSSAT_MODULE"
CROP=Maize; ROWS="1:6"; LINKS="/p/tmp/ponraj/miroc_weather/links"; WORK="/p/tmp/ponraj/miroc_bisect"; REAL="r1i1p1f1"; OUT="results_bisect"
SUFFIX=6061; Y0=1960; Y1=2018; NEED="${BISECT_NEED:-2359}"   # files expected per weather folder
for a in "$@"; do
  case "$a" in --crop=*) CROP="${a#*=}" ;; --rows=*) ROWS="${a#*=}" ;; --links=*) LINKS="${a#*=}" ;; --work=*) WORK="${a#*=}" ;;
    --real=*) REAL="${a#*=}" ;; --out=*) OUT="${a#*=}" ;; *) echo "unknown option $a"; exit 2 ;; esac
done
R_FROM="${ROWS%%:*}"; R_TO="${ROWS##*:}"; NCORE=$(( R_TO - R_FROM + 1 ))
DB="calibration_db/${CROP}_final_run_db.csv"; [[ -f "$DB" ]] || { echo "ERROR: missing $DB"; exit 2; }
[[ -d "$LINKS/hist-nat/$REAL" && -d "$LINKS/historicalssp245/$REAL" ]] || { echo "ERROR: weather links missing under $LINKS"; exit 2; }
mkdir -p "$WORK" "$OUT"; STAMP=$(date +%Y%m%d_%H%M%S)
echo "=== weather bisect: $CROP rows $ROWS | years $Y0-$Y1 | $(hostname) $(date '+%F %T') ==="

# ---- build the column-swapped trees (skipped when already complete) ----
build() {   # name columns
  local name="$1" cols="$2" d="$WORK/$1/links/hist-nat/$REAL" n=0
  [[ -d "$d" ]] && n=$(find "$d" -maxdepth 1 -name '*.WTH' | wc -l)
  if (( n >= NEED )); then echo "  $name: tree complete ($n files)"; return; fi
  echo "  $name: building (columns $cols from historicalssp245) ..."
  bash scripts/miroc_co2_swap.sh --links="$LINKS" --out="$WORK/$name" --scenario=hist-nat --co2-from=historicalssp245 --realization="$REAL" --columns="$cols" > "logs/bisect_build_${name}.log" 2>&1
  n=$(find "$d" -maxdepth 1 -name '*.WTH' | wc -l); echo "  $name: $n files"
  (( n >= NEED )) || { echo "ERROR: $name has only $n files, see logs/bisect_build_${name}.log"; exit 1; }
}
mkdir -p logs
build col_SRAD SRAD
build col_TMAX_TMIN TMAX,TMIN
build col_RAIN RAIN
build col_SRAD_TMAX_TMIN_RAIN SRAD,TMAX,TMIN,RAIN

# ---- run the variants ----
declare -A WD=( [hist-nat]="$LINKS/hist-nat/$REAL" [col_SRAD]="$WORK/col_SRAD/links/hist-nat/$REAL" [col_TMAX_TMIN]="$WORK/col_TMAX_TMIN/links/hist-nat/$REAL"
                [col_RAIN]="$WORK/col_RAIN/links/hist-nat/$REAL" [col_SRAD_TMAX_TMIN_RAIN]="$WORK/col_SRAD_TMAX_TMIN_RAIN/links/hist-nat/$REAL"
                [historical]="$LINKS/historicalssp245/$REAL" )
SC="${SCRATCH_BASE:-/p/tmp/ponraj/dssat_scratch}/bisect_${STAMP}"
for v in hist-nat col_SRAD col_TMAX_TMIN col_RAIN col_SRAD_TMAX_TMIN_RAIN historical; do
  rm -f "$OUT/$v/$CROP/${CROP}_simulated_grid_year.csv.gz"; mkdir -p "$SC/$v"
  keep=""; [[ "$v" == hist-nat || "$v" == historical ]] && keep=1
  t0=$(date +%s)
  ( export WEATHER_DIR="${WD[$v]}" WEATHER_SUFFIX="$SUFFIX" SIM_Y0="$Y0" SIM_Y1="$Y1" SIM_ONLY=1 RESULTS_DIR="$OUT/$v" SCRATCH_DIR="$SC/$v" HPC_KEEP_SCRATCH="$keep"
    ${R_BIN:-Rscript} scripts/hpc_run_iterations.R "$CROP" --rows="$ROWS" --cores="$NCORE" --db="$DB" > "logs/bisect_run_${v}.log" 2>&1 ) \
    && echo "  $v: done in $(( $(date +%s) - t0 )) s" || echo "  $v: FAILED (logs/bisect_run_${v}.log)"
done

echo; ${R_BIN:-Rscript} scripts/87_summarize_bisect.R . "$OUT" "$CROP" || true
for v in hist-nat historical; do
  f=$(find "$SC/$v" -name Summary.OUT -print -quit 2>/dev/null || true)
  echo; echo "################ DSSAT files of one kept run, weather = $v"
  if [[ -n "$f" ]]; then ${R_BIN:-Rscript} scripts/86_show_dssat_run.R "$(dirname "$f")" 6 || true
  else echo "(no Summary.OUT was written: DSSAT did not finish; see logs/bisect_run_${v}.log)"; fi
done
echo; echo "kept scratch (small, delete when done): $SC"
