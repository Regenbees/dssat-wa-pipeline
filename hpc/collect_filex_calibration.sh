#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-14 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/collect_filex_calibration.sh
# =============================================================================
# FILEX + CALIBRATION DATABASES FOR THE LOCAL COMPUTER (2026-10-14). Run on the CLUSTER. Builds one arranged folder:
#   filex/<setting>/<Crop>/<run_id>/CAL<cr><k>.SNX + <cultivar>.CUL      the DSSAT experiment and coefficient files of every run
#   filex/<setting>/<Crop>_FILEX_INDEX.csv                                one row per run (chunks, treatments, weather station example)
#   calibration_db/                                                       the whole calibration database tree (all rounds, final run)
#   inputs/ config/                                                       what is needed to interpret and rerun the FileX (no weather)
#   README.txt, MANIFEST.csv
# Settings: w5e5_final_run (sowing years 1979-2017, weather <GridID>7941) and miroc_scenarios (1960-2018, weather <GridID>6061;
# identical for all 100 realizations, only the weather FOLDER differs).
# FileX are rebuilt with the same code the runs use (scripts/91_export_filex.R -> prepare_row()), without running DSSAT, because the
# runs delete their FileX after use. FileX of the intermediate calibration rounds (about 54,000 iterations) are NOT exported: each is a
# pure function of one row of the calibration database and can be rebuilt with 91_export_filex.R --db=<that database> --rows=a:b.
#
#   bash slurm/collect_filex_calibration.sh [--out=/p/tmp/ponraj/wa_filex_calibration] [--crops=Maize,Rice,Cassava,PearlMillet,Sorghum]
#                                           [--no-round1-db] [--skip-export] [--no-tar]
set -uo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
module load "$R_MODULE" 2>/dev/null
OUT=/p/tmp/ponraj/wa_filex_calibration; CROPS="Maize,Rice,Cassava,PearlMillet,Sorghum"; NOR1=0; SKIPX=0; TAR=1
for a in "$@"; do
  case "$a" in --out=*) OUT="${a#*=}" ;; --crops=*) CROPS="${a#*=}" ;; --no-round1-db) NOR1=1 ;; --skip-export) SKIPX=1 ;; --no-tar) TAR=0 ;;
    *) echo "unknown option $a"; exit 2 ;; esac
done
[[ -e "$OUT" && "$SKIPX" == 0 ]] && { echo "ERROR: $OUT already exists; give another --out or move it away"; exit 2; }
mkdir -p "$OUT/filex" "$OUT/calibration_db" "$OUT/inputs" "$OUT/config"
IFS=',' read -ra CL <<< "$CROPS"
RB="${R_BIN:-Rscript}"

if [[ "$SKIPX" == 0 ]]; then
  echo "=== 1. FileX export (${#CL[@]} crops in parallel, two weather settings)"
  declare -A SETS=( [w5e5_final_run]="1979 2017 " [miroc_scenarios]="1960 2018 6061" )
  for lab in w5e5_final_run miroc_scenarios; do
    read -r y0 y1 suf <<< "${SETS[$lab]}"
    pids=()
    for c in "${CL[@]}"; do
      [[ -f "calibration_db/${c}_final_run_db.csv" ]] || { echo "    $lab $c: no calibration_db/${c}_final_run_db.csv"; continue; }
      ( SIM_Y0="$y0" SIM_Y1="$y1" WEATHER_SUFFIX="$suf" $RB scripts/91_export_filex.R . "$c" "$lab" "$OUT/filex" > "logs/filex_export_${lab}_${c}.log" 2>&1 ) &
      pids+=($!)
    done
    for p in "${pids[@]}"; do wait "$p" || echo "    a $lab export returned non-zero (see logs/filex_export_${lab}_*.log)"; done
    echo "    $lab: $(find "$OUT/filex/$lab" -name '*.SNX' 2>/dev/null | wc -l) FileX files, $(find "$OUT/filex/$lab" -name '*.CUL' 2>/dev/null | wc -l) cultivar files"
  done
fi

echo "=== 2. calibration database tree"
if (( NOR1 )); then tar -C calibration_db --exclude='*_calibration_db.csv' -cf - . | tar -C "$OUT/calibration_db" -xf -
else tar -C calibration_db -cf - . | tar -C "$OUT/calibration_db" -xf -; fi
echo "    $(find "$OUT/calibration_db" -type f | wc -l) files, $(du -sh "$OUT/calibration_db" | cut -f1)"

echo "=== 3. supporting inputs (weather excluded)"
for d in genotype templates sowing soil lookup project obs; do [[ -d "inputs/$d" ]] && { mkdir -p "$OUT/inputs/$d"; tar -C "inputs/$d" -cf - . | tar -C "$OUT/inputs/$d" -xf -; }; done
[[ -d config ]] && tar -C config -cf - . | tar -C "$OUT/config" -xf -
echo "    $(find "$OUT/inputs" -type f | wc -l) input files, $(du -sh "$OUT/inputs" | cut -f1)"

cat > "$OUT/README.txt" <<EOF
FileX and calibration databases (built $(date '+%F %T') on $(hostname))
================================================================================
filex/<setting>/<Crop>/<run_id>/   DSSAT experiment files (CAL<crop code><chunk>.SNX, up to 99 grid cells = treatments each) and the
                                   cultivar file with the province's coefficient set as cultivar CAL001.  One run_id = one province.
   settings: w5e5_final_run  sowing years 1979-2017, weather station <GridID>7941
             miroc_scenarios sowing years 1960-2018, weather station <GridID>6061 (same FileX for all 100 realizations)
filex/<setting>/<Crop>_FILEX_INDEX.csv   run, region, chunks, treatments, files, weather station example
calibration_db/                    every calibration database: round 1 (<Crop>_calibration_db.csv unless --no-round1-db), round 2,
                                   literature-constrained rounds (lit/), best-per-region tables, <Crop>_final_run_db.csv (final
                                   coefficients per province; target_grid_ids = the cells of the province)
inputs/, config/                   genotype (.CUL/.ECO/.SPE), templates, sowing calendar, soil (WAF.SOL), per-crop project tables
                                   (grid_main.csv: grid, soil id, weather id, elevation; fertilizer, irrigation, initial conditions),
                                   lookup, observations. The weather itself is NOT included (see below).

Weather: W5E5 files <GridID>7941.WTH; MIROC cleaned files /p/tmp/ponraj/miroc_weather_clean/links/<scenario>/<realization>/<GridID>6061.WTH

How a FileX was run (hpc_common.R run_chunk): in an empty folder place the FileX, the .CUL, the soil file copied as WA.SOL
(DSSAT takes the soil file name from the first two characters of the soil id), the needed <station>.WTH files, the DSSAT support files
(DSSATPRO.*, MODEL.ERR), and a DSSBatch.v48:
  \$BATCH
  <blank line>
  @FILEX<88 spaces>TRTNO     RP     SQ     OP     CO
  <file name padded to 89 characters><trt, 7 wide><1><0><0><0>     (one line per treatment 1..n of the FileX)
then run  dscsm048 N DSSBatch.v48 . Yield is read from Summary.OUT (HWAM; Cassava HWAHF). Sequential years: NYERS seasons per treatment.
EOF
( echo "bytes,file"; cd "$OUT" && find . -type f -printf '%s,%P\n' | sort -t, -k2 ) > "$OUT/MANIFEST.csv"
echo "=== 4. done: $(( $(wc -l < "$OUT/MANIFEST.csv") - 1 )) files, $(du -sh "$OUT" | cut -f1)"; du -sh "$OUT"/*/ | sed 's/^/    /'
(( TAR )) && { tar -C "$(dirname "$OUT")" -czf "$OUT.tar.gz" "$(basename "$OUT")" && ls -lh "$OUT.tar.gz" | awk '{print "    "$5"  "$9}'; }
