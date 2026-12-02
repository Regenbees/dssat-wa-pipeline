#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-19
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/export_filex_all.sh
# =============================================================================
# FILEX OF ALL SIMULATIONS (2026-11-19). Rebuilds the DSSAT experiment files (FileX .SNX) and cultivar files (.CUL) of every simulation of
# the final package with the SAME code the runs used (scripts/91_export_filex.R -> prepare_row() of hpc_common.R), without running DSSAT:
# the runs delete their FileX after use. The settings of each run are set exactly as in its submit script (the same mapping as
# slurm/repair_few_grids.sh). Crop parameters: calibration_db/<Crop>_final_run_db.csv as it is now (rice = the recalibrated rice).
#
# Output (new folder; an existing one is refused unless --resume):
#   <out>/A_fixed_sowing_date/<run>/<weather>/<Crop>/<run_id>/            CAL<cr><k>.SNX (up to 99 grid cells = treatments each) + .CUL
#   <out>/B_automatic_sowing_date/<run>/<weather>/<Crop>/<run_id>/
#   <out>/B_automatic_sowing_date/1_calibration_window_fao_18_settings/w5e5_1979-2017/<Crop>/WIN_<province>_d.._t.._h.._p00/
#   <out>/<...>/<weather>/<Crop>_FILEX_INDEX.csv                          one row per run_id: region, chunks, treatments, weather station
#   <out>/EXPORT_LOG.csv, README.txt
#   run      standard, historicalLowCO2, adapt_irr, adapt_fert_L2, adapt_both_L2, sow_m20, sow_m10, sow_p10, sow_p20 (fixed);
#            standard, historicalLowCO2, adapt_fert_L2, adapt_sowing (automatic)
#   weather  w5e5_1979-2017 (station <GridID>7941) | miroc6_1960-2018 (station <GridID>6061; the same FileX for every realization and for
#            historical and hist-nat: only the weather folder differs). historicalLowCO2: MIROC6 only.
# Not exported: the about 54,000 candidate runs of the crop-parameter calibration rounds (each is one row of a calibration database and
# can be rebuilt with scripts/91_export_filex.R <PKG> <Crop> <label> <out> --db=<that database> --rows=a:b).
#
#   bash slurm/export_filex_all.sh --dry-run            list what would be exported
#   bash slurm/export_filex_all.sh --submit             as a SLURM job (log logs/export_filex_all_<job>.out)
#   options: --out=$WORK_BASE/wa_filex_all  --crops=Maize,Rice,Sorghum,PearlMillet,Cassava  --no-tuning  --resume (skip finished parts)
set -uo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env                                   # WORK_BASE and the other folders of this cluster
OUT=$WORK_BASE/wa_filex_all; CROPS="Maize,Rice,Sorghum,PearlMillet,Cassava"; TUNE=1; DRY=0; SUBMIT=0; RESUME=0
for a in "$@"; do
  case "$a" in --out=*) OUT="${a#*=}" ;; --crops=*) CROPS="${a#*=}" ;; --no-tuning) TUNE=0 ;; --dry-run) DRY=1 ;; --submit) SUBMIT=1 ;; --resume) RESUME=1 ;;
    *) echo "unknown option $a"; exit 2 ;; esac
done
source slurm/config.env
if [[ "$SUBMIT" == 1 ]]; then
  mkdir -p logs; ARGS=$(printf '%s ' "$@" | sed 's/--submit//')
  J=$(sbatch --parsable ${HPC_ACCOUNT:+--account="$HPC_ACCOUNT"} ${HPC_PARTITION:+--partition="$HPC_PARTITION"} --nodes=1 --ntasks=1 --cpus-per-task=8 --mem=32G \
        --time=20:00:00 --job-name=dssat_filex --output="$PKG_ROOT/logs/export_filex_all_%j.out" --error="$PKG_ROOT/logs/export_filex_all_%j.err" \
        --wrap="cd $PKG_ROOT && source slurm/config.env && load_modules $R_MODULE && bash slurm/export_filex_all.sh $ARGS")
  echo "FileX export job $J submitted; log: logs/export_filex_all_${J}.out; result: $OUT"; exit 0
fi
[[ -e "$OUT" && "$RESUME" == 0 && "$DRY" == 0 ]] && { echo "ERROR: $OUT exists; give another --out, or --resume to complete it"; exit 2; }
[[ -f scripts/91_export_filex.R ]] || { echo "ERROR: scripts/91_export_filex.R not found"; exit 2; }
RB="${R_BIN:-Rscript}"; IFS=',' read -ra CL <<< "$CROPS"
AUTO="AUTO_CELL_FILE=calibration_db/autoplant/{crop}_autosow_calib_cells.csv SPINUP_DAYS=50"
UNSET="-u ADAPT_IRR -u ADAPT_N -u ADAPT_N_SPLIT -u SOW_SHIFT -u CO2_PPM -u CO2_OPT -u AUTO_CELL_FILE -u SPINUP_DAYS -u AUTO_PLANT -u AUTO_WINDOW_FILE -u CELL_MGMT_FILE -u AUTO_PH2OL -u AUTO_PH2OU -u AUTO_PH2OD -u AUTO_PSTMN -u AUTO_PSTMX -u AUTO_WINDOW_CENTER -u AUTO_WINDOW_HALF -u WEATHER_SUFFIX -u SIM_Y0 -u SIM_Y1 -u RESULTS_DIR -u SIM_ONLY"
# side | run | settings | weathers (w = W5E5, m = MIROC6)
PLAN=(
  "A_fixed_sowing_date|standard||wm"
  "A_fixed_sowing_date|historicalLowCO2|CO2_OPT=W CO2_PPM=284|m"
  "A_fixed_sowing_date|adapt_irr|ADAPT_IRR=1|wm"
  "A_fixed_sowing_date|adapt_fert_L2|ADAPT_N=L2|wm"
  "A_fixed_sowing_date|adapt_both_L2|ADAPT_IRR=1 ADAPT_N=L2|wm"
  "A_fixed_sowing_date|sow_m20|SOW_SHIFT=-20|wm"
  "A_fixed_sowing_date|sow_m10|SOW_SHIFT=-10|wm"
  "A_fixed_sowing_date|sow_p10|SOW_SHIFT=10|wm"
  "A_fixed_sowing_date|sow_p20|SOW_SHIFT=20|wm"
  "B_automatic_sowing_date|standard|$AUTO|wm"
  "B_automatic_sowing_date|historicalLowCO2|$AUTO CO2_OPT=W CO2_PPM=284|m"
  "B_automatic_sowing_date|adapt_fert_L2|$AUTO ADAPT_N=L2|wm"
  "B_automatic_sowing_date|adapt_sowing|AUTO_CELL_FILE=calibration_db/autoplant/{crop}_autosow_adapt_cells.csv SPINUP_DAYS=50|wm"
)
wset() { case "$1" in w) echo "w5e5_1979-2017|SIM_Y0=1979 SIM_Y1=2017" ;; m) echo "miroc6_1960-2018|SIM_Y0=1960 SIM_Y1=2018 WEATHER_SUFFIX=6061" ;; esac; }
mkdir -p logs; [[ "$DRY" == 0 ]] && { mkdir -p "$OUT"; [[ -f "$OUT/EXPORT_LOG.csv" ]] || echo "side,run,weather,crop,status,runs,snx_files,settings" > "$OUT/EXPORT_LOG.csv"; }
echo "=== FileX export of all simulations -> $OUT  ($(date '+%F %T'))"

export_one() {   # side run wlabel crop settings db
  local side=$1 run=$2 wl=$3 cr=$4 env=$5 db=$6 label="$1/$2/$3"; env=${env//\{crop\}/$cr}
  local d="$OUT/$label/$cr"
  if [[ "$RESUME" == 1 && -f "$OUT/$label/${cr}_FILEX_INDEX.csv" ]]; then echo "    $label $cr: done before - skipped"; return 0; fi
  if [[ "$DRY" == 1 ]]; then echo "    $label $cr | ${env:-standard settings} | $(basename "$db")"; return 0; fi
  local lg="logs/filex_all_${side:0:1}_${run}_${wl}_${cr}.log"
  env $UNSET $env $RB scripts/91_export_filex.R . "$cr" "$label" "$OUT" --db="$db" > "$lg" 2>&1; local rc=$?
  local n=$(find "$d" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | wc -l) s=$(find "$d" -name '*.SNX' 2>/dev/null | wc -l)
  local st=$([[ $rc -eq 0 && $s -gt 0 ]] && echo OK || echo "FAILED(rc=$rc)")
  echo "$side,$run,$wl,$cr,$st,$n,$s,\"$env\"" >> "$OUT/EXPORT_LOG.csv"
  echo "    $label $cr: $st, $n runs, $s FileX  (log $lg)"
}

for p in "${PLAN[@]}"; do
  IFS='|' read -r side run envs ws <<< "$p"
  for (( i = 0; i < ${#ws}; i++ )); do
    IFS='|' read -r wl wenv <<< "$(wset "${ws:$i:1}")"
    echo "--- $side / $run / $wl"
    pids=()
    for cr in "${CL[@]}"; do
      db="calibration_db/${cr}_final_run_db.csv"; [[ -f "$db" ]] || { echo "    $cr: no $db - skipped"; continue; }
      export_one "$side" "$run" "$wl" "$cr" "$envs $wenv" "$db" & pids+=($!)
    done
    for q in "${pids[@]}"; do wait "$q"; done
  done
done

if [[ "$TUNE" == 1 ]]; then
  echo "--- B_automatic_sowing_date / 1_calibration_window_fao_18_settings / w5e5_1979-2017 (every province with each of the 18 settings)"
  pids=()
  for cr in "${CL[@]}"; do
    [[ "$cr" == Cassava ]] && continue
    db="calibration_db/autoplant/${cr}_window_fao_db.csv"; [[ -f "$db" ]] || { echo "    $cr: no $db - skipped"; continue; }
    export_one "B_automatic_sowing_date" "1_calibration_window_fao_18_settings" "w5e5_1979-2017" "$cr" \
      "SPINUP_DAYS=50 AUTO_WINDOW_CENTER=calibrated AUTO_WINDOW_HALF=15 SIM_Y0=1979 SIM_Y1=2017" "$db" & pids+=($!)
  done
  for q in "${pids[@]}"; do wait "$q"; done
fi
[[ "$DRY" == 1 ]] && { echo "(dry run) nothing written"; exit 0; }

cat > "$OUT/README.txt" <<EOF
FileX of all simulations of the West Africa DSSAT package (built $(date '+%F %T'), scripts/91_export_filex.R via slurm/export_filex_all.sh)
===============================================================================================================================
A_fixed_sowing_date/<run>/<weather>/<Crop>/<run_id>/       calibrated fixed sowing date per province
B_automatic_sowing_date/<run>/<weather>/<Crop>/<run_id>/   automatic sowing with the best setting per grid cell (adapt_sowing: highest yield);
                                                           cassava and irrigated rice cells keep the fixed date
B_automatic_sowing_date/1_calibration_window_fao_18_settings/w5e5_1979-2017/<Crop>/WIN_<province>_d<depth>_t<soil water>_h<half window>_p<shift>/
                                                           the sowing-window tuning: every province with each of the 18 settings
  <run_id> = one province (one row of calibration_db/<Crop>_final_run_db.csv); CAL<crop code><k>.SNX = FileX chunk k, up to 99 grid cells
  (treatments); <cultivar>.CUL = the province's coefficients as cultivar CAL001.
  <weather>: w5e5_1979-2017 (station <GridID>7941) or miroc6_1960-2018 (station <GridID>6061; one FileX set serves all 50 realizations
  and both historical and hist-nat, only the weather folder differs). historicalLowCO2 runs exist for MIROC6 historical only.
  <weather>/<Crop>_FILEX_INDEX.csv: one row per run_id with region, chunks, treatments and a weather station example.
EXPORT_LOG.csv: status of every part with the settings used. Crop parameters: calibration_db/<Crop>_final_run_db.csv at build time.
Weather is not included: W5E5 files <GridID>7941.WTH; MIROC6 $WORK_BASE/miroc_weather_clean/links/<scenario>/<realization>/<GridID>6061.WTH.
How to run one FileX with DSSAT: see $WORK_BASE/wa_filex_calibration/README.txt (DSSBatch.v48, soil file WA.SOL, dscsm048 N).
EOF
set_group -R "$OUT" 2>/dev/null; chmod -R g+rX "$OUT" 2>/dev/null
echo; echo "=== done $(date '+%F %T'): $(find "$OUT" -name '*.SNX' | wc -l) FileX, $(du -sh "$OUT" | cut -f1); failed parts: $(grep -c FAILED "$OUT/EXPORT_LOG.csv")"
