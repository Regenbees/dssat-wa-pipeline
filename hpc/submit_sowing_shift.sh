#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-26 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_sowing_shift.sh
# =============================================================================
# SOWING-DATE ANALYSIS (2026-10-26): every province is simulated with its CALIBRATED coefficients and management, but with the
# sowing date moved by a fixed number of days from its calibrated sowing date (scripts/hpc_common.R, environment SOW_SHIFT).
# Default shifts -20, -10, +10, +20 days. Standard management (no adaptation measure), CO2 from the weather files.
# For each shift: W5E5 1979-2017 (5 tasks) + MIROC6 hist-nat and historicalssp245, 50 realizations (500 tasks) + rasters per
# realization; one yield table (csv.gz) per scenario, realization and crop, in its own results folder:
#   results_scen_sow_m20, results_scen_sow_m10, results_scen_sow_p10, results_scen_sow_p20   (m = minus, p = plus)
# The reference (shift 0) is the standard run: results_finalrun (W5E5), results_scen_clean (MIROC; rice: results_scen_clean_rice2).
#
#   bash slurm/submit_sowing_shift.sh --verify            # minutes, direct: province row 1 of each crop on W5E5, prints the mean
#                                                         # sowing day and yield for shift 0 and every shift (do this first)
#   bash slurm/submit_sowing_shift.sh --dry-run           # prints the plan, submits nothing
#   bash slurm/submit_sowing_shift.sh                     # submits all four shifts (4 x 505 tasks)
#   options: --shifts=-20,-10,10,20  --first=50  --crops=Maize,Rice,Cassava,PearlMillet,Sorghum  --scenarios=hist-nat,historicalssp245
#            --max-parallel=30  --no-w5e5  --no-miroc  --w5e5-dir=<folder of <GridID>7941.WTH>  --links=<W5E5 link tree folder>
# Needs the cleaned MIROC weather of the standard run and the final run databases (calibration_db/<Crop>_final_run_db.csv).
set -eEuo pipefail
trap 'rc=$?; echo "ERROR: submit_sowing_shift.sh stopped at line $LINENO (exit $rc): $BASH_COMMAND" >&2' ERR
cd "$(dirname "$0")/.."
source slurm/config.env
SHIFTS="-20,-10,10,20"; FIRST=50; CROPS="Maize,Rice,Cassava,PearlMillet,Sorghum"; SCEN="hist-nat,historicalssp245"; PAR=30
DRY=0; VERIFY=0; W5=1; MI=1; W5DIR="${W5E5_DIR:-$PKG_ROOT/inputs/weather/W5E5}"; LT="${SOW_LINKS:-/p/tmp/ponraj/sow_links}"
for a in "$@"; do
  case "$a" in --shifts=*) SHIFTS="${a#*=}" ;; --first=*) FIRST="${a#*=}" ;; --crops=*) CROPS="${a#*=}" ;; --scenarios=*) SCEN="${a#*=}" ;;
    --max-parallel=*) PAR="${a#*=}" ;; --w5e5-dir=*) W5DIR="${a#*=}" ;; --links=*) LT="${a#*=}" ;; --dry-run) DRY=1 ;; --verify) VERIFY=1 ;;
    --no-w5e5) W5=0 ;; --no-miroc) MI=0 ;; *) echo "unknown option $a"; exit 2 ;; esac
done
IFS=',' read -ra SH <<< "$SHIFTS"
for s in "${SH[@]}"; do [[ "$s" =~ ^[+-]?[0-9]+$ && "$s" != 0 ]] || { echo "ERROR: shifts must be non-zero whole days, got '$s'"; exit 2; }; done
outname() { local s=$1; s=${s#+}; if (( s < 0 )); then echo "results_scen_sow_m$(( -s ))"; else echo "results_scen_sow_p$s"; fi; }
# standard management only: no adaptation measure, CO2 from the weather files
unset ADAPT_IRR ADAPT_N ADAPT_N_SPLIT CO2_PPM CO2_OPT SOW_SHIFT

if [[ "$VERIFY" == 1 ]]; then
  module load "$R_MODULE" "$DSSAT_MODULE"
  V="results_sow_verify"; rm -rf "$V"; SC="${SCRATCH_BASE:-/p/tmp/ponraj/dssat_scratch}/sow_verify_$(date +%H%M%S)"; mkdir -p "$SC" logs
  [[ -d "$W5DIR" ]] || { echo "ERROR: W5E5 weather folder not found: $W5DIR (use --w5e5-dir)"; exit 2; }
  echo "=== verify: province row 1 of each crop, W5E5 weather, shifts 0 ${SH[*]} ==="
  IFS=',' read -ra CL <<< "$CROPS"
  for c in "${CL[@]}"; do
    DB="calibration_db/${c}_final_run_db.csv"; [[ -f "$DB" ]] || { echo "  $c: no $DB"; continue; }
    for s in 0 "${SH[@]}"; do
      ( export SOW_SHIFT="$s" WEATHER_DIR="$W5DIR" SIM_Y0=1979 SIM_Y1=2017 SIM_ONLY=1 KEEP_SUMMARY_OUT=1 RESULTS_DIR="$V/s$s" SCRATCH_DIR="$SC/${c}_$s"; mkdir -p "$SCRATCH_DIR"
        ${R_BIN:-Rscript} scripts/hpc_run_iterations.R "$c" --rows=1:1 --cores=1 --db="$DB" > "logs/sow_verify_${c}_$s.log" 2>&1 ) || { echo "  $c shift $s: run FAILED, see logs/sow_verify_${c}_$s.log"; continue; }
      f=$(find "$V/s$s/$c" -name Summary.OUT -print -quit); [[ -n "$f" ]] || { echo "  $c shift $s: no Summary.OUT"; continue; }
      awk -v lab="$c" -v s="$s" '/^@/{n=NF-1; delete ix; for(i=2;i<=NF;i++) ix[$i]=i-1; next} NF>=n && /^ *[0-9]/{o=NF-n; k++; p=$(ix["PDAT"]+o); pd+=p%1000;
           h=("HWAM" in ix)?$(ix["HWAM"]+o):$(ix["HWAHF"]+o); if(h>0){hs+=h;hn++}}
         END{printf "  %-12s shift %+4d | %4d seasons | mean sowing day of year %5.1f | mean yield %6.0f kg/ha\n", lab, s, k, pd/k, (hn?hs/hn:0)}' "$f"
    done
  done
  echo "Expect: the mean sowing day moves by the shift (unless held at day 1 or 365); yields differ between shifts."
  rm -rf "$SC"; exit 0
fi

echo "=== SOWING-DATE ANALYSIS: shifts ${SH[*]} days | crops $CROPS | scenarios $SCEN | W5E5 $([[ $W5 == 1 ]] && echo yes || echo no) | standard management, CO2 from weather ==="
IFS=',' read -ra SL <<< "$SCEN"
if [[ "$MI" == 1 ]]; then
  for s in "${SL[@]}"; do for ((i = 1; i <= FIRST; i++)); do
    [[ -f "${CLEAN_OUT:-/p/tmp/ponraj/miroc_weather_clean}/links/$s/r${i}i1p1f1/.clean_done" ]] || { echo "ERROR: cleaned weather missing for $s r${i}i1p1f1: run the standard pipeline first"; exit 1; }
  done; done
fi
if [[ "$W5" == 1 ]]; then
  [[ -d "$W5DIR" ]] || { echo "ERROR: W5E5 weather folder not found: $W5DIR (use --w5e5-dir)"; exit 2; }
  mkdir -p "$LT/w5e5"; ln -sfn "$W5DIR" "$LT/w5e5/w5e5"
fi
for s in "${SH[@]}"; do
  OUT=$(outname "$s"); export SOW_SHIFT="${s#+}"
  echo; echo "--- shift ${SOW_SHIFT} days -> $OUT"
  if [[ "$DRY" == 1 ]]; then
    [[ "$W5" == 1 ]] && bash slurm/submit_scenarios.sh --links="$LT" --scenarios=w5e5 --realizations=w5e5 --suffix=7941 --y0=1979 --y1=2017 --crops="$CROPS" --max-parallel=5 --out="$OUT" --dry-run
    [[ "$MI" == 1 ]] && bash slurm/submit_miroc_all.sh --skip-prep --scenarios="$SCEN" --first="$FIRST" --crops="$CROPS" --out="$OUT" --max-parallel="$PAR" --dry-run
    continue
  fi
  mkdir -p "$OUT"; echo "SOW_SHIFT=${SOW_SHIFT} days from the calibrated sowing date, standard management, CO2 from weather, submitted $(date '+%F %T')" > "$OUT/SOWING_SHIFT.txt"
  JW=""
  if [[ "$W5" == 1 ]]; then
    TXT=$(bash slurm/submit_scenarios.sh --links="$LT" --scenarios=w5e5 --realizations=w5e5 --suffix=7941 --y0=1979 --y1=2017 --crops="$CROPS" --max-parallel=5 --out="$OUT" 2>&1) || { echo "$TXT"; exit 1; }
    echo "$TXT" | sed 's/^/    /'; JW=$(echo "$TXT" | awk '/^submitted job/ {print $3}')
    [[ -n "$JW" ]] || { echo "ERROR: the W5E5 array was not submitted"; exit 1; }
  fi
  [[ "$MI" == 1 ]] && bash slurm/submit_miroc_all.sh --skip-prep --scenarios="$SCEN" --first="$FIRST" --crops="$CROPS" --out="$OUT" --max-parallel="$PAR" ${JW:+--also-wait=$JW}
done
unset SOW_SHIFT
[[ "$DRY" == 1 ]] && { echo; echo "(dry run) nothing submitted"; exit 0; }
echo; echo "check later:  bash slurm/submit_check_all.sh   (the check includes every results_scen_sow_* folder)"
