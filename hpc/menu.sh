#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-12-02
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/menu.sh   (slurm/menu.sh in the package)
# =============================================================================
# INTERACTIVE LAUNCHER: choose what to run, the folders, the crops, the calibration table and the processors, with suggestions,
# and look at the results, without remembering any script or option. Every choice ends in the same submit scripts and
# workers as the documented commands (docs/HOW_TO_RUN.md); the menu prints each command before it runs it and keeps a
# record of it in runs/<date>_<time>_<what>.txt, so every run can be repeated by hand.
#
#   cd <package> && bash slurm/menu.sh             the menu
#   bash slurm/menu.sh --dry-run                   the same, but print the commands instead of running or submitting them
#
# Works on the login node. With CONTAINER set (slurm/config.env) R and DSSAT come from the image; with SCHEDULER=local the
# jobs run on this machine instead of SLURM. Needs nothing beyond bash and the package.
set -uo pipefail
PKG="$(cd "$(dirname "$0")/.." && pwd)"
DRY=0; for a in "$@"; do case "$a" in --dry-run) DRY=1 ;; -h|--help) sed -n 8,17p "$0"; exit 0 ;; *) echo "unknown option $a"; exit 2 ;; esac; done

CROPS_ALL="Maize Rice Sorghum PearlMillet Cassava"
# core-hours of ONE calibration run (one coefficient set, all 2359 cells, 41 seasons) on one core; same numbers as
# scripts/42_build_hpc_package.R (cereals measured 0.44 h, cassava 4.23 h on the PIK cluster)
cost_of() { case "$1" in Cassava) echo 4.23 ;; *) echo 0.44 ;; esac; }
# hours one array task should take (long enough to start few tasks, short enough to get through the queue)
target_of() { case "$1" in Cassava) echo 8 ;; *) echo 2.5 ;; esac; }

# ---- small helpers -------------------------------------------------------------------------------------------------------------
B=$(tput bold 2>/dev/null || true); N=$(tput sgr0 2>/dev/null || true)
hr()   { printf '%s\n' "------------------------------------------------------------------------------------------"; }
say()  { printf '%s\n' "$*"; }
ask()  { local p="$1" d="${2:-}" v; read -r -p "$p${d:+ [$d]}: " v || exit 0; echo "${v:-$d}"; }   # ask "question" default
confirm() { local v; v=$(ask "$1 (y/n)" "${2:-y}"); [[ "$v" == y* || "$v" == Y* ]]; }
pick() {  # pick "question" default item1 item2 ... -> echoes the chosen item
  local q="$1" d="$2"; shift 2; local i=1 it
  for it in "$@"; do printf '  %2d) %s\n' "$i" "$it" >&2; i=$((i + 1)); done
  local v; v=$(ask "$q" "$d")
  if [[ "$v" =~ ^[0-9]+$ ]] && (( v >= 1 && v <= $# )); then eval "echo \"\${$v}\""; else echo "$v"; fi
}
ceil() { awk -v a="$1" -v b="$2" 'BEGIN { x = a / b; printf "%d", (x == int(x)) ? x : int(x) + 1 }'; }
hms()  { awk -v h="$1" 'BEGIN { if (h < 0.25) h = 0.25; m = int(h * 60 + 0.5); printf "%02d:%02d:00", int(m / 60), m % 60 }'; }
tosec() { awk -F: '{ if (NF == 3) print $1*3600 + $2*60 + $3; else if (NF == 2) print $1*60 + $2; else print $1*60 }' <<< "${1#*-}"; }
RECORD=""
newrecord() { mkdir -p "$PKG/runs"; RECORD="$PKG/runs/$(date +%F_%H%M%S)_$1.txt"
  { echo "# $(date '+%F %T')  $1  (slurm/menu.sh$([[ $DRY == 1 ]] && echo ", dry run"))"; echo "# package $PKG"; } > "$RECORD"; }
note() { [[ -n "$RECORD" ]] && echo "# $*" >> "$RECORD"; }
run() {  # run "command"  : print, record, then run (or only print with --dry-run)
  say "${B}\$ $*${N}"; [[ -n "$RECORD" ]] && echo "$*" >> "$RECORD"
  if [[ "$DRY" == 1 ]]; then say "  (dry run: not executed)"; return 0; fi
  ( cd "$PKG" && eval "$*" )
}
rows_of() { [[ -f "$1" ]] && echo $(( $(wc -l < "$1") - 1 )) || echo 0; }

# ---- the package and its site file ---------------------------------------------------------------------------------------------
load_site() {
  [[ -f "$PKG/slurm/config.env" ]] || { say "No slurm/config.env in $PKG: is this a package folder?"; return 1; }
  # shellcheck disable=SC1091
  source "$PKG/slurm/config.env"
  CORES="${CORES_PER_NODE:-$(nproc 2>/dev/null || echo 4)}"
  [[ "${SCHEDULER:-slurm}" == local ]] && CORES="${LOCAL_CORES:-$CORES}"
}
show_site() {
  hr; say "${B}Package (main simulation folder):${N} $PKG"
  say "  scheduler   ${SCHEDULER:-slurm}   account ${HPC_ACCOUNT:-(none)}   partition ${HPC_PARTITION:-(none)}   QOS ${HPC_QOS:-(none)}"
  say "  cores/node  $CORES   longest task ${HPC_TIME:-?}"
  if [[ -n "${CONTAINER:-}" ]]; then
    local st="found"; [[ "$CONTAINER" == /* && ! -f "$CONTAINER" ]] && st="${B}MISSING${N}"
    say "  container   $CONTAINER ($st, ${CONTAINER_RUNTIME:-apptainer}${CONTAINER_MODULE:+, module $CONTAINER_MODULE})"
  else say "  DSSAT       ${DSSAT_EXE:-?}   R module ${R_MODULE:-(none)}"; fi
  say "  scratch     ${SCRATCH_DIR:-?}"
  local c f; for c in $CROPS_ALL; do
    f=""; [[ -f "$PKG/calibration_db/${c}_calibration_db.csv" ]] && f="calibration $(rows_of "$PKG/calibration_db/${c}_calibration_db.csv") rows"
    [[ -f "$PKG/calibration_db/${c}_final_run_db.csv" ]] && f="${f:+$f, }final run $(rows_of "$PKG/calibration_db/${c}_final_run_db.csv") provinces"
    printf '  %-12s %s\n' "$c" "${f:-no database}"
  done
  local w; w=$(find "$PKG/inputs" -maxdepth 3 -name '*.WTH' 2>/dev/null | head -1)
  [[ -d "$PKG/inputs" ]] && say "  inputs      present${w:+ (weather found)}" || say "  inputs      ${B}MISSING${N}: copy inputs/ first (docs/PORTING.md, step 2)"
  hr
}
change_pkg() {
  local p; p=$(ask "Path of another package folder (holds slurm/config.env)" "$PKG")
  [[ -f "$p/slurm/config.env" ]] || { say "No slurm/config.env in $p"; return; }
  PKG="$(cd "$p" && pwd)"; load_site
}

choose_crops() {  # -> CROPS (space separated)
  say "Crops: $CROPS_ALL" >&2
  local v; v=$(ask "Which crops (names or numbers 1-5, space separated, 'all')" "${1:-all}")
  if [[ "$v" == all ]]; then echo "$CROPS_ALL"; return; fi
  local out="" x arr; read -ra arr <<< "${v//,/ }"
  for x in "${arr[@]}"; do
    if [[ "$x" =~ ^[1-5]$ ]]; then out="$out $(echo $CROPS_ALL | cut -d' ' -f"$x")"
    elif [[ " $CROPS_ALL " == *" $x "* ]]; then out="$out $x"
    else say "  unknown crop '$x' (skipped)" >&2; fi
  done; echo "${out# }"
}

idle_nodes() {
  [[ "${SCHEDULER:-slurm}" == local ]] && { echo 1; return; }
  command -v sinfo >/dev/null || { echo "?"; return; }
  sinfo -h ${HPC_PARTITION:+-p "$HPC_PARTITION"} -t idle -o '%D' 2>/dev/null | awk '{ s += $1 } END { print s + 0 }'
}

# ---- processors: suggestion for one crop ---------------------------------------------------------------------------------------
# sets: S_TASKS S_PER S_NODES S_TIME S_WALL for $1=crop $2=rows
suggest() {
  local crop="$1" rows="$2" cost tgt per tasks
  cost=$(cost_of "$crop"); tgt=$(target_of "$crop")
  per=$(awk -v c="$CORES" -v t="$tgt" -v k="$cost" 'BEGIN { p = int(c * t / k); if (p < 1) p = 1; print p }')
  (( per > rows )) && per=$rows; (( per < 1 )) && per=1
  tasks=$(ceil "$rows" "$per")
  S_PER=$per; S_TASKS=$tasks
  # one task: rows over cores rounds, each round costs one run; 30 % margin
  local rounds; rounds=$(ceil "$per" "$CORES")
  S_TIME=$(awk -v r="$rounds" -v k="$cost" 'BEGIN { print r * k * 1.3 + 0.25 }')
  local lim; lim=$(tosec "${HPC_TIME:-24:00:00}")
  S_TIME=$(awk -v t="$S_TIME" -v l="$lim" 'BEGIN { if (t * 3600 > l) t = l / 3600; print t }')
  S_NODES=$(( tasks < 10 ? tasks : 10 ))
  [[ "$crop" == Cassava ]] && S_NODES=$(( tasks < 40 ? tasks : 40 ))
}

# ---- 1. reproduction check -----------------------------------------------------------------------------------------------------
do_smoke() {
  newrecord smoke_test
  say "Simulates one province per crop with the final parameters and compares every grid-year with the project's yields."
  say "Needs calibration_db/<Crop>_final_run_db.csv. About 30-60 minutes; 1 node, 5 cores."
  local crops; crops=$(choose_crops all); [[ -z "$crops" ]] && return
  local opt=""; [[ "$crops" != "$CROPS_ALL" ]] && opt="--crops=${crops// /,}"
  run "bash slurm/smoke_test.sh --submit $opt"
  say "Result when done: menu 7 (results), or: cat results_smoke/SMOKE_RESULT.csv"
}

# ---- 2. quick test of a few rows -----------------------------------------------------------------------------------------------
do_quick() {
  newrecord quick_test
  local crop db n rows out
  crop=$(pick "Crop" 1 $CROPS_ALL)
  db=$(choose_db "$crop") || return
  n=$(rows_of "$PKG/$db"); say "  $db has $n rows"
  rows=$(ask "Rows to run (a:b)" "1:3")
  out=$(ask "Results folder (inside the package)" "results_test")
  local a=${rows%%:*} b=${rows##*:} k; k=$(( b - a + 1 )); (( k < 1 )) && k=1
  local c=$(( k < CORES ? k : CORES ))
  local t; t=$(hms "$(awk -v k="$(cost_of "$crop")" -v r="$(ceil "$k" "$c")" 'BEGIN { print r * k * 1.5 + 0.25 }')")
  say "Suggested: one task, $c cores (one per row), time $t"
  write_job "quick_$crop" "$crop" "$db" "$a" "$b" "$k" 1 1 "$c" "$t" "$out"
  confirm "Submit it" && submit_job "quick_$crop"
  say "Each finished row writes results in $out/$crop/; log in logs/quick_${crop}_<job>.out"
}

# write_job name crop db a b per tasks at_once cores time out  -> slurm/.menu_<name>.sbatch (and a copy next to the record)
write_job() {
  local name="$1" crop="$2" db="$3" a="$4" b="$5" per="$6" tasks="$7" at="$8" cores="$9" tm="${10}" out="${11}" job="slurm/.menu_$1.sbatch"
  note "$name: crop=$crop db=$db rows=$a:$b runs_per_task=$per tasks=$tasks at_once=$at cores=$cores time=$tm results=$out"
  if [[ "$DRY" == 1 ]]; then say "  (dry run: would write $job: --array=1-$tasks%$at, $cores cores, $tm, rows $a:$b of $db -> $out/)"; return; fi
  cat > "$PKG/$job" <<EOF
#!/bin/bash
#SBATCH --job-name=dssat_$name
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=$cores
#SBATCH --time=$tm
#SBATCH --array=1-$tasks%$at
#SBATCH --output=logs/${name}_%A_%a.out
#SBATCH --error=logs/${name}_%A_%a.err
# written by slurm/menu.sh $(date '+%F %T'): $crop, $db rows $a:$b, $per runs per task, results in $out/
set -euo pipefail
source "\${SLURM_SUBMIT_DIR:-.}/slurm/config.env"
load_modules "\$R_MODULE" "\$DSSAT_MODULE"
cd "$PKG"
A=\$(( $a + (SLURM_ARRAY_TASK_ID - 1) * $per )); Z=\$(( A + $per - 1 )); (( Z > $b )) && Z=$b
export RESULTS_DIR="$out"
\$R_BIN scripts/hpc_run_iterations.R $crop --rows=\$A:\$Z --cores=\${SLURM_CPUS_PER_TASK:-$cores} --db=$db --task=\$SLURM_ARRAY_TASK_ID
EOF
  [[ -n "$RECORD" ]] && cp "$PKG/$job" "${RECORD%.txt}_$name.sbatch"
}
submit_job() {  # submit_job name
  local job="slurm/.menu_$1.sbatch"; mkdir -p "$PKG/logs"
  say "${B}\$ sbatch $job${N}"; [[ -n "$RECORD" ]] && echo "sbatch $job" >> "$RECORD"
  [[ "$DRY" == 1 ]] && { say "  (dry run: not submitted)"; return; }
  local j; j=$(cd "$PKG" && sbatch --parsable "$job") && { say "  job $j   (logs/$1_${j}_<task>.out)"; note "$1 job $j"; }
}

choose_db() {  # choose_db crop -> relative path of a database in calibration_db/
  local crop="$1" list=() f
  for f in "$PKG"/calibration_db/"${crop}"_*.csv; do [[ -f "$f" ]] && list+=("calibration_db/$(basename "$f")"); done
  [[ ${#list[@]} -eq 0 ]] && { say "No calibration_db/${crop}_*.csv in the package." >&2; return 1; }
  local d=1 i=1; for f in "${list[@]}"; do [[ "$f" == *"${crop}_calibration_db.csv" ]] && d=$i; i=$((i + 1)); done
  say "Calibration table for $crop (calibration_db/):" >&2
  pick "Table" "$d" "${list[@]}"
}

# ---- 3. calibration ------------------------------------------------------------------------------------------------------------
do_calibration() {
  newrecord calibration
  local crops out; crops=$(choose_crops all); [[ -z "$crops" ]] && return
  out=$(ask "Results folder for this calibration (inside the package; 'results' = the main one)" "results_calib_$(date +%Y%m%d)")
  [[ -d "$PKG/$out" ]] && say "  note: $PKG/$out exists; rows already done there are skipped, new rows are added."
  local idle; idle=$(idle_nodes)
  say "Cores per node: $CORES.  Idle nodes in ${HPC_PARTITION:-the partition} now: $idle."
  local crop db rows sel ids=""
  for crop in $crops; do
    hr; say "${B}$crop${N}"
    db=$(choose_db "$crop") || continue
    rows=$(rows_of "$PKG/$db")
    sel=$(ask "Rows of $db to run: 'all' ($rows), or a:b for a part" all)
    local a=1 b=$rows; if [[ "$sel" == *:* ]]; then a=${sel%%:*}; b=${sel##*:}; fi
    local n=$(( b - a + 1 ))
    suggest "$crop" "$n"
    local corehours; corehours=$(awk -v n="$n" -v k="$(cost_of "$crop")" 'BEGIN { printf "%.0f", n * k }')
    say "  $n runs x $(cost_of "$crop") core-h = about $corehours core-hours"
    say "  ${B}Suggestion:${N} $S_TASKS array tasks of $S_PER runs, 1 node ($CORES cores) each, time $(hms "$S_TIME") per task,"
    say "              $S_NODES nodes at once -> about $(awk -v t="$S_TASKS" -v p="$S_NODES" -v h="$S_TIME" 'BEGIN { printf "%.1f", (int((t + p - 1) / p)) * h }') hours in all once running"
    local per nodes tm cores
    per=$(ask "  Runs per task" "$S_PER"); cores=$(ask "  Cores per task" "$CORES")
    nodes=$(ask "  Tasks (nodes) at once" "$S_NODES"); tm=$(ask "  Time per task (HH:MM:SS)" "$(hms "$S_TIME")")
    local tasks; tasks=$(ceil "$n" "$per")
    write_job "$crop" "$crop" "$db" "$a" "$b" "$per" "$tasks" "$nodes" "$cores" "$tm" "$out"
    ids="$ids $crop"
  done
  [[ -z "$ids" ]] && return
  hr; confirm "Submit the calibration of:$ids" || { say "Nothing submitted (job files are in slurm/.menu_<Crop>.sbatch)."; return; }
  for crop in $ids; do submit_job "$crop"; done
  say "Follow with menu 6 (status). Rank the runs when they are done: menu 7 > calibration ranking (results folder $out)."
}

# ---- 4. final run and validation -----------------------------------------------------------------------------------------------
do_final() {
  newrecord final_run
  say "Simulates every province with its final coefficient set (W5E5, 1979-2017), then rasters, validation and the package."
  say "Results in results_finalrun/ (validation in results_finalrun/validation/). One node per crop, about 1-6 hours."
  local mode; mode=$(pick "What" 1 "simulate and validate" "validation only again (no simulation)")
  local crops; crops=$(choose_crops all); [[ -z "$crops" ]] && return
  local opt="--crops=${crops// /,}"
  if [[ "$mode" == validation* ]]; then run "bash slurm/submit_final_run.sh $opt --post-only"; return; fi
  # the run databases: rebuild from a finalized table (calibration_db/<Crop>_<table>_best_per_region.csv), or use the ones there
  local tabs have=1 c; tabs=$(ls "$PKG"/calibration_db/*_best_per_region.csv 2>/dev/null | sed -E 's#.*/[A-Za-z]+_(.*)_best_per_region.csv#\1#' | sort -u | tr '\n' ' ')
  for c in $crops; do [[ -f "$PKG/calibration_db/${c}_final_run_db.csv" ]] || have=0; done
  say "Final run databases (calibration_db/<Crop>_final_run_db.csv) for every chosen crop: $([[ $have == 1 ]] && echo yes || echo no)"
  say "Finalized tables (calibration_db/<Crop>_<table>_best_per_region.csv): ${tabs:-none}"
  local how=rebuild; [[ $have == 1 ]] && how=$(pick "Run databases" 1 "use the ones there (as copied)" "rebuild from a finalized table")
  local tab="" extra=""
  if [[ "$how" == use* ]]; then extra="--keep-db"
  else
    [[ -z "$tabs" ]] && { say "No finalized tables: copy calibration_db/ from the live package first."; return; }
    tab="--table=$(ask "Table" litfinal)"
    [[ " $crops " == *" Rice "* ]] && confirm "Rice with its water-practice table litirr (as in the project)" y && extra="--table-for=Rice:litirr"
  fi
  run "bash slurm/submit_final_run.sh $opt $tab $extra --dry-run"
  confirm "Submit it" n && run "bash slurm/submit_final_run.sh $opt $tab $extra"
}

# ---- 5. climate scenarios ------------------------------------------------------------------------------------------------------
do_scen() {
  newrecord scenarios
  local kind; kind=$(pick "Which run" 1 "MIROC6 hist-nat and historical" "CO2 fixed at 284 ppm" "adaptation: irrigation / nitrogen / both" "sowing date shifted" "automatic sowing (adaptation)")
  case "$kind" in
    MIROC6*)
      local first crops par out
      first=$(ask "Realizations (1-50; 1 = a small test)" 1); crops=$(choose_crops Maize)
      out=$(ask "Results folder" "results_scen_test")
      local tasks=$(( first * 2 * $(wc -w <<< "$crops") ))
      say "  $tasks tasks (2 scenarios x $first realizations x crops), one node each, about 1-3 hours per task."
      par=$(ask "Tasks at once (stay at 30 or below: file-count limit, docs/PARALLEL.md)" $(( tasks < 30 ? tasks : 30 )))
      run "bash slurm/submit_miroc_all.sh --first=$first --crops=${crops// /,} --max-parallel=$par --out=$out --dry-run"
      confirm "Submit it" n && run "bash slurm/submit_miroc_all.sh --first=$first --crops=${crops// /,} --max-parallel=$par --out=$out" ;;
    CO2*)        run "bash slurm/submit_co2_sensitivity.sh --verify"; confirm "Submit the full run" n && run "bash slurm/submit_co2_sensitivity.sh" ;;
    adaptation:*) local m; m=$(pick "Measure" 3 irr fert both)
                 run "bash slurm/submit_adaptation.sh --measure=$m --verify"; confirm "Submit the full run" n && run "bash slurm/submit_adaptation.sh --measure=$m" ;;
    sowing*)     run "bash slurm/submit_sowing_shift.sh --verify"; confirm "Submit the full run" n && run "bash slurm/submit_sowing_shift.sh" ;;
    automatic*)  run "bash slurm/submit_adapt_autosow.sh --verify"; confirm "Submit the full run" n && run "bash slurm/submit_adapt_autosow.sh" ;;
  esac
  say "The --verify step simulates one province in a few minutes and prints what DSSAT applied; check it before the full run."
}

# ---- 6. status -----------------------------------------------------------------------------------------------------------------
do_status() {
  hr
  if command -v squeue >/dev/null; then
    say "${B}Running and waiting jobs${N}"; squeue -u "$USER" -o '%.12i %.22j %.8T %.10M %.10l %.5D %R' 2>/dev/null | head -40
    if command -v sacct >/dev/null; then
      say; say "${B}Finished in the last 24 hours (failed ones first)${N}"
      sacct -u "$USER" -S "$(date -d '-1 day' +%F 2>/dev/null || date -v-1d +%F)" -X -n -o 'JobID%18,JobName%22,State%12,Elapsed' 2>/dev/null \
        | sort -k3,3 | awk '$3 != "RUNNING" && $3 != "PENDING"' | head -30
    fi
  fi
  local l; l=$(ls -t "$PKG"/logs/*.out 2>/dev/null | head -1)
  [[ -n "$l" ]] && { say; say "${B}Newest log${N} $l"; tail -n 15 "$l"; }
  local e; e=$(ls -t "$PKG"/logs/*.err 2>/dev/null | head -5 | xargs -r grep -l -iE 'error|fail|killed' 2>/dev/null | head -3)
  [[ -n "$e" ]] && { say; say "${B}Recent error logs with errors:${N}"; echo "$e"; }
  say; say "Records of what this menu ran: $PKG/runs/"
}

# ---- 7. results ----------------------------------------------------------------------------------------------------------------
table() { column -t -s, 2>/dev/null || cat; }
do_results() {
  local what; what=$(pick "Show" 1 "reproduction check (smoke test)" "validation of the final run" "calibration ranking (best runs)" "progress of a calibration")
  case "$what" in
    reproduction*)
      [[ -f "$PKG/results_smoke/SMOKE_RESULT.csv" ]] && tr -d '"' < "$PKG/results_smoke/SMOKE_RESULT.csv" | table || say "No results_smoke/SMOKE_RESULT.csv yet."
      say "PASS = 99 % of the grid-years within 1 kg/ha of the project's final run." ;;
    validation*)
      local v="$PKG/results_finalrun/validation"; [[ -d "$v" ]] || { say "No $v yet: run menu 4 first."; return; }
      local k; k=$(pick "Yields" 1 detrended actual)
      say; say "${B}Domain ($k)${N}"; tr -d '"' < "$v/validation_domain_$k.csv" | cut -d, -f1-16 | table
      say; say "${B}Countries ($k), R2, d, nRMSE, PBIAS${N}"
      tr -d '"' < "$v/validation_country_$k.csv" | awk -F, 'NR == 1 { for (i = 1; i <= NF; i++) h[$i] = i }
        { print $h["crop"] "," $h["unit"] "," $h["n"] "," $h["R2"] "," $h["d"] "," $h["nRMSE"] "," $h["PBIAS"] }' | table | head -60
      if [[ -f "$v/validation_province_$k.csv" ]]; then
        say; say "${B}Provinces ($k): median over provinces${N}"
        tr -d '"' < "$v/validation_province_$k.csv" | awk -F, 'NR == 1 { for (i = 1; i <= NF; i++) h[$i] = i; next }
          { c = $h["crop"]; n[c]++; r[c, n[c]] = $h["R2"]; d[c, n[c]] = $h["d"]; w[c, n[c]] = $h["pct_within_30"] }
          function med(a, c, k,   i, j, t, x) { for (i = 1; i <= k; i++) x[i] = a[c, i] + 0
            for (i = 2; i <= k; i++) { t = x[i]; for (j = i - 1; j >= 1 && x[j] > t; j--) x[j + 1] = x[j]; x[j + 1] = t }
            return (k % 2) ? x[(k + 1) / 2] : (x[k / 2] + x[k / 2 + 1]) / 2 }
          END { print "crop,provinces,median_R2,median_d,median_pct_within_30"
            for (c in n) printf "%s,%d,%.2f,%.2f,%.0f\n", c, n[c], med(r, c, n[c]), med(d, c, n[c]), med(w, c, n[c]) }' | table
      fi
      say; say "Files: $v/ (also per grid-year: <Crop>_grid_year_sim_obs.csv)" ;;
    calibration\ ranking*)
      local out crops; out=$(ask "Results folder of the calibration" results); crops=$(choose_crops all)
      local obj; obj=$(pick "Ranking by" 1 composite d R2 RMSE NSE)
      newrecord ranking; run "RESULTS_DIR=$out Rscript scripts/hpc_collect.R ${crops// /,} $obj" ;;
    progress*)
      local out c; out=$(ask "Results folder of the calibration" results)
      for c in $CROPS_ALL; do
        [[ -d "$PKG/$out/$c" ]] || continue
        local fl nf nl; fl=$(ls "$PKG/$out/$c"/summary_task/summary_task*.csv "$PKG/$out/$c"/summary_task*.csv 2>/dev/null)
        nf=$(printf '%s\n' "$fl" | grep -c . || true); nl=$( [[ -n "$fl" ]] && cat $fl | wc -l || echo 0); local done=$(( nl - nf ))
        printf '  %-12s %6s runs finished of %s\n' "$c" "$done" "$(rows_of "$PKG/calibration_db/${c}_calibration_db.csv")"
      done ;;
  esac
}

# ---- 8. check the site ---------------------------------------------------------------------------------------------------------
do_check() { run "bash slurm/check_site.sh"; }

# ---- help: how to allocate processors ------------------------------------------------------------------------------------------
do_help() {
  cat <<EOF
${B}How the processors are used${N}
  One calibration run = one coefficient set simulated on all 2359 cells for 41 seasons, on ONE core, by one DSSAT process
  at a time. A task on a node with $CORES cores runs $CORES of them side by side; a core that finishes takes the next run.
  Cost of one run on one core:  cereals about 0.44 h, cassava about 4.2 h (its season is a year long).

  hours of one task   = ceil(runs per task / cores) x cost x 1.3 (margin)
  core-hours of a crop = runs x cost             e.g. 9,800 maize runs = 4,300 core-hours = 43 node-hours on 100 cores

${B}Rules of thumb on the PIK cluster${N}
  - one task = one whole node; ask for $CORES cores, not more (memory and file system are the limits, not the CPU)
  - aim for tasks of 2-3 hours (cereals) and about 8 hours (cassava); the queue starts short tasks sooner
  - many tasks at once is fine for calibration (each task has its own scratch folder); scenarios: at most 30 at once and
    at most two scenario runs at the same time (file-count limit of /p/tmp)
  - test first: menu 2 with 3 rows tells you the real time of one run on this cluster; adjust "runs per task" from it
  - idle nodes now ($(idle_nodes)) are a hint only; SLURM starts the rest when nodes free up
  - a task killed at its time limit loses only the runs it had not finished: submitting again skips finished runs
EOF
}

# ---- main loop -----------------------------------------------------------------------------------------------------------------
load_site || exit 1
[[ "$DRY" == 1 ]] && say "${B}DRY RUN: commands are printed, nothing is run or submitted.${N}"
show_site
while true; do
  say; say "${B}DSSAT West Africa: what do you want to do?${N}"
  say "   1) check that this cluster reproduces the project (smoke test)"
  say "   2) quick test: a few calibration rows of one crop"
  say "   3) calibration: choose crops, table, results folder and processors"
  say "   4) final run and validation"
  say "   5) climate scenarios and adaptation runs"
  say "   6) status of my jobs"
  say "   7) results: reproduction, validation, calibration ranking, progress"
  say "   8) check the site file (slurm/config.env)"
  say "   9) change the package folder      h) how to allocate processors      s) show the setup      q) quit"
  c=$(ask "Choice" q)
  RECORD=""
  case "$c" in
    1) do_smoke ;; 2) do_quick ;; 3) do_calibration ;; 4) do_final ;; 5) do_scen ;; 6) do_status ;; 7) do_results ;;
    8) do_check ;; 9) change_pkg; show_site ;; h|H) do_help ;; s|S) show_site ;; q|Q) exit 0 ;; *) say "?" ;;
  esac
  [[ -n "$RECORD" ]] && say "(record: ${RECORD#$PKG/})"
done
