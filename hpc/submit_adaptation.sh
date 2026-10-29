#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-25 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_adaptation.sh
# =============================================================================
# ADAPTATION MEASURES: SUPPLEMENTAL IRRIGATION AND FERTILIZER FOR ALL GRIDS (2026-10-20). Runs W5E5, historical and hist-nat with the
# calibrated coefficients PLUS the chosen measure, CO2 from the weather files (the standard setting, NOT the 380 ppm sensitivity). Planting
# date is a later step. Inputs follow work report 1:
#   irr   every grid still rainfed gets a fixed supplement: maize, sorghum, pearl millet 3 x 40 mm around anthesis (IR001), rice 5 x 50 mm
#         from tillering to grain filling (IR003) INSIDE FIELD BUNDS (2026-10-25: rice provinces calibrated as rainfed, bund or supplement get
#         bunds + 250 mm, ADAPT_RICE_SUPP_MM; flood and bunds + supplement provinces keep their practice), cassava 5 x 30 mm (establishment and the
#         start of the dry season). Event days come from each province's simulated phenology.
#   fert  total nitrogen per crop, level --n-level (default L2: maize 45, sorghum 40, pearl millet 40, rice 60, cassava 60 kg N/ha; L3: 90, 60,
#         46, 90, 90; L1 micro-dose 8 for the cereals), split 1/3 at sowing + 2/3 at 30 days (cassava 1/2 at sowing + 1/2 at 60 days).
#   both  irrigation and fertilizer together.
# The standard run is the reference: adaptation effect = measure minus standard (results_scen_clean for MIROC, results_finalrun for W5E5).
#
#   bash slurm/submit_adaptation.sh --measure=irr|fert|both --verify        # 1-2 minutes, direct: prints the irrigation and nitrogen DSSAT applied
#   bash slurm/submit_adaptation.sh --measure=both --dry-run
#   bash slurm/submit_adaptation.sh --measure=both                           # W5E5 (5 tasks), then MIROC (500 tasks) and the rasters
#   options: --n-level=L2  --first=50  --crops=...  --out=results_scen_adapt_<measure>  --max-parallel=30  --no-w5e5  --no-miroc
#            --w5e5-dir=<folder of <GridID>7941.WTH>  --links=<folder for the W5E5 link tree>
# Needs the cleaned MIROC weather of the standard run, the final run databases (calibration_db/<Crop>_final_run_db.csv, rice with irr_mode) and
# inputs/adaptation/phenology_by_run.csv (scripts/93_build_adaptation_inputs.R).
set -eEuo pipefail
trap 'rc=$?; echo "ERROR: submit_adaptation.sh stopped at line $LINENO (exit $rc): $BASH_COMMAND" >&2' ERR
cd "$(dirname "$0")/.."
source slurm/config.env
MEASURE=""; NLEVEL=L2; FIRST=50; CROPS="Maize,Rice,Cassava,PearlMillet,Sorghum"; OUT=""; PAR=30; DRY=0; VERIFY=0; W5=1; MI=1
W5DIR="${W5E5_DIR:-$PKG_ROOT/inputs/weather/W5E5}"; LT="${ADAPT_LINKS:-/p/tmp/ponraj/adapt_links}"
for a in "$@"; do
  case "$a" in --measure=*) MEASURE="${a#*=}" ;; --n-level=*) NLEVEL="${a#*=}" ;; --first=*) FIRST="${a#*=}" ;; --crops=*) CROPS="${a#*=}" ;; --out=*) OUT="${a#*=}" ;;
    --max-parallel=*) PAR="${a#*=}" ;; --w5e5-dir=*) W5DIR="${a#*=}" ;; --links=*) LT="${a#*=}" ;; --dry-run) DRY=1 ;; --verify) VERIFY=1 ;; --no-w5e5) W5=0 ;; --no-miroc) MI=0 ;;
    *) echo "unknown option $a"; exit 2 ;; esac
done
[[ "$MEASURE" == irr || "$MEASURE" == fert || "$MEASURE" == both ]] || { echo "usage: bash $0 --measure=irr|fert|both [--verify|--dry-run] [--n-level=L2] ..."; exit 2; }
[[ "$NLEVEL" == L1 || "$NLEVEL" == L2 || "$NLEVEL" == L3 ]] || { echo "ERROR: --n-level must be L1, L2 or L3"; exit 2; }
if [[ -z "$OUT" ]]; then OUT="results_scen_adapt_${MEASURE}"; [[ "$MEASURE" == irr ]] || OUT="${OUT}_${NLEVEL}"; fi   # irr has no nitrogen level in its name
unset CO2_OPT                                   # CO2 from the weather files, as in the standard runs
[[ "$MEASURE" == irr || "$MEASURE" == both ]] && export ADAPT_IRR=1
[[ "$MEASURE" == fert || "$MEASURE" == both ]] && export ADAPT_N="$NLEVEL"
[[ -f inputs/adaptation/phenology_by_run.csv ]] || { echo "ERROR: inputs/adaptation/phenology_by_run.csv is missing (Rscript scripts/93_build_adaptation_inputs.R .)"; exit 1; }

if [[ "$VERIFY" == 1 ]]; then
  module load "$R_MODULE" "$DSSAT_MODULE"
  V="results_adapt_verify"; SC="${SCRATCH_BASE:-/p/tmp/ponraj/dssat_scratch}/adapt_verify_$(date +%H%M%S)"; mkdir -p "$SC" logs
  [[ -d "$W5DIR" ]] || { echo "ERROR: W5E5 weather folder not found: $W5DIR (use --w5e5-dir)"; exit 2; }
  echo "=== verify: province row 1 of each crop, W5E5 weather, measure $MEASURE (ADAPT_IRR=${ADAPT_IRR:-0}, ADAPT_N=${ADAPT_N:-none}) ==="
  IFS=',' read -ra CL <<< "$CROPS"
  for c in "${CL[@]}"; do
    DB="calibration_db/${c}_final_run_db.csv"; [[ -f "$DB" ]] || { echo "  $c: no $DB"; continue; }
    for mode in standard measure; do
      ( if [[ "$mode" == standard ]]; then unset ADAPT_IRR ADAPT_N; fi
        export WEATHER_DIR="$W5DIR" SIM_Y0=1979 SIM_Y1=2017 SIM_ONLY=1 KEEP_SUMMARY_OUT=1 RESULTS_DIR="$V/$mode" SCRATCH_DIR="$SC/${c}_$mode"; mkdir -p "$SCRATCH_DIR"
        ${R_BIN:-Rscript} scripts/hpc_run_iterations.R "$c" --rows=1:1 --cores=1 --db="$DB" > "logs/adapt_verify_${c}_$mode.log" 2>&1 ) || { echo "  $c $mode: run FAILED, see logs/adapt_verify_${c}_$mode.log"; continue; }
      f=$(find "$V/$mode/$c" -name Summary.OUT -print -quit); [[ -n "$f" ]] || { echo "  $c $mode: no Summary.OUT"; continue; }
      awk -v lab="$c $mode" '/^@/{n=NF-1; delete ix; for(i=2;i<=NF;i++) ix[$i]=i-1; next} NF>=n && /^ *[0-9]/{o=NF-n; k++; h=$(ix["HWAM"]+o); if(!("HWAM" in ix)) h=$(ix["HWAHF"]+o); if(h>0){hs+=h;hn++}
           if("IRCM" in ix) ir+=$(ix["IRCM"]+o); if("IR#M" in ix) ni+=$(ix["IR#M"]+o); if("NICM" in ix) nn+=$(ix["NICM"]+o)}
         END{printf "  %-18s %4d seasons | mean yield %6.0f | irrigation %6.1f mm in %3.1f events | N applied %5.1f kg/ha\n", lab, k, hs/hn, ir/k, ni/k, nn/k}' "$f"
    done
  done
  echo "Expect for the measure: irrigation = the schedule total (cereals 120, rice 250 mm plus bunds unless the province is already on flood or bunds + supplement, cassava 150 mm) and N applied = the level of the crop."
  exit 0
fi

echo "=== ADAPTATION: measure $MEASURE | N level $NLEVEL | CO2 from the weather files | crops $CROPS | results: $OUT ==="
IFS=',' read -ra SL <<< "hist-nat,historicalssp245"
if [[ "$MI" == 1 ]]; then
  for s in "${SL[@]}"; do for ((i = 1; i <= FIRST; i++)); do
    [[ -f "${CLEAN_OUT:-/p/tmp/ponraj/miroc_weather_clean}/links/$s/r${i}i1p1f1/.clean_done" ]] || { echo "ERROR: cleaned weather missing for $s r${i}i1p1f1: run the standard pipeline first (slurm/submit_miroc_all.sh)"; exit 1; }
  done; done
fi
if [[ "$W5" == 1 ]]; then
  [[ -d "$W5DIR" ]] || { echo "ERROR: W5E5 weather folder not found: $W5DIR (use --w5e5-dir)"; exit 2; }
  mkdir -p "$LT/w5e5"; ln -sfn "$W5DIR" "$LT/w5e5/w5e5"
fi
if [[ "$DRY" == 1 ]]; then
  [[ "$W5" == 1 ]] && bash slurm/submit_scenarios.sh --links="$LT" --scenarios=w5e5 --realizations=w5e5 --suffix=7941 --y0=1979 --y1=2017 --crops="$CROPS" --max-parallel=5 --out="$OUT" --dry-run
  [[ "$MI" == 1 ]] && bash slurm/submit_miroc_all.sh --skip-prep --first="$FIRST" --crops="$CROPS" --out="$OUT" --max-parallel="$PAR" --dry-run
  echo "(dry run) nothing submitted"; exit 0
fi
mkdir -p "$OUT"; echo "measure=$MEASURE ADAPT_IRR=${ADAPT_IRR:-0} ADAPT_N=${ADAPT_N:-none} CO2=weather files, submitted $(date '+%F %T')" > "$OUT/ADAPTATION.txt"
JW=""
if [[ "$W5" == 1 ]]; then
  TXT=$(bash slurm/submit_scenarios.sh --links="$LT" --scenarios=w5e5 --realizations=w5e5 --suffix=7941 --y0=1979 --y1=2017 --crops="$CROPS" --max-parallel=5 --out="$OUT" 2>&1)
  echo "$TXT" | sed 's/^/    /'; JW=$(echo "$TXT" | awk '/^submitted job/ {print $3}')
  [[ -n "$JW" ]] || { echo "ERROR: the W5E5 array was not submitted"; exit 1; }
  echo "W5E5 array: $JW"
fi
if [[ "$MI" == 1 ]]; then
  bash slurm/submit_miroc_all.sh --skip-prep --first="$FIRST" --crops="$CROPS" --out="$OUT" --max-parallel="$PAR" ${JW:+--also-wait=$JW}
fi
echo; echo "check later:  Rscript scripts/81_check_scenario_output.R . $OUT   and   Rscript scripts/88_scenario_yield_range.R . $OUT"
