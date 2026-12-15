#!/bin/bash
# Runs DSSAT 4.8 on one crop folder:   bash run_dssat.sh <crop folder> [full path of the DSSAT executable]
# (default executable: $DSSAT_EXE). DSSAT must be called by its FULL path. Summary.OUT and dssat.log land in the folder.
d="${1:?usage: bash run_dssat.sh <crop folder> [DSSAT executable]}"; exe="${2:-${DSSAT_EXE:-}}"
[[ -n "$exe" && -x "$exe" ]] || { echo "give the DSSAT executable (full path) as 2nd argument or in DSSAT_EXE"; exit 1; }
cd "$d" || exit 1
"$exe" N DSSBatch.v48 > dssat.log 2>&1
[[ -s Summary.OUT ]] && echo "ok: $d/Summary.OUT" || { echo "FAILED: no Summary.OUT (see dssat.log, ERROR.OUT)"; exit 1; }
