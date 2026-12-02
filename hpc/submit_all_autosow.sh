#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-02
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_all_autosow.sh
# =============================================================================
# ALL SIMULATIONS WITH CALIBRATED AUTOMATIC SOWING. Every grid cell is sown automatically with its CALIBRATED setting (the
# window, soil water threshold and depth with the highest R2 against reported yield, per grid cell; forced sowing on the
# last day of the window), through AUTO_CELL_FILE=calibration_db/autoplant/{crop}_autosow_calib_cells.csv. Maize, sorghum,
# pearl millet in every cell, rice in its non-irrigated cells. Cassava has no settings file (its model gives no output under
# automatic planting) and keeps its fixed calibrated planting date, so the all-crop tables stay complete.
# The runs are the existing ones, written to their own folders so the fixed-date results are kept:
#   standard  W5E5 1979-2017 + MIROC6 hist-nat and historical, 50 realizations  -> results_scen_autosow_std
#   co2       historical with CO2 fixed at 284 ppm (historicalLowCO2)            -> results_scen_autosow_co2_284
#   irr, fert, both   adaptation: supplemental irrigation, nitrogen L2, both     -> results_scen_autosow_adapt_irr, _adapt_fert_L2, _adapt_both_L2
#   adapt     adaptation: automatic sowing with each cell's HIGHEST-YIELD setting -> results_scen_adapt_autosow (submit_adapt_autosow.sh)
#   bash slurm/submit_all_autosow.sh --run=standard --verify     check one province per crop first (minutes)
#   bash slurm/submit_all_autosow.sh --run=standard [--dry-run] [--crops=...] [--first=50]
# Every season sown automatically starts 50 days before its sowing window (SPINUP_DAYS=50), as in the tuning.
# Submit no more than two runs at the same time (file-count limit of /p/tmp): for example standard and co2, then irr and
# fert, then both and adapt.
set -eEuo pipefail
trap 'rc=$?; echo "ERROR: submit_all_autosow.sh stopped at line $LINENO (exit $rc): $BASH_COMMAND" >&2' ERR
cd "$(dirname "$0")/.."
source slurm/config.env
RUNS=""; PASS=(); RESUME=0
for a in "$@"; do case "$a" in --run=*) RUNS="${a#*=}" ;; --resume) RESUME=1 ;; *) PASS+=("$a") ;; esac; done
# --resume (2026-11-04): rerun only the MISSING tasks of runs already started (SCEN_MISSING_ONLY=1 in submit_scenarios.sh)
[[ "$RESUME" == 1 ]] && export SCEN_MISSING_ONLY=1
[[ -n "$RUNS" ]] || { echo "give --run=standard|co2|irr|fert|both|adapt (comma-separated for more than one)"; exit 2; }
grep -q "apply_spinup" scripts/hpc_common.R && grep -q "sdate" R/filex.R || { echo "ERROR: scripts/hpc_common.R or R/filex.R is the old version - push the scripts first"; exit 1; }
# simulation start 50 days before each sowing window, as in the window tuning the settings come from (AUTOSOW_SET, default window_fao: best of 18 settings per grid cell around the FAO date)
export SPINUP_DAYS="${SPINUP_DAYS:-50}"
load_modules "$R_MODULE"
${R_BIN:-Rscript} scripts/autoplant_cells_file.R . --set="${AUTOSOW_SET:-window_fao}" --crops=Maize,Rice,Sorghum,PearlMillet --choice=calib
for c in Maize Rice Sorghum PearlMillet; do [[ -f "calibration_db/autoplant/${c}_autosow_calib_cells.csv" ]] || { echo "ERROR: no calibrated settings for $c - run slurm/submit_autoplant_calibration.sh first"; exit 1; }; done
IFS=',' read -ra RL <<< "$RUNS"
(( ${#RL[@]} > 2 )) && echo "NOTE: ${#RL[@]} runs at once - more than two scenario runs together can hit the file-count limit of /p/tmp"
unset ADAPT_IRR ADAPT_N ADAPT_N_SPLIT CO2_PPM CO2_OPT SOW_SHIFT AUTO_PLANT AUTO_WINDOW_FILE AUTO_WINDOW_CENTER CELL_MGMT_FILE SENS_GRID_IDS LEAN_OUTPUT
export AUTO_CELL_FILE="calibration_db/autoplant/{crop}_autosow_calib_cells.csv"
W5DIR="${W5E5_DIR:-$PKG_ROOT/inputs/weather/W5E5}"; LT="${SOW_LINKS:-$WORK_BASE/sow_links}"
has() { local x; for x in ${PASS[@]+"${PASS[@]}"}; do [[ "$x" == "$1" ]] && return 0; done; return 1; }
for r in "${RL[@]}"; do
  echo; echo "########## $r (calibrated automatic sowing) ##########"
  case "$r" in
    standard)
      OUT=results_scen_autosow_std
      if has --verify; then
        echo "verify: one province per crop, W5E5, fixed date against calibrated automatic sowing"
        ( unset AUTO_CELL_FILE; bash slurm/submit_adapt_autosow.sh --verify --choice=calib )
        continue
      fi
      CR="Maize,Rice,Cassava,PearlMillet,Sorghum"; FIRST=50; DRY=0
      for x in ${PASS[@]+"${PASS[@]}"}; do case "$x" in --crops=*) CR="${x#*=}" ;; --first=*) FIRST="${x#*=}" ;; --dry-run) DRY=1 ;; esac; done
      mkdir -p "$LT/w5e5"; ln -sfn "$W5DIR" "$LT/w5e5/w5e5"
      if [[ "$DRY" == 1 ]]; then
        bash slurm/submit_scenarios.sh --links="$LT" --scenarios=w5e5 --realizations=w5e5 --suffix=7941 --y0=1979 --y1=2017 --crops="$CR" --max-parallel=5 --out="$OUT" --dry-run
        bash slurm/submit_miroc_all.sh --skip-prep --first="$FIRST" --crops="$CR" --out="$OUT" --dry-run; continue
      fi
      [[ -d "$OUT" && "$RESUME" != 1 ]] && { echo "ERROR: $OUT exists - add --resume to run only its missing tasks, or move it away"; exit 1; }
      mkdir -p "$OUT"; [[ -f "$OUT/AUTOSOW.txt" ]] || echo "CALIBRATED AUTOMATIC SOWING per grid cell (settings ${AUTOSOW_SET:-window_fao}, AUTO_CELL_FILE=$AUTO_CELL_FILE, start $SPINUP_DAYS days before the window; cassava fixed dates), otherwise calibrated management, CO2 from weather, submitted $(date '+%F %T')" > "$OUT/AUTOSOW.txt"
      TXT=$(bash slurm/submit_scenarios.sh --links="$LT" --scenarios=w5e5 --realizations=w5e5 --suffix=7941 --y0=1979 --y1=2017 --crops="$CR" --max-parallel=5 --out="$OUT" 2>&1) || { echo "$TXT"; exit 1; }
      echo "$TXT" | sed 's/^/    /'; JW=$(echo "$TXT" | awk '/^submitted job/ {print $3}')
      bash slurm/submit_miroc_all.sh --skip-prep --first="$FIRST" --crops="$CR" --out="$OUT" ${JW:+--also-wait=$JW} ;;
    co2)   bash slurm/submit_co2_sensitivity.sh --out=results_scen_autosow_co2_284 ${PASS[@]+"${PASS[@]}"} ;;
    irr)   bash slurm/submit_adaptation.sh --measure=irr  --out=results_scen_autosow_adapt_irr ${PASS[@]+"${PASS[@]}"} ;;
    fert)  bash slurm/submit_adaptation.sh --measure=fert --out=results_scen_autosow_adapt_fert_L2 ${PASS[@]+"${PASS[@]}"} ;;
    both)  bash slurm/submit_adaptation.sh --measure=both --out=results_scen_autosow_adapt_both_L2 ${PASS[@]+"${PASS[@]}"} ;;
    adapt) ( unset AUTO_CELL_FILE; bash slurm/submit_adapt_autosow.sh ${PASS[@]+"${PASS[@]}"} $([[ "$RESUME" == 1 ]] && echo --resume) ) ;;
    *) echo "unknown run $r (standard, co2, irr, fert, both, adapt)"; exit 2 ;;
  esac
done
echo; echo "check later:  bash slurm/submit_check_all.sh ; report databases: Rscript scripts/98_build_report_database.R . (runs named autosow_std, autosow_co2_284, autosow_adapt_...)"
