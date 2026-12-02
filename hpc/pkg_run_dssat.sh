#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-23
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : run_dssat.sh (of the DSSAT West Africa run package)
# =============================================================================
# RUN DSSAT ON ONE FOLDER OF FILEX (all grid cells of one crop and one simulation).
#
#   bash run_dssat.sh <folder with *.SNX> [--weather=<folder with .WTH files>] [--out=<output folder>] [--dssat=<dscsm048>] [--force]
#
#   <folder>    e.g. simulations/A_fixed_sowing_date/standard/w5e5_1979-2017/Maize, or your own folder with your own FileX
#   --weather   default: weather/W5E5 for a w5e5 folder. A miroc6 folder needs it, e.g. --weather=weather/MIROC6_historical_r1i1p1f1
#   --out       default: outputs/<same path as the folder> (a folder outside simulations/: <folder>/output)
#   --dssat     default: dssat/dscsm048 of this package (Linux). Another DSSAT 4.8 executable works too; its own DSSATPRO file is used.
#   --force     run again into an output folder that already holds a Summary.OUT
#
# The folder is not changed: its FileX, .CUL (and .SPE/.ECO if any) are copied into the output folder together with the soil file, the
# weather files the FileX name (FIELDS, WSTA) and the DSSAT setup files, and DSSAT runs there: dscsm048 N DSSBatch.v48.
# DSSBatch.v48 is taken from the folder; without one, it is written for every treatment of every FileX in the folder.
# Result: <out>/Summary.OUT (one row per grid cell and season; TNAM = GridID) and <out>/dssat_console.log.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SIM=""; WTH=""; OUTD=""; EXE="$HERE/dssat/dscsm048"; FORCE=0
for a in "$@"; do case "$a" in
  --weather=*) WTH="${a#*=}" ;; --out=*) OUTD="${a#*=}" ;; --dssat=*) EXE="${a#*=}" ;; --force) FORCE=1 ;;
  -h|--help) sed -n '8,22p' "$0"; exit 0 ;; -*) echo "unknown option $a"; exit 2 ;; *) SIM="$a" ;; esac; done
[[ -n "$SIM" && -d "$SIM" ]] || { echo "usage: bash run_dssat.sh <folder with *.SNX> [--weather=<dir>] [--out=<dir>]"; exit 2; }
SIM="$(cd "$SIM" && pwd)"
shopt -s nullglob; FX=("$SIM"/*.SNX "$SIM"/*.[A-Z][A-Z]X); shopt -u nullglob
FX=($(printf '%s\n' "${FX[@]}" | sort -u)); [[ ${#FX[@]} -gt 0 ]] || { echo "ERROR: no FileX (*.SNX) in $SIM"; exit 2; }
if [[ -z "$WTH" ]]; then
  case "$SIM" in *miroc6*) echo "ERROR: $SIM is a MIROC6 simulation: give --weather=weather/MIROC6_<scenario>_<realization> (or your own folder)"; exit 2 ;;
                 *) WTH="$HERE/weather/W5E5" ;; esac
fi
[[ -d "$WTH" ]] || { echo "ERROR: weather folder $WTH not found"; exit 2; }; WTH="$(cd "$WTH" && pwd)"
if [[ -z "$OUTD" ]]; then
  case "$SIM" in "$HERE/simulations/"*) OUTD="$HERE/outputs/${SIM#$HERE/simulations/}" ;; *) OUTD="$SIM/output" ;; esac
  [[ "$WTH" != "$HERE/weather/W5E5" ]] && OUTD="$OUTD/$(basename "$WTH")"        # one output folder per weather set
fi
[[ -f "$OUTD/Summary.OUT" && "$FORCE" == 0 ]] && { echo "ERROR: $OUTD/Summary.OUT exists; give --force to run again or another --out"; exit 2; }
[[ -x "$EXE" ]] || { echo "ERROR: DSSAT executable $EXE not found or not executable"; exit 2; }
EXE="$(cd "$(dirname "$EXE")" && pwd)/$(basename "$EXE")"; DH="$(dirname "$EXE")"
mkdir -p "$OUTD"; OUTD="$(cd "$OUTD" && pwd)"
[[ "$OUTD" == "$SIM" ]] && { echo "ERROR: the output folder must not be the FileX folder itself"; exit 2; }
# the output folder is cleaned before a run only if this script made it (marker file); any other non-empty folder is refused
if [[ -n "$(ls -A "$OUTD")" && ! -f "$OUTD/.run_dssat_output" ]]; then echo "ERROR: $OUTD is not empty and was not made by run_dssat.sh; give another --out"; exit 2; fi
touch "$OUTD/.run_dssat_output"
find "$OUTD" -maxdepth 1 \( -name '*.OUT' -o -name '*.WTH' -o -name '*.SNX' -o -name '*.[A-Z][A-Z]X' -o -name '*.CUL' -o -name '*.SPE' -o -name '*.ECO' -o -name '*.SOL' -o -name 'DSSBatch.v48' -o -name 'DSSATPRO.*' -o -name 'MODEL.ERR' \) -delete

# inputs into the output folder
cp "${FX[@]}" "$OUTD"/
for f in "$SIM"/*.CUL "$SIM"/*.SPE "$SIM"/*.ECO "$SIM"/*.SOL; do [[ -f "$f" ]] && cp "$f" "$OUTD"/; done
ls "$OUTD"/*.SOL >/dev/null 2>&1 || cp "$HERE/soil/WA.SOL" "$OUTD/WA.SOL"
if [[ -f "$DH/DSSATPRO.template" ]]; then sed "s#@DSSAT_HOME@#$DH#g" "$DH/DSSATPRO.template" > "$OUTD/DSSATPRO.L48"
else for f in "$DH"/DSSATPRO.*; do [[ -f "$f" ]] && cp "$f" "$OUTD"/; done; fi
[[ -f "$DH/MODEL.ERR" ]] && cp "$DH/MODEL.ERR" "$OUTD"/
# treatments: from the folder's DSSBatch.v48, or every treatment of every FileX
ntrt() { awk '/^\*TREATMENTS/{t=1;next} t&&/^\*/{t=0} t&&/^@/{next} t&&/^ *[0-9]+ /{n++} END{print n+0}' "$1"; }
if [[ -f "$SIM/DSSBatch.v48" ]]; then cp "$SIM/DSSBatch.v48" "$OUTD"/
else { printf '$BATCH\n\n@FILEX%88sTRTNO     RP     SQ     OP     CO\n' ""
       for f in "${FX[@]}"; do n=$(ntrt "$f"); for (( t = 1; t <= n; t++ )); do printf '%-89s%7d%7d%7d%7d%7d\n' "$(basename "$f")" $t 1 0 0 0; done; done; } > "$OUTD/DSSBatch.v48"; fi
NT=$(( $(wc -l < "$OUTD/DSSBatch.v48") - 3 ))
# weather: every station named in the FIELDS of the FileX
ST=$(for f in "${FX[@]}"; do awk '/^@L ID_FIELD/{t=1;next} /^@L|^\*/{t=0} t&&NF>=3{print $3}' "$f"; done | sort -u)
miss=0; for s in $ST; do if [[ -f "$WTH/$s.WTH" ]]; then ln -sf "$WTH/$s.WTH" "$OUTD/$s.WTH"; else miss=$((miss+1)); [[ $miss -le 5 ]] && echo "  missing weather file $WTH/$s.WTH"; fi; done
[[ $miss -gt 0 ]] && { echo "ERROR: $miss of $(echo "$ST" | wc -w) weather files missing in $WTH (names come from the FileX: <GridID><suffix>.WTH)"; exit 3; }

echo "$(date '+%F %T') DSSAT: ${#FX[@]} FileX, $NT treatments, $(echo "$ST" | wc -w) weather stations from $WTH"
echo "    in:  $SIM"; echo "    out: $OUTD"
export LD_LIBRARY_PATH="$DH/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
cd "$OUTD" && "$EXE" N DSSBatch.v48 > dssat_console.log 2>&1; rc=$?
for s in $ST; do [[ -L "$OUTD/$s.WTH" ]] && rm -f "$OUTD/$s.WTH"; done                       # only the links made above
if [[ -s "$OUTD/Summary.OUT" ]]; then
  nr=$(awk 'h&&/^ *[0-9]/{n++} /^@/{h=1} END{print n+0}' "$OUTD/Summary.OUT")
  echo "$(date '+%F %T') done: Summary.OUT with $nr rows ($NT treatments x seasons), DSSAT exit code $rc"
  [[ -s "$OUTD/ERROR.OUT" ]] && echo "    note: DSSAT wrote ERROR.OUT - have a look"
  exit 0
fi
echo "$(date '+%F %T') FAILED: no Summary.OUT (DSSAT exit code $rc); see $OUTD/dssat_console.log and ERROR.OUT"; tail -5 "$OUTD/dssat_console.log"; exit 1
