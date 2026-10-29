#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-16 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/test_one_province_per_crop.sh
# =============================================================================
# ONE-PROVINCE TEST PER CROP (2026-10-13), direct R, no sbatch, one core per crop.
# For every crop, simulates ONE province (row ROW of calibration_db/<Crop>_final_run_db.csv) for 1960-2018 on three
# weather sets of realization r1, with the finalized coefficients, and times each run:
#   hist-nat        the weather as delivered (CO2 284.7 ppm)
#   hist-nat_co2    the same weather with the historical CO2 column (miroc_co2_swap.sh)
#   historical      historicalssp245
# Crops run side by side (one core each), the three weather sets one after the other.
# Afterwards scripts/85_summarize_one_province_test.R prints valid share and yield per crop and weather set.
#
#   bash slurm/test_one_province_per_crop.sh [--row=1] [--crops=Maize,Rice,Cassava,PearlMillet,Sorghum] [--out=results_test]
#                                            [--links=/p/tmp/ponraj/miroc_weather/links] [--swap-links=/p/tmp/ponraj/miroc_co2test/links]
#                                            [--real=r1i1p1f1] [--suffix=6061] [--y0=1960] [--y1=2018]
# Logs: logs/test1_<Crop>.log      Output: <out>/<set>/<Crop>/<Crop>_simulated_grid_year.csv.gz and <out>/timing.csv
set -eEuo pipefail
trap 'rc=$?; echo "ERROR: test_one_province_per_crop.sh stopped at line $LINENO (exit $rc): $BASH_COMMAND" >&2' ERR
cd "$(dirname "$0")/.."
source slurm/config.env
module load "$R_MODULE" "$DSSAT_MODULE"
ROW=1; CROPS="Maize,Rice,Cassava,PearlMillet,Sorghum"; OUT="results_test"; REAL="r1i1p1f1"; SUFFIX=6061; Y0=1960; Y1=2018
LINKS="/p/tmp/ponraj/miroc_weather/links"; SWAP="/p/tmp/ponraj/miroc_co2test/links"
for a in "$@"; do
  case "$a" in --row=*) ROW="${a#*=}" ;; --crops=*) CROPS="${a#*=}" ;; --out=*) OUT="${a#*=}" ;; --links=*) LINKS="${a#*=}" ;;
    --swap-links=*) SWAP="${a#*=}" ;; --real=*) REAL="${a#*=}" ;; --suffix=*) SUFFIX="${a#*=}" ;; --y0=*) Y0="${a#*=}" ;; --y1=*) Y1="${a#*=}" ;;
    *) echo "unknown option $a"; exit 2 ;; esac
done
IFS=',' read -ra CL <<< "$CROPS"
declare -A WD=( [hist-nat]="$LINKS/hist-nat/$REAL" [hist-nat_co2]="$SWAP/hist-nat/$REAL" [historical]="$LINKS/historicalssp245/$REAL" )
# the CO2-swap set is optional (only exists if scripts/miroc_co2_swap.sh was run); hist-nat and historical are required
SETS=(hist-nat); if [[ -d "${WD[hist-nat_co2]}" ]]; then SETS+=(hist-nat_co2); else echo "note: no CO2-swap folder ${WD[hist-nat_co2]}: that weather set is skipped"; fi
SETS+=(historical)
for s in "${SETS[@]}"; do [[ -d "${WD[$s]}" ]] || { echo "ERROR: missing weather folder for $s: ${WD[$s]}"; exit 2; }; done
for c in "${CL[@]}"; do [[ -f "calibration_db/${c}_final_run_db.csv" ]] || { echo "ERROR: missing calibration_db/${c}_final_run_db.csv"; exit 2; }; done
mkdir -p logs "$OUT"; STAMP=$(date +%Y%m%d_%H%M%S); TIMING="$OUT/timing.csv"; echo "crop,set,seconds,rc" > "$TIMING"
echo "=== one province (row $ROW) per crop: $CROPS | years $Y0-$Y1 | weather sets: ${SETS[*]} | $(hostname) $(date '+%F %T') ==="

one_crop() {
  local c="$1" s t0 rc scratch
  for s in "${SETS[@]}"; do
    rm -f "$OUT/$s/$c/${c}_simulated_grid_year.csv.gz"
    scratch="${SCRATCH_BASE:-/p/tmp/ponraj/dssat_scratch}/test1_${STAMP}/${s}_${c}"; mkdir -p "$scratch"
    t0=$(date +%s); rc=0
    ( export WEATHER_DIR="${WD[$s]}" WEATHER_SUFFIX="$SUFFIX" SIM_Y0="$Y0" SIM_Y1="$Y1" SIM_ONLY=1 RESULTS_DIR="$OUT/$s" SCRATCH_DIR="$scratch"
      echo "--- $c / $s ($(date '+%T'))"
      ${R_BIN:-Rscript} scripts/hpc_run_iterations.R "$c" --rows="$ROW:$ROW" --cores=1 --db="calibration_db/${c}_final_run_db.csv" ) || rc=$?
    echo "$c,$s,$(( $(date +%s) - t0 )),$rc" >> "$TIMING"
    rm -rf "${scratch:?}"
  done
}
PIDS=(); for c in "${CL[@]}"; do one_crop "$c" > "logs/test1_${c}.log" 2>&1 & PIDS+=($!); done
FAIL=0; for i in "${!PIDS[@]}"; do
  if wait "${PIDS[$i]}"; then echo "  ${CL[$i]}: finished   (log: logs/test1_${CL[$i]}.log)"; else echo "  ${CL[$i]}: FAILED     (log: logs/test1_${CL[$i]}.log)"; FAIL=1; fi
done
echo; echo "timing (seconds per run):"; column -s, -t "$TIMING" 2>/dev/null || cat "$TIMING"
echo; ${R_BIN:-Rscript} scripts/85_summarize_one_province_test.R . "$OUT" "$CROPS" "$(IFS=,; echo "${SETS[*]}")" || true
exit $FAIL
