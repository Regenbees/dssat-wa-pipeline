#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-26 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_co2_sensitivity.sh
# =============================================================================
# CO2 SENSITIVITY RUN (2026-10-20; --ppm added 2026-10-26, default 284 ppm = the hist-nat level). Reruns ALL experiments at ONE
# constant CO2: --ppm=380 uses DSSAT's own default (CO2=D); any other value (default 284) is written into every FileX as an
# ENVIRONMENT MODIFICATIONS level that replaces the CO2 of every day (R/filex.R, environment CO2_PPM).
# DEFAULT (2026-10-26, user): historical (factual) MIROC6 only, no W5E5 and no hist-nat (hist-nat already carries 284.7 ppm in its
# weather files) = 50 realizations x 5 crops = 250 tasks. --scenarios=hist-nat,historicalssp245 and --with-w5e5 widen it.
# Experiments that can be included:
#   w5e5         W5E5 observation-based weather, sowing years 1979-2017
#   historical   MIROC historicalssp245, 50 realizations, sowing years 1960-2018 (CO2 in the files: 316 to 414 ppm)
#   hist-nat     MIROC hist-nat, 50 realizations, sowing years 1960-2018      (CO2 in the files: 284.7 ppm)
# Same coefficients, same cleaned weather, same code as the standard runs; ONLY the CO2 differs. Output goes to its own folder,
# <out>/<scenario>/<realization>/<Crop>/<Crop>_simulated_grid_year.csv.gz, with scenario/realization = w5e5/w5e5 for W5E5.
# What it gives: (historical at 380) minus (hist-nat at 380) is the climate effect without any CO2 difference; the standard
# contrast minus that is the CO2 effect (see the work report).
#
#   bash slurm/submit_co2_sensitivity.sh --verify                 # 1 minute, direct: proves DSSAT uses the fixed CO2 (do this first)
#   bash slurm/submit_co2_sensitivity.sh --dry-run                # prints the plan
#   bash slurm/submit_co2_sensitivity.sh                          # submits W5E5 (5 tasks) then MIROC (500 tasks) and the rasters
#   options: --ppm=284  --scenarios=historicalssp245  --with-w5e5 (default: no W5E5)  --first=50  --crops=Maize,Rice,Cassava,PearlMillet,Sorghum  --out=results_scen_co2_<ppm>  --max-parallel=30
#            --no-w5e5  --no-miroc  --w5e5-dir=<folder of <GridID>7941.WTH>  --links=<folder for the W5E5 link tree>
# Needs the cleaned MIROC weather of the standard run ($CLEAN_OUT/links/<scenario>/<realization>/.clean_done in every folder).
set -eEuo pipefail
trap 'rc=$?; echo "ERROR: submit_co2_sensitivity.sh stopped at line $LINENO (exit $rc): $BASH_COMMAND" >&2' ERR
cd "$(dirname "$0")/.."
source slurm/config.env
PPM=284; SCEN="historicalssp245"; FIRST=50; CROPS="Maize,Rice,Cassava,PearlMillet,Sorghum"; OUT=""; PAR=30; DRY=0; VERIFY=0; W5=0; MI=1; LT=""
W5DIR="${W5E5_DIR:-$PKG_ROOT/inputs/weather/W5E5}"
for a in "$@"; do
  case "$a" in --ppm=*) PPM="${a#*=}" ;; --scenarios=*) SCEN="${a#*=}" ;; --with-w5e5) W5=1 ;; --first=*) FIRST="${a#*=}" ;; --crops=*) CROPS="${a#*=}" ;; --out=*) OUT="${a#*=}" ;; --max-parallel=*) PAR="${a#*=}" ;;
    --w5e5-dir=*) W5DIR="${a#*=}" ;; --links=*) LT="${a#*=}" ;; --dry-run) DRY=1 ;; --verify) VERIFY=1 ;; --no-w5e5) W5=0 ;; --no-miroc) MI=0 ;;
    *) echo "unknown option $a"; exit 2 ;; esac
done
[[ "$PPM" =~ ^[0-9]+$ ]] || { echo "ERROR: --ppm must be a whole number of ppm, got $PPM"; exit 2; }
OUT="${OUT:-results_scen_co2_${PPM}}"; LT="${LT:-${CO2_LINKS:-/p/tmp/ponraj/co2${PPM}_links}}"
# reaches every job through sbatch --export=ALL: 380 = DSSAT's built-in constant (CO2 = D), otherwise CO2_PPM (ENVIRONMENT MODIFICATIONS)
if [[ "$PPM" == 380 ]]; then export CO2_OPT=D; unset CO2_PPM; FIXSET="CO2_OPT=D"; else export CO2_OPT=W CO2_PPM="$PPM"; FIXSET="CO2_PPM=$PPM"; fi

if [[ "$VERIFY" == 1 ]]; then
  module load "$R_MODULE" "$DSSAT_MODULE"
  V="results_co2_verify"; rm -rf "$V"   # never read a Summary.OUT left by an earlier verify
  SC="${SCRATCH_BASE:-/p/tmp/ponraj/dssat_scratch}/co2_verify_$(date +%H%M%S)"; mkdir -p "$SC" logs
  DB="calibration_db/Maize_final_run_db.csv"; [[ -f "$DB" ]] || { echo "ERROR: missing $DB"; exit 2; }
  [[ -d "$W5DIR" ]] || { echo "ERROR: W5E5 weather folder not found: $W5DIR (use --w5e5-dir)"; exit 2; }
  echo "=== verify: Maize, province row 1, W5E5 weather, standard CO2 against fixed $PPM ppm ($FIXSET) ==="
  for mode in W fixed; do
    ( if [[ "$mode" == W ]]; then export CO2_OPT=W; unset CO2_PPM; fi
      export WEATHER_DIR="$W5DIR" SIM_Y0=1979 SIM_Y1=2017 SIM_ONLY=1 KEEP_SUMMARY_OUT=1 RESULTS_DIR="$V/$mode" SCRATCH_DIR="$SC/$mode"; mkdir -p "$SCRATCH_DIR"
      ${R_BIN:-Rscript} scripts/hpc_run_iterations.R Maize --rows=1:1 --cores=1 --db="$DB" > "logs/co2_verify_$mode.log" 2>&1 ) || { echo "  CO2_OPT=$mode: run FAILED, see logs/co2_verify_$mode.log"; continue; }
    f=$(find "$V/$mode" -name Summary.OUT -print -quit)
    [[ -n "$f" ]] || { echo "  CO2_OPT=$mode: no Summary.OUT archived"; continue; }
    awk -v m="$mode" '/^@/{n=NF-1; for(i=2;i<=NF;i++) if($i=="CO2A") ic=i-1; next} NF>=n && /^ *[0-9]/{c=$(ic+NF-n); if(c>0){s+=c;k++; if(mn==""||c<mn)mn=c; if(c>mx)mx=c}}
         END{printf "  %-6s : %d seasons, CO2 used by DSSAT: min %.1f, mean %.1f, max %.1f ppm\n", m, k, mn, s/k, mx}' "$f"
  done
  echo "Expect: W = the CO2 of the weather file (varies by year); fixed = $PPM in every season."
  rm -rf "$SC"; exit 0
fi

echo "=== CO2 SENSITIVITY at $PPM ppm ($FIXSET) | scenarios $SCEN | W5E5 $([[ $W5 == 1 ]] && echo yes || echo no) | crops $CROPS | results: $OUT | realizations r1..r$FIRST ==="
IFS=',' read -ra SL <<< "$SCEN"
if [[ "$MI" == 1 ]]; then   # the cleaned weather must exist
  for s in "${SL[@]}"; do for ((i = 1; i <= FIRST; i++)); do
    [[ -f "${CLEAN_OUT:-/p/tmp/ponraj/miroc_weather_clean}/links/$s/r${i}i1p1f1/.clean_done" ]] || { echo "ERROR: cleaned weather missing for $s r${i}i1p1f1: run the standard pipeline first (slurm/submit_miroc_all.sh)"; exit 1; }
  done; done
fi
if [[ "$W5" == 1 ]]; then
  [[ -d "$W5DIR" ]] || { echo "ERROR: W5E5 weather folder not found: $W5DIR (use --w5e5-dir)"; exit 2; }
  mkdir -p "$LT/w5e5"; ln -sfn "$W5DIR" "$LT/w5e5/w5e5"
  echo "    W5E5 link: $LT/w5e5/w5e5 -> $W5DIR"
fi
if [[ "$DRY" == 1 ]]; then
  [[ "$W5" == 1 ]] && bash slurm/submit_scenarios.sh --links="$LT" --scenarios=w5e5 --realizations=w5e5 --suffix=7941 --y0=1979 --y1=2017 --crops="$CROPS" --max-parallel=5 --out="$OUT" --dry-run
  [[ "$MI" == 1 ]] && bash slurm/submit_miroc_all.sh --skip-prep --scenarios="$SCEN" --first="$FIRST" --crops="$CROPS" --out="$OUT" --max-parallel="$PAR" --dry-run
  echo "(dry run) nothing submitted"; exit 0
fi
mkdir -p "$OUT"; echo "constant $PPM ppm ($FIXSET), scenarios $SCEN, W5E5 $W5, submitted $(date '+%F %T')" > "$OUT/CO2_SENSITIVITY.txt"
JW=""
if [[ "$W5" == 1 ]]; then
  TXT=$(bash slurm/submit_scenarios.sh --links="$LT" --scenarios=w5e5 --realizations=w5e5 --suffix=7941 --y0=1979 --y1=2017 --crops="$CROPS" --max-parallel=5 --out="$OUT" 2>&1)
  echo "$TXT" | sed 's/^/    /'; JW=$(echo "$TXT" | awk '/^submitted job/ {print $3}')
  [[ -n "$JW" ]] || { echo "ERROR: the W5E5 array was not submitted"; exit 1; }
  echo "W5E5 array: $JW"
fi
if [[ "$MI" == 1 ]]; then
  bash slurm/submit_miroc_all.sh --skip-prep --scenarios="$SCEN" --first="$FIRST" --crops="$CROPS" --out="$OUT" --max-parallel="$PAR" ${JW:+--also-wait=$JW}
fi
echo; echo "check later:  Rscript scripts/81_check_scenario_output.R . $OUT   and   Rscript scripts/88_scenario_yield_range.R . $OUT"
