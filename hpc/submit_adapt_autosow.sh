#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-02
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_adapt_autosow.sh
# =============================================================================
# ADAPTATION RUN: AUTOMATIC SOWING. Every grid cell is sown automatically with its highest-yield setting from the window
# tuning (soil water threshold, depth checked, window around the calibrated sowing date; forced on the last day of the
# window), everything else as calibrated. Maize, rice (non-irrigated cells; irrigated cells keep their fixed date),
# sorghum, pearl millet; cassava keeps fixed planting dates. Climates as the other adaptation runs: W5E5 1979-2017 and
# MIROC6 hist-nat and historical, 50 realizations. Results: results_scen_adapt_autosow (same layout as the other runs, so
# the checks and the report databases handle it like results_scen_sow_*).
#   bash slurm/submit_adapt_autosow.sh --verify      one province per crop with W5E5, fixed against automatic sowing (minutes)
#   bash slurm/submit_adapt_autosow.sh --dry-run
#   bash slurm/submit_adapt_autosow.sh [--crops=Maize,Rice,Sorghum,PearlMillet] [--first=50] [--choice=adapt] [--no-w5e5] [--no-miroc]
set -eEuo pipefail
trap 'rc=$?; echo "ERROR: submit_adapt_autosow.sh stopped at line $LINENO (exit $rc): $BASH_COMMAND" >&2' ERR
cd "$(dirname "$0")/.."
source slurm/config.env
CROPS="Maize,Rice,Sorghum,PearlMillet"; FIRST=50; SCEN="hist-nat,historicalssp245"; PAR=30; CH=adapt
DRY=0; VERIFY=0; W5=1; MI=1; RESUME=0; W5DIR="${W5E5_DIR:-$PKG_ROOT/inputs/weather/W5E5}"; LT="${SOW_LINKS:-$WORK_BASE/sow_links}"
for a in "$@"; do
  case "$a" in --crops=*) CROPS="${a#*=}" ;; --first=*) FIRST="${a#*=}" ;; --scenarios=*) SCEN="${a#*=}" ;; --choice=*) CH="${a#*=}" ;;
    --max-parallel=*) PAR="${a#*=}" ;; --w5e5-dir=*) W5DIR="${a#*=}" ;; --dry-run) DRY=1 ;; --verify) VERIFY=1 ;; --resume) RESUME=1; export SCEN_MISSING_ONLY=1 ;;
    --no-w5e5) W5=0 ;; --no-miroc) MI=0 ;; *) echo "unknown option $a"; exit 2 ;; esac
done
[[ ",$CROPS," == *",Cassava,"* ]] && { echo "Cassava keeps fixed planting dates (no output under automatic planting) - removed from the list"; CROPS=$(echo "$CROPS" | tr ',' '\n' | grep -v '^Cassava$' | paste -sd, -); }
grep -q "apply_spinup" scripts/hpc_common.R && grep -q "sdate" R/filex.R || { echo "ERROR: scripts/hpc_common.R or R/filex.R is the old version - push the scripts first"; exit 1; }
# simulation start 50 days before each sowing window, as in the window tuning the settings come from (AUTOSOW_SET, default window_fao: best of 18 settings per grid cell around the FAO date)
export SPINUP_DAYS="${SPINUP_DAYS:-50}"
OUT="results_scen_adapt_autosow"; [[ "$CH" == calib ]] && OUT="results_scen_autosow_calib"
load_modules "$R_MODULE"
${R_BIN:-Rscript} scripts/autoplant_cells_file.R . --set="${AUTOSOW_SET:-window_fao}" --crops="$CROPS" --choice="$CH"
IFS=',' read -ra CL <<< "$CROPS"
for c in "${CL[@]}"; do [[ -f "calibration_db/autoplant/${c}_autosow_${CH}_cells.csv" ]] || { echo "ERROR: no settings for $c (calibration_db/autoplant/${c}_autosow_${CH}_cells.csv)"; exit 1; }; done
unset ADAPT_IRR ADAPT_N ADAPT_N_SPLIT CO2_PPM CO2_OPT SOW_SHIFT AUTO_PLANT AUTO_WINDOW_FILE AUTO_WINDOW_CENTER CELL_MGMT_FILE SENS_GRID_IDS LEAN_OUTPUT
CELLS="calibration_db/autoplant/{crop}_autosow_${CH}_cells.csv"

if [[ "$VERIFY" == 1 ]]; then
  load_modules "$DSSAT_MODULE"
  V="results_autosow_verify"; rm -rf "$V"; SC="${SCRATCH_BASE:-$WORK_BASE/dssat_scratch}/autosow_verify_$(date +%H%M%S)"; mkdir -p "$SC" logs
  echo "=== verify: province row 1 of each crop, W5E5 weather, fixed date against automatic sowing ==="
  for c in "${CL[@]}"; do
    DB="calibration_db/${c}_final_run_db.csv"; [[ -f "$DB" ]] || { echo "  $c: no $DB"; continue; }
    for mode in fixed auto; do
      ( export WEATHER_DIR="$W5DIR" SIM_Y0=1979 SIM_Y1=2017 SIM_ONLY=1 KEEP_SUMMARY_OUT=1 RESULTS_DIR="$V/$mode" SCRATCH_DIR="$SC/${c}_$mode"; mkdir -p "$SCRATCH_DIR"
        [[ "$mode" == auto ]] && export AUTO_CELL_FILE="$CELLS"
        ${R_BIN:-Rscript} scripts/hpc_run_iterations.R "$c" --rows=1:1 --cores=1 --db="$DB" > "logs/autosow_verify_${c}_$mode.log" 2>&1 ) || { echo "  $c $mode: run FAILED, see logs/autosow_verify_${c}_$mode.log"; continue; }
      f=$(find "$V/$mode/$c" -name Summary.OUT -print -quit); [[ -n "$f" ]] || { echo "  $c $mode: no Summary.OUT"; continue; }
      awk -v lab="$c" -v m="$mode" '/^@/{n=NF-1; delete ix; for(i=2;i<=NF;i++) ix[$i]=i-1; next} NF>=n && /^ *[0-9]/{o=NF-n; k++; p=$(ix["PDAT"]+o); pd+=p%1000; ps+=(p%1000)^2;
           h=$(ix["HWAM"]+o); if(h>0){hs+=h;hn++}}
         END{m1=pd/k; printf "  %-12s %-6s | %4d seasons | sowing day mean %5.1f, sd %4.1f | mean yield %6.0f kg/ha\n", lab, m, k, m1, sqrt(ps/k-m1*m1), (hn?hs/hn:0)}' "$f"
    done
  done
  echo "Expect: fixed = the same sowing day every year (sd 0); auto = sowing days that vary between years (sd > 0)."
  rm -rf "$SC"; exit 0
fi

echo "=== ADAPTATION, AUTOMATIC SOWING ($CH choice) | crops $CROPS | scenarios $SCEN | W5E5 $([[ $W5 == 1 ]] && echo yes || echo no) | -> $OUT ==="
IFS=',' read -ra SL <<< "$SCEN"
if [[ "$MI" == 1 ]]; then
  for s in "${SL[@]}"; do for ((i = 1; i <= FIRST; i++)); do
    [[ -f "${CLEAN_OUT:-$WORK_BASE/miroc_weather_clean}/links/$s/r${i}i1p1f1/.clean_done" ]] || { echo "ERROR: cleaned weather missing for $s r${i}i1p1f1: run the standard pipeline first"; exit 1; }
  done; done
fi
if [[ "$W5" == 1 ]]; then
  [[ -d "$W5DIR" ]] || { echo "ERROR: W5E5 weather folder not found: $W5DIR (use --w5e5-dir)"; exit 2; }
  mkdir -p "$LT/w5e5"; ln -sfn "$W5DIR" "$LT/w5e5/w5e5"
fi
export AUTO_CELL_FILE="$CELLS"
if [[ "$DRY" == 1 ]]; then
  [[ "$W5" == 1 ]] && bash slurm/submit_scenarios.sh --links="$LT" --scenarios=w5e5 --realizations=w5e5 --suffix=7941 --y0=1979 --y1=2017 --crops="$CROPS" --max-parallel=5 --out="$OUT" --dry-run
  [[ "$MI" == 1 ]] && bash slurm/submit_miroc_all.sh --skip-prep --scenarios="$SCEN" --first="$FIRST" --crops="$CROPS" --out="$OUT" --max-parallel="$PAR" --dry-run
  echo; echo "(dry run) nothing submitted"; exit 0
fi
[[ -d "$OUT" && "$RESUME" != 1 ]] && { echo "ERROR: $OUT exists - add --resume to run only its missing tasks, or move it away"; exit 1; }
mkdir -p "$OUT"; [[ -f "$OUT/AUTOSOW.txt" ]] || echo "AUTOMATIC SOWING ($CH choice per grid cell, AUTO_CELL_FILE=$CELLS, start $SPINUP_DAYS days before the window), otherwise calibrated management, CO2 from weather, submitted $(date '+%F %T')" > "$OUT/AUTOSOW.txt"
JW=""
if [[ "$W5" == 1 ]]; then
  TXT=$(bash slurm/submit_scenarios.sh --links="$LT" --scenarios=w5e5 --realizations=w5e5 --suffix=7941 --y0=1979 --y1=2017 --crops="$CROPS" --max-parallel=5 --out="$OUT" 2>&1) || { echo "$TXT"; exit 1; }
  echo "$TXT" | sed 's/^/    /'; JW=$(echo "$TXT" | awk '/^submitted job/ {print $3}')
  [[ -n "$JW" ]] || { echo "ERROR: the W5E5 array was not submitted"; exit 1; }
fi
[[ "$MI" == 1 ]] && bash slurm/submit_miroc_all.sh --skip-prep --scenarios="$SCEN" --first="$FIRST" --crops="$CROPS" --out="$OUT" --max-parallel="$PAR" ${JW:+--also-wait=$JW}
unset AUTO_CELL_FILE
echo; echo "check later:  bash slurm/submit_check_all.sh"
