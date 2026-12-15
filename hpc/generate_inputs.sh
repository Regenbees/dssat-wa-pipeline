#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-12-14
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/generate_inputs.sh   (slurm/generate_inputs.sh in the package)
# =============================================================================
# INPUT GENERATION (step 1 of the menu). Writes every DSSAT input file of a set of runs, one ready-to-run folder per run, and the
# batch files that run them, WITHOUT running DSSAT. Use it to look at the inputs, to run DSSAT yourself, or to run elsewhere.
#
#   bash slurm/generate_inputs.sh --dry-run                              what would be written, and the batch plan
#   bash slurm/generate_inputs.sh                                        write it on this machine (final run databases)
#   bash slurm/generate_inputs.sh --db=calibration --rows=1:50 --submit  write it in a SLURM job (large databases)
#
# Options (all optional)
#   --crops=Maize,Rice,Sorghum,PearlMillet,Cassava
#   --db=final          calibration_db/<Crop>_final_run_db.csv: one row per province, its final coefficients (default)
#   --db=calibration    calibration_db/<Crop>_calibration_db.csv: every candidate coefficient set (thousands of rows)
#   --db=<file>         any run database; {Crop} in the name is replaced by the crop, e.g. calibration_db/{Crop}_best.csv
#   --rows=a:b          rows of the database (default all)
#   --countries=LIST    study area: country numbers or names, e.g. --countries=6,13,16 or --countries=Ghana,Togo (default all)
#   --list-countries    print the numbered country list and stop
#   --fill=nearest      cells of provinces without a calibrated set take the set of the nearest covered cell, so the final
#                       database covers all 2,359 cells (default) | --fill=none: each province on its own cells only
#   --out=<folder>      where to write (default $WORK_BASE/wa_inputs); an existing folder is continued, finished runs kept
#   --sowing=fixed      fixed sowing dates (default) | --sowing=auto: calibrated automatic sowing per grid cell (PLANT=F, the
#                       settings of calibration_db/autoplant/<Crop>_autosow_calib_cells.csv, simulation start 50 days before
#                       the window); cassava, and rice cells that are irrigated, are not in those files and keep fixed dates
#   --weather=w5e5      W5E5 1979-2017 (default) | --weather=miroc --realization=<folder with <GridID>6061.WTH files> (1960-2018)
#   parallel settings of the batch files (the menu suggests them; see docs/PARALLEL.md):
#   --cores=N           cores of one task = runs side by side in one task      (default CORES_PER_NODE of the site file)
#   --runs-per-task=N   run folders one task works through                     (default: all runs in about 2.5 h, cassava 8 h)
#   --at-once=N         tasks running at the same time (array throttle %N)      (default 10)
#   --time=HH:MM:SS     wall time of one task                                  (default: estimated from the runs, with margin)
#   --gen-cores=N       cores used to WRITE the folders (default 1 here, --cores in a --submit job)
#   --submit            write the folders in a SLURM job instead of on this machine
#
# Output
#   <out>/<Crop>/<run_id>/   CAL<cr><k>.SNX  <cultivar>.CUL  WA.SOL  <station>.WTH (links)  DSSATPRO  MODEL.ERR  DSSBatch.v48
#   <out>/<Crop>/RUN_LIST.txt  <out>/<Crop>_INPUT_INDEX.csv (one row per run)  <out>/<Crop>_INPUT_CELLS.csv (one row per cell)
#   <out>/run_one.sh <folder>           runs DSSAT in one folder (Summary.OUT, the other .OUT files and dssat.log land there)
#   <out>/run_<Crop>.sbatch             SLURM array job of one crop, with the parallel settings above
#   <out>/submit_all.sh                 submits every crop's job;  <out>/run_local.sh [cores]  runs everything on this machine
#   <out>/README.txt, SETTINGS.txt
# Sowing: fixed dates (each cell's sowing calendar date + the run's calibrated offset), as in the calibration and the final run.
set -uo pipefail
cd "$(dirname "$0")/.."
PKG="$(pwd)"
source slurm/config.env
CROPS="Maize,Rice,Sorghum,PearlMillet,Cassava"; DBK=final; ROWS=""; CTRY=""; FILL=nearest; OUT="${WORK_BASE:-$PKG/work}/wa_inputs"; WX=w5e5; REAL=""
PCORES=""; PPER=""; PAT=10; PTIME=""; GCORES=""; SUBMIT=0; DRY=0; ARGS=(); SOW=fixed
for a in "$@"; do
  case "$a" in
    --crops=*) CROPS="${a#*=}" ;; --db=*) DBK="${a#*=}" ;; --rows=*) ROWS="${a#*=}" ;; --out=*) OUT="${a#*=}" ;;
    --countries=*) CTRY="${a#*=}" ;; --fill=*) FILL="${a#*=}" ;; --sowing=*) SOW="${a#*=}" ;;
    --list-countries) load_modules "${R_MODULE:-}"; exec $R_BIN scripts/96_generate_inputs.R --list-countries "$PKG" ;;
    --weather=*) WX="${a#*=}" ;; --realization=*) REAL="${a#*=}" ;;
    --cores=*) PCORES="${a#*=}" ;; --runs-per-task=*) PPER="${a#*=}" ;; --at-once=*) PAT="${a#*=}" ;; --time=*) PTIME="${a#*=}" ;;
    --gen-cores=*) GCORES="${a#*=}" ;; --submit) SUBMIT=1; continue ;; --dry-run) DRY=1 ;;
    -h|--help) sed -n 8,42p "$0"; exit 0 ;;
    *) echo "unknown option $a (see --help)"; exit 2 ;;
  esac
  ARGS+=("$a")
done
fail() { echo "ERROR: $*"; exit 1; }
isint() { [[ "$1" =~ ^[0-9]+$ ]] && (( $1 >= 1 )); }
[[ "$OUT" == /* ]] || OUT="$PKG/$OUT"
DEFC="${CORES_PER_NODE:-4}"; [[ "${SCHEDULER:-slurm}" == local ]] && DEFC="${LOCAL_CORES:-$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)}"
PCORES="${PCORES:-$DEFC}"
isint "$PCORES" || fail "--cores must be a whole number of 1 or more (got '$PCORES')"
isint "$PAT" || fail "--at-once must be a whole number of 1 or more (got '$PAT')"
[[ -z "$PPER" ]] || isint "$PPER" || fail "--runs-per-task must be a whole number of 1 or more (got '$PPER')"
[[ -z "$PTIME" || "$PTIME" =~ ^([0-9]+-)?[0-9]{1,3}:[0-9]{2}:[0-9]{2}$ ]] || fail "--time must be HH:MM:SS (got '$PTIME')"
[[ -z "$ROWS" || "$ROWS" =~ ^[0-9]+:[0-9]+$ ]] || fail "--rows must be a:b, e.g. 1:50 (got '$ROWS')"
[[ "$FILL" == nearest || "$FILL" == none ]] || fail "--fill is nearest or none (got '$FILL')"
[[ "$SOW" == fixed || "$SOW" == auto ]] || fail "--sowing is fixed or auto (got '$SOW')"
[[ "$CTRY" != *\'* && "$CTRY" != *'"'* ]] || fail "--countries: give the numbers of --list-countries for names with quotes (e.g. Cote d'Ivoire)"

# the weather of the runs, exactly as the run scripts set it; every scenario switch is cleared (fixed sowing, project management)
unset ADAPT_IRR ADAPT_N ADAPT_N_SPLIT SOW_SHIFT CO2_PPM CO2_OPT AUTO_CELL_FILE SPINUP_DAYS AUTO_PLANT AUTO_WINDOW_FILE CELL_MGMT_FILE \
      AUTO_WINDOW_CENTER AUTO_WINDOW_HALF SENS_GRID_IDS WEATHER_SUFFIX SIM_Y0 SIM_Y1
case "$WX" in
  w5e5) unset WEATHER_DIR; WXT="W5E5 1979-2017 ($PKG/inputs/weather/W5E5)" ;;
  miroc) [[ -n "$REAL" && -d "$REAL" ]] || fail "--weather=miroc needs --realization=<folder holding the <GridID>6061.WTH files of one realization>"
         REAL="$(cd "$REAL" && pwd)"; export WEATHER_DIR="$REAL" WEATHER_SUFFIX=6061 SIM_Y0=1960 SIM_Y1=2018; WXT="MIROC6 1960-2018 ($REAL)" ;;
  *) fail "--weather is w5e5 or miroc (got '$WX')" ;;
esac
SOWT="fixed dates (calendar date + calibrated offset)"
if [[ "$SOW" == auto ]]; then   # the same switches as slurm/submit_all_autosow.sh and the final run (submit_final_run.sh --sowing=auto)
  export AUTO_CELL_FILE="calibration_db/autoplant/{crop}_autosow_calib_cells.csv" SPINUP_DAYS=50
  SOWT="automatic per grid cell (calibrated settings, start 50 days before the window); cassava and irrigated rice: fixed dates"
fi

dbfile() {  # dbfile crop -> path of its run database (relative to the package when inside it)
  case "$DBK" in final) echo "calibration_db/$1_final_run_db.csv" ;; calibration) echo "calibration_db/$1_calibration_db.csv" ;; *) echo "${DBK//\{Crop\}/$1}" ;; esac
}
cost_of() { case "$1" in Cassava) echo 4.23 ;; *) echo 0.44 ;; esac; }       # core-hours of one run (all cells, 39-41 seasons)
target_of() { case "$1" in Cassava) echo 8 ;; *) echo 2.5 ;; esac; }          # hours one task should take
ceil() { awk -v a="$1" -v b="$2" 'BEGIN { x = a / b; printf "%d", (x == int(x)) ? x : int(x) + 1 }'; }
hms() { awk -v h="$1" 'BEGIN { if (h < 0.25) h = 0.25; m = int(h * 60 + 0.5); printf "%02d:%02d:00", int(m / 60), m % 60 }'; }

# ---- what will be written, and the batch plan per crop ----------------------------------------------------------------------
IFS=',' read -ra CL <<< "$CROPS"; TOTAL=0; CELLS=0
load_modules "${R_MODULE:-}"
SEL=(--fill="$FILL"); [[ -n "$CTRY" ]] && SEL+=(--countries="$CTRY"); [[ -n "$ROWS" ]] && SEL+=(--rows="$ROWS")
put() { printf -v "$1_$2" '%s' "$3"; }; get() { local v="$1_$2"; echo "${!v}"; }   # per-crop values (bash 3.2: no associative arrays)
echo "Input generation -> $OUT"
echo "  weather   $WXT;  sowing: $SOWT"
for c in "${CL[@]}"; do
  f=$(dbfile "$c"); [[ -f "$f" ]] || fail "$c: run database $f not found"
  n=$(( $(wc -l < "$f") - 1 )); a=1; b=$n
  if [[ -n "$ROWS" ]]; then a=${ROWS%%:*}; b=${ROWS##*:}; (( b > n )) && b=$n; fi
  (( b >= a )) || fail "$c: rows $ROWS are outside its $n rows"
  cnt=$($R_BIN scripts/96_generate_inputs.R "$PKG" "$c" "${TMPDIR:-/tmp}" --db="$f" "${SEL[@]}" --count-only 2>&1) \
    || fail "$c: $(echo "$cnt" | grep -v '^Execution halted' | grep -m1 -A1 '^Error' | sed 's/^Error[^:]*: //' | tr '\n' ' ')"
  read -r nr nc AREA <<< "$(echo "$cnt" | tail -1)"
  (( nr >= 1 )) || fail "$c: no run of $f has cells in the study area"
  TOTAL=$(( TOTAL + nr )); CELLS=$(( CELLS + nc )); put NR "$c" "$nr"
  k=$(cost_of "$c")
  p=${PPER:-$(awk -v c="$PCORES" -v t="$(target_of "$c")" -v k="$k" 'BEGIN { p = int(c * t / k); if (p < 1) p = 1; print p }')}
  (( p > nr )) && p=$nr; put PER "$c" "$p"; put TASKS "$c" "$(ceil "$nr" "$p")"
  put TM "$c" "${PTIME:-$(hms "$(awk -v r="$(ceil "$p" "$PCORES")" -v k="$k" 'BEGIN { print r * k * 1.3 + 0.25 }')")}"
  printf '  %-12s %6d runs, %5d cells (rows %d:%d of %s)  ->  %d task(s) x %d runs, %d cores, %s each, %d at once\n' \
    "$c" "$nr" "$nc" "$a" "$b" "$f" "$(get TASKS "$c")" "$p" "$PCORES" "$(get TM "$c")" "$PAT"
done
LINKS=$CELLS
echo "  area      $AREA;  cells of provinces without a calibrated set: $( [[ $FILL == nearest ]] && echo "set of the nearest covered cell" || echo "left out" )"
echo "  files     about $(( TOTAL * 30 )) input files and $LINKS weather links (one per cell) in $TOTAL run folders"
(( LINKS > 2000000 )) && echo "  WARNING   that is many files for one folder tree: check the file-count quota of $(dirname "$OUT") (docs/PARALLEL.md)"
[[ "$DRY" == 1 ]] && { echo "(dry run: nothing written)"; exit 0; }

# ---- write the folders: here, or in a SLURM job --------------------------------------------------------------------------------
if [[ "$SUBMIT" == 1 ]]; then
  mkdir -p logs
  WA=""; (( ${#ARGS[@]} )) && WA="$(printf '%q ' "${ARGS[@]}")"          # quoted: country names may hold spaces
  GT=$(hms "$(awk -v n="$TOTAL" -v c="${GCORES:-$PCORES}" 'BEGIN { print n * 0.01 / c + 0.5 }')")
  J=$(sbatch --parsable --job-name=dssat_inputs --nodes=1 --ntasks=1 --cpus-per-task="${GCORES:-$PCORES}" --time="$GT" \
      --output=logs/inputs_%j.out --error=logs/inputs_%j.err \
      --wrap="bash slurm/generate_inputs.sh $WA--gen-cores=${GCORES:-$PCORES}") || fail "sbatch refused the job (message above)"
  echo "input generation: job ${J%%;*}   (logs/inputs_${J%%;*}.out); the batch files are in $OUT when it has ended"; exit 0
fi
mkdir -p "$OUT" || fail "cannot create $OUT"
OUT="$(cd "$OUT" && pwd -P)"
# the output folder may lie outside the folders the container sees (package, WORK_BASE, ...): bind it too
addbind() { export CONTAINER_BINDS="${CONTAINER_BINDS:+$CONTAINER_BINDS,}$1"; export APPTAINER_BINDPATH="$CONTAINER_BINDS" SINGULARITY_BINDPATH="$CONTAINER_BINDS"; }
[[ -n "${CONTAINER:-}" ]] && addbind "$OUT"
for c in "${CL[@]}"; do
  f=$(dbfile "$c")
  $R_BIN scripts/96_generate_inputs.R "$PKG" "$c" "$OUT" --db="$f" "${SEL[@]}" --cores="${GCORES:-1}" || fail "$c: input generation failed (message above)"
done

# ---- the batch files ---------------------------------------------------------------------------------------------------------
cat > "$OUT/run_one.sh" <<EOF
#!/bin/bash
# runs DSSAT in ONE run folder written by slurm/generate_inputs.sh:  bash run_one.sh <folder>
# (Summary.OUT, the other .OUT files and dssat.log are written into that folder)
source "$PKG/slurm/config.env" >/dev/null 2>&1
export CONTAINER_BINDS="\${CONTAINER_BINDS:+\$CONTAINER_BINDS,}$OUT"; export APPTAINER_BINDPATH="\$CONTAINER_BINDS" SINGULARITY_BINDPATH="\$CONTAINER_BINDS"
d="\$1"; cd "\$d" || exit 1
[[ -s Summary.OUT ]] && { echo "done before: \$d"; exit 0; }
if [[ -n "\${CONTAINER:-}" ]]; then "$PKG/slurm/container_bin/_in_container" /opt/dssat/dscsm048 N DSSBatch.v48 > dssat.log 2>&1
else "\${DSSAT_EXE:-$PKG/dssat/dscsm048}" N DSSBatch.v48 > dssat.log 2>&1; fi
[[ -s Summary.OUT ]] && echo "ok: \$d" || { echo "FAILED (no Summary.OUT, see dssat.log and ERROR.OUT): \$d"; exit 1; }
EOF
for c in "${CL[@]}"; do
  cat > "$OUT/run_$c.sbatch" <<EOF
#!/bin/bash
#SBATCH --job-name=dssat_run_$c
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=$PCORES
#SBATCH --time=$(get TM "$c")
#SBATCH --array=1-$(get TASKS "$c")%$PAT
#SBATCH --output=$PKG/logs/run_${c}_%A_%a.out
#SBATCH --error=$PKG/logs/run_${c}_%A_%a.err
# written by slurm/generate_inputs.sh $(date '+%F %T'): $c, $(get NR "$c") runs, $(get PER "$c") per task, $PCORES side by side.
# Change the parallel settings above (or generate again with --cores --runs-per-task --at-once --time). Submit: bash submit_all.sh
source "$PKG/slurm/config.env"
L=$OUT/$c/RUN_LIST.txt; P=$(get PER "$c")
A=\$(( (SLURM_ARRAY_TASK_ID - 1) * P + 1 )); Z=\$(( A + P - 1 ))
sed -n "\${A},\${Z}p" "\$L" | xargs -P "\${SLURM_CPUS_PER_TASK:-$PCORES}" -I{} bash "$OUT/run_one.sh" {}
EOF
done
cat > "$OUT/submit_all.sh" <<EOF
#!/bin/bash
# submits the run job of every crop (account, partition and QOS come from the site file through slurm/config.env)
source "$PKG/slurm/config.env"; mkdir -p "$PKG/logs"; cd "$OUT"
EOF
for c in "${CL[@]}"; do echo "echo \"$c: job \$(sbatch --parsable run_$c.sbatch)\"" >> "$OUT/submit_all.sh"; done
cat > "$OUT/run_local.sh" <<EOF
#!/bin/bash
# runs every folder on THIS machine, [cores] side by side (default all cores):  bash run_local.sh 8
N="\${1:-\$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)}"
cat $(for c in "${CL[@]}"; do printf '"%s" ' "$OUT/$c/RUN_LIST.txt"; done)| xargs -P "\$N" -I{} bash "$OUT/run_one.sh" {}
EOF
chmod +x "$OUT"/*.sh
{ echo "Input generation $(date '+%F %T') from $PKG"; echo "database $DBK  rows ${ROWS:-all}  countries ${CTRY:-all}  fill $FILL  weather $WXT  sowing fixed"
  echo "parallel: cores per task $PCORES, tasks at once $PAT"; for c in "${CL[@]}"; do echo "  $c: $(get NR "$c") runs, $(get TASKS "$c") tasks x $(get PER "$c") runs, $(get TM "$c")"; done; } > "$OUT/SETTINGS.txt"
cat > "$OUT/README.txt" <<EOF
DSSAT input files written by slurm/generate_inputs.sh (see SETTINGS.txt). Nothing has been run yet.

<Crop>/<run_id>/   one run = one coefficient set (one database row) on all its grid cells and seasons:
                   CAL<cr><k>.SNX   FileX, up to 99 grid cells (= treatments) each
                   *.CUL [*.SPE]    the coefficients of this run (cultivar CAL001)
                   WA.SOL, *.WTH    soil and weather (links), DSSATPRO + MODEL.ERR
                   DSSBatch.v48     every treatment of every FileX: dscsm048 N DSSBatch.v48
<Crop>/RUN_LIST.txt, <Crop>_INPUT_INDEX.csv   the folders, with region, countries, cells, FileX files and treatments
<Crop>_INPUT_CELLS.csv                       every cell: country, province, the run (set) it is in, filled from the nearest set or not

Run them:
  bash submit_all.sh          SLURM: one array job per crop (run_<Crop>.sbatch holds the parallel settings; edit them there)
  bash run_local.sh [cores]   on this machine
  bash run_one.sh <folder>    one run
Results: Summary.OUT (one line per cell and season) in every run folder.
EOF
echo
echo "Written: $OUT"
echo "  run all with SLURM:     bash $OUT/submit_all.sh"
echo "  or on this machine:     bash $OUT/run_local.sh <cores>"
echo "  parallel settings:      $OUT/run_<Crop>.sbatch (cores, time, tasks at once), described in $OUT/README.txt"
