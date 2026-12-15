#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-12-03 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/menu.sh   (slurm/menu.sh in the package)
# =============================================================================
# INTERACTIVE LAUNCHER: 0 study area and crops (countries -> grid cells), then connected steps on those cells and crops:
# 1 calibration (rows of each crop -> input files -> simulations, W5E5), 2 best calibration (best run per province and grid ->
# table of the final run), 3 final run (input files, simulations, validation and rasters for W5E5, MIROC6 historical and
# hist-nat); 4 other scenarios; 7 smoke test (optional reproduction check of the cluster). Every step that submits jobs shows its parallel settings
# (cores per task, runs per task, tasks at once, time per task) through ONE function, plan_parallel, and lets you change
# them; defaults can be set once in the site file (PAR_CORES, PAR_AT_ONCE, PAR_TASK_HOURS). It shows where each crop stands and the next
# step (runs/STATUS.txt), logs every step in runs/pipeline_log.csv, and never repeats finished work.
# Every choice ends in the same submit scripts and workers as the documented commands (docs/HOW_TO_RUN.md); the menu
# prints each command before it runs it and keeps it in runs/<date>_<time>_<what>.txt, so a run can be repeated by hand.
#
#   cd <package> && bash slurm/menu.sh             the menu
#   bash slurm/menu.sh --dry-run                   the same, but print the commands instead of running or submitting them
#
# Works on the login node. With CONTAINER set (slurm/config.env) R and DSSAT come from the image; with SCHEDULER=local the
# jobs run on this machine instead of SLURM. Needs nothing beyond bash and the package.
set -uo pipefail
PKG="$(cd "$(dirname "$0")/.." && pwd)"
DRY=0; for a in "$@"; do case "$a" in --dry-run) DRY=1 ;; -h|--help) sed -n 8,18p "$0"; exit 0 ;; *) echo "unknown option $a"; exit 2 ;; esac; done

CROPS_ALL="Maize Rice Sorghum PearlMillet Cassava"
# Sowing of steps 1 and 3: calibrated automatic sowing per grid cell (PLANT=F, calibration_db/autoplant/<Crop>_autosow_calib_cells.csv,
# start 50 days before the window) for maize, sorghum, pearl millet and rainfed rice; cassava and irrigated rice keep fixed dates
# (they are not in those files). SOWING=fixed in the site file: fixed calibrated dates everywhere, as before.
SOWING="${SOWING:-auto}"
AUTO_CELLS_TEMPLATE="calibration_db/autoplant/{crop}_autosow_calib_cells.csv"
# core-hours of ONE calibration run (one coefficient set, all 2359 cells, 41 seasons) on one core; same numbers as
# scripts/42_build_hpc_package.R (cereals measured 0.44 h, cassava 4.23 h on the PIK cluster)
# A study area of fewer cells (menu 0) costs proportionally less: cost x cells / 2359.
cost_of() { local k; case "$1" in Cassava) k=4.23 ;; *) k=0.44 ;; esac
  awk -v k="$k" -v n="$(area_cells 2>/dev/null || echo 2359)" 'BEGIN { x = k * n / 2359; if (x < 0.01) x = 0.01; printf "%.3g", x }'; }
# hours one array task should take (long enough to start few tasks, short enough to get through the queue)
target_of() { case "$1" in Cassava) echo 8 ;; *) echo 2.5 ;; esac; }

# ---- small helpers -------------------------------------------------------------------------------------------------------------
B=$(tput bold 2>/dev/null || true); N=$(tput sgr0 2>/dev/null || true)
hr()   { printf '%s\n' "------------------------------------------------------------------------------------------"; }
say()  { printf '%s\n' "$*"; }
ask()  { local p="$1" d="${2:-}" v; read -r -p "$p${d:+ [$d]}: " v || { echo >&2; kill -TERM "$MAIN_PID" 2>/dev/null; exit 0; }; echo "${v:-$d}"; }   # ask "question" default; input ended (Ctrl-D) = quit
MAIN_PID=$$; trap 'exit 0' TERM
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
  local tmp; tmp=$(mktemp); ( cd "$PKG" && eval "$*" ) 2>&1 | tee "$tmp"; local rc=${PIPESTATUS[0]}
  # job ids printed by the submit scripts ("job 123", "Submitted batch job 123", "job 123 submitted", --parsable "123")
  LAST_JOBS=$(grep -oE '(job|Job) +[0-9]+|^[0-9]+$' "$tmp" | grep -oE '[0-9]+' | sort -u | tr '\n' ' '); rm -f "$tmp"
  [[ -n "$LAST_JOBS" ]] && note "jobs: $LAST_JOBS"
  return $rc
}

# ---- follow submitted jobs until they end ----------------------------------------------------------------------------------------
# ---- progress in per cent, shown while following ------------------------------------------------------------------------------
pct() { awk -v a="$1" -v b="$2" 'BEGIN { p = (b > 0) ? 100 * a / b : 0; if (p > 100) p = 100; printf "%d%%", p }'; }
summary_lines() {  # simulated seasons so far: data lines of every Summary.OUT under a folder (DSSAT appends one per season)
  [[ -d "$1" ]] || { echo 0; return; }
  find "$1" -name Summary.OUT -exec grep -hcE '^ +[0-9]' {} + 2>/dev/null | awk '{ s += $1 } END { print s + 0 }'
}
SMOKE_CROPS=""
prog_smoke() {  # per crop: seasons simulated of the 312 grid-years (8 cells x 39 years) the reference holds
  local out="" all=0 tot=0 cr n e
  for cr in ${SMOKE_CROPS:-$CROPS_ALL}; do
    e=$(awk -F, -v c="$cr" 'NR > 1 && $1 == c' "$PKG/tests/reference/smoke_reference_w5e5.csv" 2>/dev/null | wc -l | tr -d ' '); [[ "$e" -gt 0 ]] || e=312
    if ls "$PKG/results_smoke/$cr/"*simulated_grid_year* >/dev/null 2>&1; then n=$e
    else n=$(summary_lines "${SCRATCH_DIR:-$PKG/scratch}/smoke_$cr"); (( n > e )) && n=$e; fi
    out="$out $cr $(pct "$n" "$e")"; all=$(( all + n )); tot=$(( tot + e ))
  done
  echo "$(pct "$all" "$tot") done ($out )"
}
CALIB_OUT=""; CALIB_TOTAL=0
prog_calib() {  # calibration runs finished (rows of the summary tables) of the runs submitted
  local fl n=0 nf; fl=$(ls "$PKG/$CALIB_OUT"/*/summary_task/summary_task*.csv "$PKG/$CALIB_OUT"/*/summary_task*.csv 2>/dev/null)
  if [[ -n "$fl" ]]; then nf=$(printf '%s\n' "$fl" | grep -c .); n=$(( $(cat $fl | wc -l) - nf )); fi
  echo "$(pct "$n" "$CALIB_TOTAL") done ($n of $CALIB_TOTAL runs)"
}
prog_tasks() {  # array tasks finished of all tasks of the followed jobs
  command -v sacct >/dev/null || return 0
  sacct -j "$(echo $1 | tr ' ' ',')" -n -o 'JobID%30,State%12' 2>/dev/null | awk '$1 !~ /\./ && $1 !~ /\[/ { t++; if ($2 ~ /COMPLETED|FAILED|TIMEOUT|CANCELLED|OUT_OF/) d++ }
    END { if (t) printf "%d%% of tasks done (%d of %d)", 100 * d / t, d, t }'
}

jobs_alive() {  # jobs_alive "id id ..." -> the ids still waiting or running
  [[ -z "${1// /}" ]] && return 0
  command -v squeue >/dev/null || return 0
  squeue -h -j "$(echo $1 | tr ' ' ',')" -o '%A' 2>/dev/null | sort -u | tr '\n' ' '
}
follow() {  # follow "ids" "what" [function to call when they have ended] [function printing the progress]
  local ids="$1" what="$2" after="${3:-}" prog="${4:-}"
  [[ "$DRY" == 1 || -z "${ids// /}" ]] && return 0
  if [[ "${SCHEDULER:-slurm}" != local ]]; then
    confirm "Wait here and follow $what until it ends (Ctrl-C stops waiting, the job keeps running)" y || {
      say "Not waiting. Choose 5 (status) or 6 (results) later; the menu also shows at the top whether it is still running."; return 0; }
    local stop=0 t0=$SECONDS alive line log
    trap 'stop=1' INT
    while [[ $stop == 0 ]]; do
      alive=$(jobs_alive "$ids"); [[ -z "${alive// /}" ]] && break
      line=$(squeue -h -j "$(echo $alive | tr ' ' ',')" -o '%T' 2>/dev/null | sort | uniq -c | awk '{ printf "%s%d %s", (NR > 1 ? ", " : ""), $1, tolower($2) }')
      if [[ -n "$prog" ]]; then log=$("$prog" "$ids"); else log=$(prog_tasks "$ids"); fi
      printf '\r\033[K  %s | %s | waited %d min | %s' "$what" "${log:-starting}" $(( (SECONDS - t0) / 60 )) "${line:-ending}"
      for _ in $(seq 1 "${MENU_POLL:-30}"); do [[ $stop == 1 ]] && break; sleep 1; done
    done
    trap - INT; echo
    if [[ $stop == 1 ]]; then say "Stopped waiting; $what is still running (choose 5 for its status)."; return 0; fi
    if command -v sacct >/dev/null; then
      say "${B}$what ended:${N}"; sacct -j "$(echo $ids | tr ' ' ',')" -X -n -o 'JobID%18,JobName%22,State%12,Elapsed' 2>/dev/null | head -20
    fi
  fi
  [[ -n "$after" ]] && "$after"
}
rows_of() { [[ -f "$1" ]] && echo $(( $(wc -l < "$1") - 1 )) || echo 0; }

# ---- where each crop stands -----------------------------------------------------------------------------------------------------
# Read from the files every step leaves behind, so there is nothing extra to keep up to date and work done by hand counts too:
#   0 study area   runs/study_area.txt (countries, cells, crops)
#   1 calibration  <folder>/<Crop>/summary_task*.csv (one row a run)   needs <Crop>_calibration_db.csv; inputs in <folder>/inputs/
#   2 ranking      <folder>/<Crop>_best_per_region.csv                 needs the finished calibration
#     finalizing   calibration_db/<Crop>_<table>_best_per_region.csv   outside the menu (the project's literature step)
#   3 final run    results_finalrun/<Crop>/summary_out/<run>/          needs a finalized table or the copied final_run_db
#   3 validation   results_finalrun/validation/                        starts by itself after the final run
#   3 MIROC6       results_finalrun_miroc/<scenario>/<realization>/    historical and hist-nat, submitted with the final run
#   4 scenarios    results_scen*/<Crop>/                               other scenarios; best after the validation
#   7 smoke test   results_smoke/SMOKE_RESULT.csv                      optional reproduction check of this cluster
smoke_of() {  # PASS / FAIL / - for a crop
  local f="$PKG/results_smoke/SMOKE_RESULT.csv"; [[ -f "$f" ]] || { echo "-"; return; }
  tr -d '"' < "$f" | awk -F, -v c="$1" 'NR == 1 { for (i = 1; i <= NF; i++) h[$i] = i; next } $h["crop"] == c { r = $h["result"] } END { print (r == "") ? "-" : r }'
}
task_files() { ls "$PKG/$1/$2"/summary_task/summary_task*.csv "$PKG/$1/$2"/summary_task*.csv 2>/dev/null; }   # task_files folder crop
runs_done() {  # runs_done folder crop -> distinct runs with a result (run_id is the first column)
  local fl; fl=$(task_files "$1" "$2"); [[ -z "$fl" ]] && { echo 0; return; }
  awk -F, 'FNR > 1 { d[$1] = 1 } END { n = 0; for (k in d) n++; print n }' $fl
}
missing_rows() {  # missing_rows folder crop db -> row ranges a:b of the database with no result yet (for --rows=a:b)
  local fl; fl=$(task_files "$1" "$2")
  awk -F, -v db="$PKG/$3" 'FILENAME != db { if (FNR > 1) done[$1] = 1; next }
    FNR > 1 { n++; if (!($1 in done)) { if (s && n == p + 1) p = n; else { if (s) out = out " " s ":" p; s = n; p = n } } }
    END { if (s) out = out " " s ":" p; print substr(out, 2) }' $fl "$PKG/$3"
}
calib_state() {  # calib_state crop -> CS_DIR CS_DB CS_A CS_B (rows asked for) CS_LEFT (runs of them with no result yet); fails if none
  local l n; l=$(calib_of "$1"); [[ -z "$l" ]] && return 1
  CS_A=""; CS_B=""; read -r CS_DIR CS_DB CS_A CS_B <<< "$l"
  n=$(rows_of "$PKG/$CS_DB"); [[ -z "$CS_A" ]] && CS_A=1; [[ -z "$CS_B" || "$CS_B" -gt "$n" ]] && CS_B=$n
  read -r CS_LEFT _ _ <<< "$(missing_in "$CS_DIR" "$1" "$CS_DB" "$CS_A" "$CS_B")"
}
calib_of() {  # calib_of crop -> "folder db [a b]" of the newest calibration of this crop (runs/.calib_<Crop>: folder, database, rows asked for)
  local c="$1" l d; l=$(cat "$PKG/runs/.calib_$c" 2>/dev/null)
  if [[ -n "$l" && -d "$PKG/${l%% *}/$c" ]]; then echo "$l"; return; fi
  for d in $(ls -td "$PKG"/results*/"$c" 2>/dev/null); do
    d=${d#$PKG/}; d=${d%/$c}
    case "$d" in results_finalrun|results_smoke|results_scen*|results_test) continue ;; esac
    [[ -n "$(task_files "$d" "$c")" ]] && { echo "$d calibration_db/${c}_calibration_db.csv"; return; }
  done
}
tables_of() {  # finalized tables of a crop (names), not the final run's own winner table
  ls "$PKG"/calibration_db/"$1"_*_best_per_region.csv "$PKG"/calibration_db/lit/"$1"_*_best_per_region.csv 2>/dev/null \
    | sed -E "s#.*/$1_(.*)_best_per_region.csv#\1#" | grep -v '^finalrun$' | sort -u | tr '\n' ' ' | sed 's/ $//'
}
final_n() {  # provinces of the last final run database: of the study area (submit_final_run.sh writes it), else the whole one
  local f="$PKG/calibration_db/$1_final_run_db_area.csv"; [[ -f "$f" ]] || f="$PKG/calibration_db/$1_final_run_db.csv"; rows_of "$f"; }
final_done() { if [[ -d "$PKG/results_finalrun/$1/summary_out" ]]; then ls "$PKG/results_finalrun/$1/summary_out" | wc -l | tr -d " "; else echo 0; fi; }
valid_of() {  # date of the validation that holds this crop, or -
  local f; f=$(ls -t "$PKG"/results_finalrun/validation/validation_country_*.csv 2>/dev/null | head -1)
  [[ -n "$f" ]] && grep -q "$1" "$f" && date -r "$f" '+%m-%d' 2>/dev/null || echo "-"
}
scen_of() { local n m; n=$(ls -d "$PKG"/results_scen*/"$1" 2>/dev/null | grep -c .); m=$(ls -d "$PKG"/results_finalrun_miroc/*/*/"$1" 2>/dev/null | grep -c .)
  [[ "$n$m" != 00 ]] && echo "${m} real. / ${n}" || echo "-"; }
QJOBS=""
queue_now() {  # job names of this user in the queue, once per menu screen
  QJOBS=""; [[ "${SCHEDULER:-slurm}" == local ]] && return 0; command -v squeue >/dev/null || return 0
  QJOBS=" $(squeue -u "$USER" -h -o '%j' 2>/dev/null | sort -u | tr '\n' ' ') "
}
busy() { [[ "$QJOBS" == *" $1 "* ]]; }   # busy <job name>
# NEXT_<crop>: the step to do next, worked out in board(); "wait" while the step it needs is in the queue
board() {
  queue_now
  say "  ${B}Where each crop stands${N}  (step: 1 calibration, 2 best calibration, 3 final run with MIROC6, validation and rasters, 4 scenarios; 7 smoke test)"
  printf '  %-12s %-6s %-30s %-24s %-18s %-10s %s\n' crop "7" "1 calibration (runs done)" "2 best table" "3 final run" validation "MIROC6 / 4"
  local c sm cl dir db tot dn bt btf tn fr nf ft va sc nx own
  NEXT_LIST=""
  for c in $(area_crops); do
    sm=$(smoke_of "$c"); busy dssat_smoke && sm="run.."
    cl=$(calib_of "$c"); own=0; bt="-"; btf=""; local left=0
    if [[ -n "$cl" ]]; then
      calib_state "$c"; dir=$CS_DIR; db=$CS_DB; left=$CS_LEFT
      own=1; tot=$(( CS_B - CS_A + 1 )); dn=$(( tot - left )); cl="$dir $dn/$tot"; [[ "$tot" -lt "$(rows_of "$PKG/$db")" ]] && cl="$cl (rows $CS_A:$CS_B)"
      busy "dssat_$c" && cl="$cl run.."
      tn=$(table_of_dir "$dir"); btf="$PKG/calibration_db/${c}_${tn}_best_per_region.csv"
      newest_vtable "$c" "$tn" && btf="$PKG/calibration_db/${c}_${VT}_best_per_region.csv" && tn=$VT
      if [[ -f "$btf" ]]; then bt="$tn"; [[ -n "$(find "$PKG/$dir/$c" -name 'summary_task*.csv' -newer "$btf" 2>/dev/null | head -1)" ]] && bt="$bt (new runs)"
      else bt="no"; fi
      busy dssat_best && bt="run.."
    else cl="from the project"; tot=0; dn=0; bt="project: $(tables_of "$c" | tr ' ' ',')"; [[ "$bt" == "project: " ]] && bt="-"; fi
    nf=$(final_n "$c"); fr=$(final_done "$c"); ft=$(cat "$PKG/runs/.final_$c" 2>/dev/null)
    if [[ "$nf" -gt 0 ]]; then fr="$fr/$nf${ft:+ $ft}"; else fr="no run db"; fi
    busy dssat_finalrun && fr="run.."
    va=$(valid_of "$c"); busy dssat_finalpost && va="run.."
    sc=$(scen_of "$c"); busy dssat_scen && sc="$sc run.."
    printf '  %-12s %-6s %-30s %-24s %-18s %-10s %s\n' "$c" "$sm" "$cl" "$bt" "$fr" "$va" "$sc"
    # the next step: the first one in the order whose result is missing or older than the step before it
    if [[ "$own" == 1 ]] && busy "dssat_$c"; then nx="wait: calibration running"
    elif [[ "$bt" == run.. ]]; then nx="wait: best calibration running"
    elif [[ "$own" == 1 && "$left" -gt 0 ]]; then nx="1) complete the calibration ($left runs left; finished runs are skipped)"
    elif [[ "$own" == 1 && ( "$bt" == no || "$bt" == *"(new runs)" ) ]]; then nx="2) best calibration"
    elif [[ "$own" == 1 && "$ft" != "$bt" ]]; then nx="3) final run with table $bt"
    elif [[ "$own" == 0 && "$nf" -eq 0 && "$bt" == "-" ]]; then nx="1) calibration (no table and no run database)"
    elif [[ "$own" == 0 && "$(final_done "$c")" -eq 0 ]]; then nx="1) calibration (or 3) final run with the project's sets)"
    elif [[ "$fr" == run.. ]]; then nx="wait: final run running"
    elif [[ "$nf" -eq 0 || "$(final_done "$c")" -lt "$nf" ]]; then nx="3) final run"
    elif [[ "$va" == run.. ]]; then nx="wait: validation and rasters running"
    elif [[ "$va" == "-" ]]; then nx="3) validation and rasters only"
    elif [[ "$sc" == "-" ]]; then nx="4) other scenarios"
    else nx="done: 6) results"; fi
    NEXT_LIST="$NEXT_LIST$nx|$c"$'\n'
  done
  say "  ${B}Next:${N} $(printf '%s' "$NEXT_LIST" | awk -F'|' 'NF == 2 { if (!($1 in c)) o[++n] = $1; c[$1] = c[$1] " " $2 }
    END { for (i = 1; i <= n; i++) printf "%s%s:%s", (i > 1 ? "  |  " : ""), o[i], c[o[i]] }')"
  return 0
}
inpkg() {  # inpkg folder -> the folder relative to the package (results are always written as <package>/<folder>), or fails
  local d="${1%/}"
  [[ -d "$PKG/$d" ]] && { echo "$d"; return 0; }                       # an existing folder as it was given (also an old one)
  [[ "$d" == "$PKG/"* ]] && { echo "${d#$PKG/}"; return 0; }           # an absolute path inside the package
  [[ "$d" == /* || "$d" == *..* || -z "$d" ]] && { say "  '$1' is not a folder inside the package: give a name such as results_calib" >&2; return 1; }
  echo "$d"
}
table_of_dir() { local t; t=$(basename "$1"); t=${t#results}; t=${t#_}; echo "${t:-calib}"; }   # results_calib_x -> calib_x
VT=""
newest_vtable() {  # newest_vtable crop table -> VT = table_vN with the highest N that exists (a later best calibration), else false
  local n=2 last=""; while [[ -f "$PKG/calibration_db/$1_$2_v${n}_best_per_region.csv" ]]; do last="$2_v$n"; n=$((n + 1)); done
  VT="$last"; [[ -n "$last" ]]
}
newest_table() { ls -t "$PKG"/calibration_db/"$1"_*_best_per_region.csv "$PKG"/calibration_db/lit/"$1"_*_best_per_region.csv 2>/dev/null | grep -v '_finalrun_best' | head -1 | sed -E "s#.*/$1_(.*)_best_per_region.csv#\1#"; }
plog() {  # plog step crops details [jobs] -> runs/pipeline_log.csv: what was started from this package, by whom and when
  [[ "$DRY" == 1 ]] && return 0; mkdir -p "$PKG/runs"; local f="$PKG/runs/pipeline_log.csv"
  [[ -f "$f" ]] || echo "time,step,crops,details,jobs,user" > "$f"
  printf '%s,%s,"%s","%s","%s",%s\n' "$(date '+%F %T')" "$1" "$(echo $2)" "$3" "$(echo ${4:-})" "$USER" >> "$f"
}
show_db() {  # show_db crop : what a calibration database holds (fixed; change it by editing the file)
  local f="$PKG/calibration_db/$1_calibration_db.csv"
  [[ -f "$f" ]] || { printf '  %-12s no calibration_db/%s_calibration_db.csv\n' "$1" "$1"; return 1; }
  tr -d '"' < "$f" | awk -F, -v c="$1" '
    NR == 1 { for (i = 1; i <= NF; i++) { h[i] = $i; if ($i == "cultivar_name") a = i + 1; if ($i == "fert_level") z = i - 1
                if ($i ~ /^(fert_factor|sow_offset|density_pct|rue_pct|harvest_dap|fert_abs_kg)$/) m[i] = 1 }; nf = NF; next }
    { n++; for (i = 1; i <= nf; i++) if ((i >= a && i <= z) || (i in m)) { v = $i; if (v == "" || v == "NA") continue
        if (!((i, v) in s)) { s[i, v] = 1; k[i]++ }; if (!(i in lo) || v + 0 < lo[i]) lo[i] = v + 0; if (!(i in hi) || v + 0 > hi[i]) hi[i] = v + 0 } }
    END { printf "  %-12s %d runs   coefficients:", c, n; for (i = a; i <= z; i++) if (i in k) printf " %s %g-%g (%d)", h[i], lo[i], hi[i], k[i]
          printf "\n  %-12s        management:", ""; for (i in m) if (i in k) printf " %s %g-%g", h[i], lo[i], hi[i]; print "" }'
}

# ---- the package and its site file ---------------------------------------------------------------------------------------------
load_site() {
  [[ -f "$PKG/slurm/config.env" ]] || { say "No slurm/config.env in $PKG: is this a package folder?"; return 1; }
  # shellcheck disable=SC1091
  source "$PKG/slurm/config.env"
  CORES="${CORES_PER_NODE:-$(nproc 2>/dev/null || echo 4)}"
  [[ "${SCHEDULER:-slurm}" == local ]] && CORES="${LOCAL_CORES:-$CORES}"
  return 0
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
  cost=$(cost_of "$crop"); tgt=${PAR_TASK_HOURS:-$(target_of "$crop")}
  per=$(awk -v c="${PAR_CORES:-$CORES}" -v t="$tgt" -v k="$cost" 'BEGIN { p = int(c * t / k); if (p < 1) p = 1; print p }')
  (( per > rows )) && per=$rows; (( per < 1 )) && per=1
  tasks=$(ceil "$rows" "$per")
  S_PER=$per; S_TASKS=$tasks
  # one task: rows over cores rounds, each round costs one run; 30 % margin
  local rounds; rounds=$(ceil "$per" "${PAR_CORES:-$CORES}")
  S_TIME=$(awk -v r="$rounds" -v k="$cost" 'BEGIN { print r * k * 1.3 + 0.25 }')
  local lim; lim=$(tosec "${HPC_TIME:-24:00:00}")
  S_TIME=$(awk -v t="$S_TIME" -v l="$lim" 'BEGIN { if (t * 3600 > l) t = l / 3600; print t }')
  S_NODES=$(( tasks < 10 ? tasks : 10 ))
  [[ "$crop" == Cassava ]] && S_NODES=$(( tasks < 40 ? tasks : 40 ))
  [[ -n "${PAR_AT_ONCE:-}" ]] && S_NODES=$(( tasks < PAR_AT_ONCE ? tasks : PAR_AT_ONCE ))
}

# ---- parallel settings: ONE function for every step that submits jobs ----------------------------------------------------------
# plan_parallel "what" runs per tasks cores time at_once
#   runs > 0: the runs are split into tasks of <per> runs (runs per task can be changed; tasks follow from it)
#   runs = 0: the step fixes what one task does (one crop, one realization ...); tasks = <tasks>, or 0 = set by the step
# Shows the suggestion, then keeps it or asks each value again (checked). Sets P_PER P_TASKS P_CORES P_TIME P_AT.
# Site-file defaults for every step: PAR_CORES (cores per task), PAR_AT_ONCE (tasks at once), PAR_TASK_HOURS (hours one task
# should take, used for the suggestion of runs per task). See menu h (help) and docs/PARALLEL.md.
plan_parallel() {
  local what="$1" runs="$2" v lim
  P_PER="$3"; P_TASKS="$4"; P_CORES="$5"; P_TIME="$6"; P_AT="$7"; P_CHANGED=0
  (( runs > 0 )) && P_TASKS=$(ceil "$runs" "$P_PER")
  (( P_TASKS > 0 && P_AT > P_TASKS )) && P_AT=$P_TASKS
  pp_show() {
    local t="$P_TASKS task(s)"; (( P_TASKS == 0 )) && t="tasks set by the step"
    (( runs > 0 )) && t="$t x $P_PER runs"
    say "  ${B}Parallel settings${N} ($what): $t, $P_CORES cores and $P_TIME per task, $P_AT task(s) at once"
  }
  pp_show
  confirm "  Use them" y && return 0
  P_CHANGED=1
  if (( runs > 0 )); then
    while :; do v=$(ask "    Runs per task (1 to $runs)" "$P_PER"); [[ "$v" =~ ^[0-9]+$ ]] && (( v >= 1 && v <= runs )) && break
      say "    a whole number from 1 to $runs"; done; P_PER=$v; P_TASKS=$(ceil "$runs" "$P_PER")
  fi
  while :; do v=$(ask "    Cores per task (runs side by side in one task; this cluster: $CORES per node)" "$P_CORES")
    [[ "$v" =~ ^[0-9]+$ ]] && (( v >= 1 )) && break; say "    a whole number of 1 or more"; done; P_CORES=$v
  (( P_CORES > CORES )) && say "    note: more than the $CORES cores of one node; the task waits for a bigger node or is refused"
  while :; do v=$(ask "    Tasks at once (the others wait in the queue)" "$P_AT")
    [[ "$v" =~ ^[0-9]+$ ]] && (( v >= 1 )) && break; say "    a whole number of 1 or more"; done; P_AT=$v
  while :; do v=$(ask "    Time per task (HH:MM:SS)" "$P_TIME")
    [[ "$v" =~ ^([0-9]+-)?[0-9]{1,3}:[0-9]{2}:[0-9]{2}$ ]] && break; say "    as HH:MM:SS, e.g. 06:00:00"; done; P_TIME=$v
  lim=$(tosec "${HPC_TIME:-}"); [[ -n "${HPC_TIME:-}" ]] && (( $(tosec "$P_TIME") > lim )) && \
    say "    note: longer than HPC_TIME=$HPC_TIME of the site file; SLURM refuses it if the partition does not allow it"
  pp_show; note "parallel ($what): per=$P_PER tasks=$P_TASKS cores=$P_CORES time=$P_TIME at_once=$P_AT"
  return 0
}

# ---- 0. study area and crops ---------------------------------------------------------------------------------------------------
# The countries and crops chosen here are kept in runs/study_area.txt (line 1: country numbers, 2: names, 3: cells, 4: crops) and
# used by every later step: the calibration and the final run simulate only these crops on the cells of these countries.
AREA_FILE="$PKG/runs/study_area.txt"
area_nums()  { [[ -f "$AREA_FILE" ]] && sed -n 1p "$AREA_FILE"; }
area_cells() { local n; n=$( [[ -f "$AREA_FILE" ]] && sed -n 3p "$AREA_FILE"); echo "${n:-2359}"; }
area_crops() { local c; c=$( [[ -f "$AREA_FILE" ]] && sed -n 4p "$AREA_FILE"); echo "${c:-$CROPS_ALL}"; }
area_opt()   { local n; n=$(area_nums); [[ -n "$n" && "$(echo "${n//,/ }" | wc -w)" -lt "${NCOUNTRIES:-16}" ]] && echo "--countries=$n"; return 0; }
sow_text() { [[ "$SOWING" == auto ]] && echo "automatic per grid cell (cassava and irrigated rice: fixed dates)" || echo "fixed calibrated dates"; }
area_line() {
  if [[ -f "$AREA_FILE" ]]; then say "  ${B}Study area:${N} $(sed -n 2p "$AREA_FILE") ($(sed -n 3p "$AREA_FILE") grid cells)   ${B}crops:${N} $(area_crops)"
  else say "  ${B}Study area:${N} not chosen yet (option 0)"; fi
}
need_area() { [[ -f "$AREA_FILE" ]] && return 0; say "First choose your study area and crops (option 0)."; do_area && [[ -f "$AREA_FILE" ]]; }
do_area() {
  local clist nco v x ok names cells crops
  clist=$(cd "$PKG" && bash slurm/generate_inputs.sh --list-countries 2>/dev/null)
  [[ -n "$clist" ]] || { say "  The country list could not be read (R is needed: bash slurm/check_site.sh)."; return 1; }
  nco=$(echo "$clist" | wc -l | tr -d ' '); NCOUNTRIES=$nco
  say "${B}Study area${N}: the countries of the grid (number, country, grid cells)"
  echo "$clist" | sed 's/^/    /'
  while :; do v=$(ask "Your countries: their numbers, separated by spaces (e.g. 2 6 13), or 'all'" "$(area_nums | tr ',' ' ' || true)")
    [[ -z "$v" ]] && v=all; [[ "$v" == all ]] && break
    v=$(echo "$v" | tr ',' ' '); ok=1; for x in $v; do [[ "$x" =~ ^[0-9]+$ ]] && (( x >= 1 && x <= nco )) || ok=0; done
    (( ok )) && break; say "  numbers from 1 to $nco, e.g. 2 6 13, or 'all'"; done
  [[ "$v" == all ]] && v=$(seq -s ' ' 1 "$nco")
  v=$(for x in $v; do echo "$x"; done | sort -n -u | tr '\n' ' '); v=${v% }
  names=$(for x in $v; do echo "$clist" | awk -v n="$x" '$1 == n { $1 = ""; sub(/^ +/, ""); sub(/ +[0-9]+ cells$/, ""); print }'; done | paste -sd ',' - | sed 's/,/, /g')
  cells=$(for x in $v; do echo "$clist" | awk -v n="$x" '$1 == n { print $(NF - 1) }'; done | awk '{ s += $1 } END { print s }')
  [[ $(echo $v | wc -w) -eq $nco ]] && names="all $nco countries"
  say "  ${B}Crops${N} to calibrate and simulate (numbers 1-5 in this order, or names):"
  while :; do crops=$(choose_crops "$(area_crops)"); [[ -n "$crops" ]] && break; say "  give crop numbers 1-5 or names, or 'all'"; done
  if [[ "$DRY" == 1 ]]; then say "  (dry run: not saved) study area: $names, $cells cells; crops: $crops"; return 0; fi
  mkdir -p "$PKG/runs"; printf '%s\n%s\n%s\n%s\n' "${v// /,}" "$names" "$cells" "$crops" > "$AREA_FILE"
  say "  Saved: $names ($cells grid cells); crops: $crops. Steps 1 and 3 simulate these crops on these cells."
}

# ---- 7. reproduction check (smoke test, optional) -----------------------------------------------------------------------------------------------------
do_smoke() {
  newrecord smoke_test
  say "Simulates one province per crop with the final parameters and compares every grid-year with the project's yields."
  say "Needs calibration_db/<Crop>_final_run_db.csv. About 30-60 minutes; 1 node, 5 cores."
  local c todo="" ok=""; for c in $CROPS_ALL; do [[ "$(smoke_of "$c")" == PASS ]] && ok="$ok $c" || todo="$todo $c"; done
  [[ -n "$ok" ]] && say "  passed already (results_smoke/SMOKE_RESULT.csv):$ok"
  if [[ -z "$todo" ]]; then confirm "  Every crop has passed. Run it again" n || return; todo="$CROPS_ALL"; fi
  local crops; crops=$(choose_crops "$(echo $todo)"); [[ -z "$crops" ]] && return
  local opt=""; [[ "$crops" != "$CROPS_ALL" ]] && opt="--crops=${crops// /,}"; SMOKE_CROPS="$crops"
  run "bash slurm/smoke_test.sh --submit $opt" && plog "smoke test" "$crops" "" "$LAST_JOBS"
  follow "$LAST_JOBS" "the smoke test" show_smoke prog_smoke
}

# ---- the calibration job (one array task = a block of rows on one node) -------------------------------------------------------

# write_job name crop db a b per tasks at_once cores time out  -> slurm/.menu_<name>.sbatch (and a copy next to the record)
write_job() {
  mkdir -p "$PKG/runs"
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
if [[ -s "$PKG/$out/AREA_CELLS.txt" ]]; then export SENS_GRID_IDS=\$(cat "$PKG/$out/AREA_CELLS.txt"); fi   # the cells of the study area (menu 0)
$( [[ "$SOWING" == auto ]] && echo "export AUTO_CELL_FILE=\"$AUTO_CELLS_TEMPLATE\" SPINUP_DAYS=50   # automatic sowing per cell (cassava, irrigated rice: fixed)" || echo "unset AUTO_CELL_FILE SPINUP_DAYS   # fixed sowing dates" )
\$R_BIN scripts/hpc_run_iterations.R $crop --rows=\$A:\$Z --cores=\${SLURM_CPUS_PER_TASK:-$cores} --db=$db --task=\$SLURM_ARRAY_TASK_ID --skip-done
echo "\$(date '+%F %T'),calibration task ended,$crop,\"task \$SLURM_ARRAY_TASK_ID rows \$A:\$Z in $out\",\${SLURM_ARRAY_JOB_ID:-},\$USER" >> runs/pipeline_log.csv
EOF
  [[ -n "$RECORD" ]] && cp "$PKG/$job" "${RECORD%.txt}_$name.sbatch"
}
submit_job() {  # submit_job name [extra sbatch options, e.g. --dependency=afterany:123]
  local job="slurm/.menu_$1.sbatch" x="${2:-}"; mkdir -p "$PKG/logs"
  say "${B}\$ sbatch $x${x:+ }$job${N}"; [[ -n "$RECORD" ]] && echo "sbatch $x${x:+ }$job" >> "$RECORD"
  [[ "$DRY" == 1 ]] && { say "  (dry run: not submitted)"; return; }
  local j; j=$(cd "$PKG" && sbatch --parsable $x "$job") && { j=${j%%;*}; say "  job $j   (logs/$1_${j}_<task>.out)"; note "$1 job $j"; LAST_JOBS="$LAST_JOBS $j"; }
}



# ---- 1. calibration: rows of each crop -> input files -> simulations --------------------------------------------------------------
missing_in() {  # missing_in folder crop db a b -> "left first last": rows of a:b with no result yet, and their span
  missing_rows "$1" "$2" "$3" | tr ' ' '\n' | awk -F: -v a="$4" -v b="$5" 'NF == 2 { s = ($1 > a) ? $1 : a; e = ($2 < b) ? $2 : b
    if (e >= s) { n += e - s + 1; if (!f || s < f) f = s; if (e > l) l = e } } END { print n + 0, f + 0, l + 0 }'
}
do_calibration() {
  newrecord calibration
  need_area || return
  area_line
  say "Simulates rows of each crop's calibration table (one row = one coefficient set) on every cell of your study area, W5E5"
  say "1979-2017, sowing: $(sow_text), and scores every run against the observed yields there. First the input files of the rows are written (FileX,"
  say ".CUL, soil, weather links: <results folder>/inputs/), then the simulations run. Finished runs are skipped."
  hr; local c crops; crops=$(area_crops); for c in $crops; do show_db "$c"; done; hr
  local prev; prev=$(calib_of "${crops%% *}"); prev=${prev%% *}
  local out; out=$(ask "Results folder (inside the package; the same folder continues a calibration)" "${prev:-results_calib}")
  out=$(inpkg "$out") || return
  # the cells of the study area, kept with the results: a results folder holds the calibration of ONE study area
  local cf="$PKG/$out/AREA_CELLS.txt" tmpc; tmpc=$(mktemp)
  ( cd "$PKG" && load_modules "${R_MODULE:-}" >/dev/null 2>&1; "${R_BIN:-Rscript}" scripts/96_generate_inputs.R . "${crops%% *}" . \
      --db="calibration_db/${crops%% *}_calibration_db.csv" $(area_opt) --write-cells="$tmpc" >/dev/null ) \
    || { say "  The cells of the study area could not be listed (R: bash slurm/check_site.sh)."; rm -f "$tmpc"; return; }
  if [[ -f "$cf" ]] && ! cmp -s "$cf" "$tmpc"; then
    say "  ${B}$out/ holds the calibration of another study area${N}: give a new results folder for this one."; rm -f "$tmpc"; return; fi
  local sf="$PKG/$out/SOWING.txt"
  if [[ -f "$sf" && "$(cat "$sf")" != "$SOWING" ]] || [[ ! -f "$sf" && -n "$(ls "$PKG/$out"/*/summary_task* 2>/dev/null | head -1)" && "$SOWING" != fixed ]]; then
    say "  ${B}$out/ was calibrated with $( [[ -f "$sf" ]] && cat "$sf" || echo fixed) sowing${N}; this calibration uses $SOWING sowing: give a new results folder."; rm -f "$tmpc"; return; fi
  local cells; cells=$(tr ',' '\n' < "$tmpc" | grep -c .)
  say "Cores per node: $CORES.  Idle nodes in ${HPC_PARTITION:-the partition} now: $(idle_nodes).  Cells per run: $cells."
  local crop db rows a b left f l span ids="" sel v; CALIB_OUT="$out"; CALIB_TOTAL=0; SELS=""
  for crop in $crops; do
    db="calibration_db/${crop}_calibration_db.csv"; [[ -f "$PKG/$db" ]] || { say "$crop: no $db (skipped)"; continue; }
    rows=$(rows_of "$PKG/$db"); hr
    while :; do sel=$(ask "${B}$crop${N}: rows of its calibration table ($rows rows): 'all', or a:b (e.g. 1:50 to test first)" "1:50")
      [[ "$sel" == all || "$sel" =~ ^[0-9]+:[0-9]+$ ]] && break; say "  'all' or a:b, e.g. 1:50"; done
    a=1; b=$rows; [[ "$sel" == *:* ]] && { a=${sel%%:*}; b=${sel##*:}; (( b > rows )) && b=$rows; (( a < 1 )) && a=1; }
    (( a > b )) && { say "  rows $sel: nothing to run"; continue; }
    SELS="$SELS $crop:$a:$b"
    read -r left f l <<< "$(missing_in "$out" "$crop" "$db" "$a" "$b")"
    say "  $crop rows $a:$b, $(( b - a + 1 - left )) already done in $out/, $left to run"
    (( left == 0 )) && { say "  nothing left to run"; continue; }
    if [[ "$DRY" == 1 ]]; then run "bash slurm/generate_inputs.sh --crops=$crop --db=calibration --sowing=$SOWING --rows=$f:$l $(area_opt) --out=$PKG/$out/inputs --dry-run"
    else bash "$PKG/slurm/generate_inputs.sh" --crops="$crop" --db=calibration --sowing="$SOWING" --rows="$f:$l" $(area_opt) --out="$PKG/$out/inputs" --dry-run 2>/dev/null \
      | grep -E "^  (files|$crop) " | sed 's/^/  inputs: /'; fi
    span=$(( l - f + 1 ))
    suggest "$crop" "$left"
    local per=$(( S_PER * span / left )); (( per < 1 )) && per=1
    local tasks; tasks=$(ceil "$span" "$per"); (( S_NODES > tasks )) && S_NODES=$tasks
    say "  $left runs x $(cost_of "$crop") core-h = about $(awk -v n="$left" -v k="$(cost_of "$crop")" 'BEGIN { printf "%.1f", n * k }') core-hours"
    plan_parallel "$crop calibration" "$span" "$per" "$tasks" "${PAR_CORES:-$CORES}" "$(hms "$S_TIME")" "$S_NODES"
    write_job "$crop" "$crop" "$db" "$f" "$l" "$P_PER" "$P_TASKS" "$P_AT" "$P_CORES" "$P_TIME" "$out"; CALIB_TOTAL=$(( CALIB_TOTAL + left ))
    eval "INR_$crop=$f:$l"; ids="$ids $crop"
  done
  [[ -z "$ids" ]] && { rm -f "$tmpc"; return; }
  hr; confirm "Write the input files and submit the calibration of:$ids" || { rm -f "$tmpc"; say "Nothing submitted (job files are in slurm/.menu_<Crop>.sbatch)."; return; }
  [[ "$DRY" != 1 ]] && { mkdir -p "$PKG/$out"; cp "$tmpc" "$cf"; echo "$SOWING" > "$PKG/$out/SOWING.txt"; }; rm -f "$tmpc"
  local r wr=1 nrun=0; for crop in $ids; do eval "r=\$INR_$crop"; nrun=$(( nrun + ${r##*:} - ${r%%:*} + 1 )); done
  if (( nrun * cells > 500000 )); then
    say "  The input files of $nrun runs x $cells cells are very many files (one weather link per cell in each run folder);"
    say "  the simulations do not need them (they write their own in scratch)."
    confirm "  Write the input files anyway" n || wr=0
  fi
  for crop in $ids; do eval "r=\$INR_$crop"; (( wr )) || break
    run "bash slurm/generate_inputs.sh --crops=$crop --db=calibration --sowing=$SOWING --rows=$r $(area_opt) --out=$PKG/$out/inputs --submit" \
      || say "  $crop: the input files were not written (message above); the calibration goes on without them"
  done
  LAST_JOBS=""; for crop in $ids; do submit_job "$crop"; done
  local cjobs="$LAST_JOBS"
  if [[ "$DRY" != 1 ]]; then mkdir -p "$PKG/runs"; local ra rb o1 o2 o3 o4 s
    for s in $SELS; do crop=${s%%:*}; [[ " $ids " == *" $crop "* ]] || continue; ra=$(cut -d: -f2 <<< "$s"); rb=$(cut -d: -f3 <<< "$s")
      o1=""; o3=""; o4=""; [[ -f "$PKG/runs/.calib_$crop" ]] && read -r o1 o2 o3 o4 < "$PKG/runs/.calib_$crop"
      if [[ "${o1:-}" == "$out" && -n "${o3:-}" ]]; then (( o3 < ra )) && ra=$o3; (( o4 > rb )) && rb=$o4; fi
      echo "$out calibration_db/${crop}_calibration_db.csv $ra $rb" > "$PKG/runs/.calib_$crop"
    done; fi
  plog calibration "$ids" "rows$SELS into $out ($(sed -n 2p "$AREA_FILE" 2>/dev/null))" "$cjobs"
  say "  Input files: $PKG/$out/inputs/<Crop>/<run_id>/   results: $PKG/$out/<Crop>/"
  if [[ -n "${cjobs// /}" ]] && confirm "Then find the best calibration (step 2) by itself when these runs have ended" y; then
    submit_best "$out" "$ids" "--dependency=afterany:$(echo $cjobs | tr ' ' ':')"
  fi
  follow "$cjobs" "the calibration ($ids )" "" prog_calib
}

# ---- 2. best calibration -------------------------------------------------------------------------------------------------------
# One job: rank every run on the validation (hpc_collect.R: eligibility, composite of d, r, MAE, nRMSE), pick the best run
# per province and per grid cell (hpc_rasterize_best.R --by=grid, with the rasters of that mosaic), and write the best run
# per province with its coefficients as the table of the final run (hpc_finalize_best.R).
best_table_name() {  # best_table_name folder "crops" -> a table name no chosen crop has yet (calib_x, calib_x_v2, ...)
  local t; t=$(table_of_dir "$1"); local n=1 name="$t" c clash
  while :; do clash=0; for c in $2; do [[ -f "$PKG/calibration_db/${c}_${name}_best_per_region.csv" ]] && clash=1; done
    (( clash == 0 )) && break; n=$((n + 1)); name="${t}_v$n"; done
  echo "$name"
}
best_checks() {  # best_checks folder "crops" -> lines for the best job: stop if a calibration run of the rows asked for has no result
  local out="$1" c; echo 'missing=""'
  for c in $2; do
    calib_state "$c" || { CS_DB="calibration_db/${c}_calibration_db.csv"; CS_A=1; CS_B=$(rows_of "$PKG/$CS_DB"); }
    cat <<EOC
n=\$(awk -F, -v db="$PKG/$CS_DB" -v a=$CS_A -v b=$CS_B 'FILENAME != db { if (FNR > 1) d[\$1] = 1; next } FNR > 1 { k++; if (k >= a && k <= b && !(\$1 in d)) m++ } END { print m + 0 }' \$(ls "$PKG/$out/$c"/summary_task/summary_task*.csv "$PKG/$out/$c"/summary_task*.csv 2>/dev/null) "$PKG/$CS_DB")
[[ "\$n" -gt 0 ]] && missing="\$missing $c (\$n runs)"
EOC
  done
  cat <<'EOC'
if [[ -n "$missing" ]]; then
  echo "STOP: step 1 is not complete, runs without a result:$missing. Run step 1 again (finished runs are skipped), then step 2."
  echo "$(date '+%F %T'),best calibration not started,\"$missing\",\"calibration not complete\",${SLURM_JOB_ID:-},$USER" >> runs/pipeline_log.csv
  exit 1
fi
EOC
}
submit_best() {  # submit_best folder "crops" [sbatch options]
  local out="$1" crops; crops=$(echo $2); local cl="${crops// /,}" tn; tn=$(best_table_name "$out" "$crops") job="slurm/.menu_best.sbatch"
  note "best: results=$out crops=$crops table=$tn"
  if [[ "$DRY" != 1 ]]; then cat > "$PKG/$job" <<EOB
#!/bin/bash
#SBATCH --job-name=dssat_best
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=$CORES
#SBATCH --time=06:00:00
#SBATCH --output=logs/best_%j.out
#SBATCH --error=logs/best_%j.err
# written by slurm/menu.sh $(date '+%F %T'): best calibration of $crops in $out/ -> table $tn
set -euo pipefail
source "\${SLURM_SUBMIT_DIR:-.}/slurm/config.env"
load_modules "\$R_MODULE" "\$DSSAT_MODULE"
cd "$PKG"
export RESULTS_DIR="$out"
$(best_checks "$out" "$crops")
echo "== 1/3 rank every run on the validation"; \$R_BIN scripts/hpc_collect.R $cl composite
echo "== 2/3 best run per grid cell, and its rasters"; \$R_BIN scripts/hpc_rasterize_best.R $cl --by=grid || echo "WARNING: best per grid failed (the table for the final run is still made)"
echo "== 3/3 best run per province -> calibration_db/<Crop>_${tn}_best_per_region.csv"; \$R_BIN scripts/hpc_finalize_best.R $out $cl --table=$tn
echo "\$(date '+%F %T'),best calibration ended,\"$crops\",\"table $tn from $out\",\${SLURM_JOB_ID:-},\$USER" >> runs/pipeline_log.csv
EOB
    [[ -n "$RECORD" ]] && cp "$PKG/$job" "${RECORD%.txt}_best.sbatch"; fi
  submit_job best "${3:-}"
  plog "best calibration" "$crops" "table $tn from $out" "${LAST_JOBS##* }"
  say "  The final run (step 3) will offer table $tn when this has ended."
  say "  Rasters of the best run per grid cell: $PKG/$out/rasters/<Crop>/ (<Crop>_yield_mean.tif, one file per year, a stack)"
}
do_best() {
  newrecord best
  say "Ranks every calibration run on the validation, picks the best run per province and per grid cell (with rasters),"
  say "and makes the best run per province, with its coefficients, the table of the final run."
  local c crops="" prev=""; for c in $(area_crops); do [[ -n "$(calib_of "$c")" ]] && { crops="$crops $c"; [[ -z "$prev" ]] && prev=$(calib_of "$c") && prev=${prev%% *}; }; done
  [[ -z "$crops" ]] && { say "No calibration in this package yet: step 1 first."; return; }
  local out; out=$(ask "Results folder of the calibration" "$prev"); out=$(inpkg "$out") || return
  say "  crops (study area, menu 0):$crops"
  local keep="" tn btf; tn=$(table_of_dir "$out")
  for c in $crops; do
    [[ -n "$(task_files "$out" "$c")" ]] || { say "  $c: no runs in $out/$c (skipped)"; continue; }
    if calib_state "$c" && [[ "$CS_DIR" == "$out" && "$CS_LEFT" -gt 0 ]] && [[ -z "$(squeue -u "$USER" -h -n "dssat_$c" -o '%A' 2>/dev/null)" ]]; then
      say "  $c: ${B}step 1 is not complete${N}: $CS_LEFT of $(( CS_B - CS_A + 1 )) runs (rows $CS_A:$CS_B) have no result. Run step 1 again"
      say "       (finished runs are skipped); step 2 can then start by itself. Skipped."; continue
    fi
    btf="$PKG/calibration_db/${c}_${tn}_best_per_region.csv"; newest_vtable "$c" "$tn" && btf="$PKG/calibration_db/${c}_${VT}_best_per_region.csv"
    if [[ -f "$btf" && -z "$(find "$PKG/$out/$c" -name 'summary_task*.csv' -newer "$btf" 2>/dev/null | head -1)" ]]; then
      say "  $c: already done on $(date -r "$btf" '+%F %H:%M' 2>/dev/null) ($(basename "$btf")), no new runs since: skipped"; continue; fi
    keep="$keep $c"
  done
  [[ -z "$keep" ]] && { say "Nothing new to rank (menu 6 shows the best calibration)."; return; }
  local dep="" j; for c in $keep; do j=$(squeue -u "$USER" -h -n "dssat_$c" -o '%A' 2>/dev/null | sort -u | tr '\n' ':'); dep="$dep$j"; done
  [[ -n "$dep" ]] && { say "  calibration jobs still in the queue: this starts when they have ended, and only if every run has a result"; dep="--dependency=afterany:${dep%:}"; }
  confirm "Submit the best calibration of:$keep" y || return
  LAST_JOBS=""; submit_best "$out" "$keep" "$dep"
  follow "$LAST_JOBS" "the best calibration" show_best
}
show_best() {  # the best tables of each crop: provinces, distinct winning runs, and how well the winners fit
  local c t f; for c in $CROPS_ALL; do
    t=$(newest_table "$c"); f="$PKG/calibration_db/${c}_${t}_best_per_region.csv"; [[ -n "$t" && -f "$f" ]] || continue
    tr -d '"' < "$f" | awk -F, -v c="$c" -v t="$t" 'NR == 1 { for (i = 1; i <= NF; i++) h[$i] = i; next }
      { n++; r[$h["final_run_id"]] = 1; sd += $h["d"]; sr += $h["r"] }
      END { k = 0; for (x in r) k++; printf "  %-12s table %-22s %3d provinces, %3d distinct runs, mean d %.2f, mean r %.2f\n", c, t, n, k, sd / n, sr / n }'
  done
  local g; for g in $(ls "$PKG"/results*/*_best_per_grid.csv 2>/dev/null); do
    printf '  %s: %s grid cells, %s distinct runs\n' "${g#$PKG/}" "$(( $(wc -l < "$g") - 1 ))" "$(tail -n +2 "$g" | cut -d, -f1 | sort -u | wc -l | tr -d ' ')"; done
}

# ---- 3. final run: W5E5 and MIROC6, validation and rasters -----------------------------------------------------------------------------------------------
table_for() {  # table_for crop -> the table the final run should use: the newest best calibration of this package, else the project's
  local cl t; cl=$(calib_of "$1")
  if [[ -n "$cl" ]]; then t=$(table_of_dir "${cl%% *}"); newest_vtable "$1" "$t" && t=$VT
    [[ -f "$PKG/calibration_db/$1_${t}_best_per_region.csv" ]] && { echo "$t"; return; }; fi
  local d="$PKG/calibration_db"
  [[ "$1" == Rice && ( -f "$d/Rice_litirr_best_per_region.csv" || -f "$d/lit/Rice_litirr_best_per_region.csv" ) ]] && { echo litirr; return; }
  [[ -f "$d/$1_litfinal_best_per_region.csv" || -f "$d/lit/$1_litfinal_best_per_region.csv" ]] && { echo litfinal; return; }
  echo ""
}
do_final() {
  newrecord final_run; queue_now
  need_area || return
  area_line
  say "Simulates every cell of your study area with the best coefficient set of its province (cells of provinces without one:"
  say "the set of the nearest province), sowing: $(sow_text), in one chain of jobs:"
  say "  W5E5 1979-2017: input files (FileX ...), simulations, validation against the observed yields, rasters  -> results_finalrun/"
  say "  MIROC6 historical and hist-nat 1960-2018: weather cleaning, simulations, rasters per realization and ensemble"
  say "                                                                                      -> results_finalrun_miroc/"
  local crops; crops=$(area_crops)
  local c t nf todo="" post="" notab="" first="" extra=""
  for c in $crops; do
    t=$(table_for "$c"); nf=$(final_n "$c")
    if busy dssat_best && [[ -n "$(calib_of "$c")" ]]; then say "  $c: ${B}step 2 (best calibration) is still running${N}: the final run of $c waits for its table (skipped)"; continue; fi
    if [[ -z "$t" && -n "$(calib_of "$c")" ]]; then say "  $c: calibrated in this package but no best table yet: run step 2 first (skipped)"; continue; fi
    if [[ -n "$t" && "$t" != lit* ]] && calib_state "$c"; then
      if [[ "$CS_LEFT" -gt 0 ]]; then say "  $c: step 1 is not complete ($CS_LEFT runs left): complete it, then step 2 (skipped)"; continue; fi
      if [[ -n "$(find "$PKG/$CS_DIR/$c" -name 'summary_task*.csv' -newer "$PKG/calibration_db/${c}_${t}_best_per_region.csv" 2>/dev/null | head -1)" ]]; then
        say "  $c: new calibration runs since table $t: run step 2 again first (skipped)"; continue; fi
    fi
    if [[ -z "$t" ]]; then say "  $c: no table; it would simulate the copied run database (the project's final coefficients, $nf provinces)"; notab="$notab $c"; todo="$todo $c"; continue; fi
    local src="the project's"; [[ "$t" != lit* ]] && src="best calibration of this package"
    if [[ "$(cat "$PKG/runs/.final_$c" 2>/dev/null)" == "$t" && "$nf" -gt 0 && "$(final_done "$c")" -ge "$nf" ]]; then
      if [[ "$(valid_of "$c")" == "-" ]]; then say "  $c: final run with table $t done; validation and rasters missing"; post="$post $c"
      else say "  $c: already done with table $t ($src), validation $(valid_of "$c"): skipped"; fi
      continue
    fi
    say "  $c: table $t ($src)"; todo="$todo $c"
    if [[ -z "$first" ]]; then first="$t"; elif [[ "$t" != "$first" ]]; then extra="$extra --table-for=$c:$t"; fi
  done
  if [[ -n "$post" ]] && confirm "Make the validation and rasters of:$post" y; then
    say "  Rasters: $PKG/results_finalrun/rasters_final/<Crop>/   validation: $PKG/results_finalrun/validation/"
    run "bash slurm/submit_final_run.sh --crops=$(echo $post | tr ' ' ',') --post-only" && plog "validation and rasters" "$post" "" "$LAST_JOBS" && follow "$LAST_JOBS" "the validation and rasters"
  fi
  [[ -z "$todo" ]] && return
  local old=""; for c in $todo; do [[ "$(final_done "$c")" -gt 0 ]] && old="$old $c"; done
  if [[ -n "$old" ]]; then
    say "  ${B}results_finalrun/ already holds a final run of:$old${N}. Simulating again adds the runs a second time to it:"
    say "  rename results_finalrun first (by hand)."
    confirm "  Simulate again anyway" n || return
  fi
  local opt="--crops=$(echo $todo | tr ' ' ',')" tab
  if [[ -n "$notab" ]]; then
    [[ -n "$first" ]] && { say "  Some crops have a table and some not: run them in two rounds (choose the crops)."; return; }
    confirm "  Simulate the project's final coefficients (copied run databases), not a new calibration" n || return
    tab="--keep-db"
  else tab="--table=$first$extra"; fi
  # MIROC6 historical and hist-nat with the same sets: how many realizations (always from r1)
  local nr=0 v
  if [[ -z "${MIROC_SRC:-}" || ! -d "${MIROC_SRC:-/nonexistent}" ]]; then
    say "  ${B}MIROC6 weather not found${N} (MIROC_SRC=${MIROC_SRC:-empty}): only W5E5 is simulated. To add it, in your clone:"
    say "    bash tools/setup_cluster.sh --site=<name> --hist=<historical folder> --histnat=<hist-nat folder> --code-only"
  else
    while :; do v=$(ask "MIROC6 historical and hist-nat: how many realizations (1-50, always from r1; 1 = a small test; 0 = none)" 1)
      v=$(sed -E 's/[[:space:]]//g; s/^r?1(-|\.\.|,+|:|to)r?([0-9]+)$/\2/' <<< "$v")
      [[ "$v" =~ ^[0-9]+$ ]] && (( v <= 50 )) && break; say "  a number from 0 to 50 (or 1-50)"; done
    nr=$v
    (( nr > 0 )) && say "  MIROC6: $(( nr * 2 * $(wc -w <<< "$todo") )) tasks (2 scenarios x $nr realizations x crops), one node each, 1-3 hours; at most 30 at once"
  fi
  opt="$opt $(area_opt) --inputs --miroc=$nr --sowing=$SOWING"
  local nt; nt=$(set -- $todo; echo $#)
  say "  One task per crop: it simulates every province of the crop, $(( ${PAR_CORES:-100} < CORES ? ${PAR_CORES:-100} : CORES )) runs side by side."
  plan_parallel "final run" 0 1 "$nt" "$(( ${PAR_CORES:-100} < CORES ? ${PAR_CORES:-100} : CORES ))" 06:00:00 "$nt"
  local je="JOB_CPUS=$P_CORES JOB_TIME=$P_TIME JOB_AT_ONCE=$P_AT"
  run "$je bash slurm/submit_final_run.sh $opt $tab --dry-run" || { say "  The dry run failed (message above): nothing submitted."; return; }
  confirm "Submit it" y || return
  run "$je bash slurm/submit_final_run.sh $opt $tab" || return
  if [[ "$DRY" != 1 ]]; then for c in $todo; do t=$(table_for "$c"); echo "${t:-copied}" > "$PKG/runs/.final_$c"; done; fi
  plog "final run" "$todo" "$tab $(area_opt) MIROC6 r1-r$nr" "$LAST_JOBS"
  say "  Input files: $PKG/results_finalrun/inputs/<Crop>/<run_id>/"
  say "  Rasters: $PKG/results_finalrun/rasters_final/<Crop>/   validation: $PKG/results_finalrun/validation/"
  (( nr > 0 )) && say "  MIROC6: $PKG/results_finalrun_miroc/<scenario>/<realization>/<Crop>/  rasters: $PKG/results_finalrun_miroc/rasters/"
  follow "$LAST_JOBS" "the final run, validation and rasters" "" prog_tasks
}

# ---- 4. other scenarios ------------------------------------------------------------------------------------------------------
do_scen() {
  newrecord scenarios
  local c2 nov="" out; for c2 in $CROPS_ALL; do [[ "$(valid_of "$c2")" == "-" ]] && nov="$nov $c2"; done
  [[ -n "$nov" ]] && say "  note: no validation yet for:$nov (menu 3). Scenarios run anyway, but check the validation before using them."
  if [[ -z "${MIROC_SRC:-}" || ! -d "${MIROC_SRC:-/nonexistent}" ]]; then
    say "  ${B}The MIROC6 climate model weather is not found${N} (MIROC_SRC=${MIROC_SRC:-empty}). Every scenario run needs it."
    say "  It is not in git (sent separately, like the W5E5 weather). Copy it to the cluster, then, in your clone:"
    say "    bash tools/setup_cluster.sh --site=<name> --hist=<historical weather folder> --histnat=<hist-nat weather folder> --code-only"
    say "  (each folder: one subfolder per realization with its *.WTH files; or --miroc=<folder holding hist-nat/ and historicalssp245/>)."
    return
  fi
  say "MIROC6 historical and hist-nat are part of the final run (menu 3). These runs change one thing of the final run, on the"
  say "whole grid (all countries, every crop):"
  local kind; kind=$(pick "Which run" 1 "CO2 fixed at 284 ppm" "adaptation: irrigation / nitrogen / both" "sowing date shifted" "automatic sowing (adaptation)")
  case "$kind" in
    CO2*)        kind=submit_co2_sensitivity.sh; out=results_scen_co2_284 ;;
    adaptation:*) local m; m=$(pick "Measure" 3 irr fert both); kind="submit_adaptation.sh --measure=$m"
                 out="results_scen_adapt_$m"; [[ "$m" == irr ]] || out="${out}_L2" ;;
    sowing*)     kind=submit_sowing_shift.sh; out="results_scen_sow_<m10|m20|p10|p20>" ;;
    automatic*)  kind=submit_adapt_autosow.sh; out=results_scen_adapt_autosow ;;
    *) return ;;
  esac
  say "The --verify step simulates one province in a few minutes and prints what DSSAT applied; check it before the full run."
  run "bash slurm/$kind --verify" || { say "  The check failed (message above): nothing submitted."; return; }
  local mc=$(( ${PAR_CORES:-100} < CORES ? ${PAR_CORES:-100} : CORES ))
  plan_parallel "${kind%% *}" 0 1 0 "$mc" 06:00:00 "${PAR_AT_ONCE:-5}"
  local je="JOB_CPUS=$P_CORES JOB_TIME=$P_TIME JOB_AT_ONCE=$P_AT"
  confirm "Submit the full run" n && run "$je bash slurm/$kind" && plog "scenarios" "" "$kind" "$LAST_JOBS"
  say "  Rasters: $PKG/$out/rasters/ (per realization and the ensemble mean)"
}

# ---- 5. status -----------------------------------------------------------------------------------------------------------------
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

# ---- 6. results ----------------------------------------------------------------------------------------------------------------
table() { column -t -s, 2>/dev/null || cat; }
show_smoke() {
  local f="$PKG/results_smoke/SMOKE_RESULT.csv"
  if [[ -f "$f" ]]; then say "${B}Smoke test result${N} ($(date -r "$f" '+%F %H:%M' 2>/dev/null))"; tr -d '"' < "$f" | table
    say "PASS = 99 % of the grid-years within 1 kg/ha of the project's final run."
    grep -q FAIL "$f" && say "A FAIL: see logs/smoke_<Crop>.log and docs/PORTING.md ('If the smoke test fails')."
  else say "No results_smoke/SMOKE_RESULT.csv: the smoke test has not finished (or failed early: newest logs/smoke_test_*.out)."
    local l; l=$(ls -t "$PKG"/logs/smoke_test_*.out 2>/dev/null | head -1); [[ -n "$l" ]] && tail -n 8 "$l"; fi
}
do_results() {
  local what; what=$(pick "Show" 1 "reproduction check (smoke test)" "validation of the final run" "best calibration (step 2)" "progress of a calibration" "log of this package" "where the rasters are")
  case "$what" in
    where*)
      local d n any=""
      while IFS= read -r d; do n=$(ls "$d"/*.tif 2>/dev/null | wc -l | tr -d ' '); [[ "$n" -gt 0 ]] || continue
        any=1; printf '  %5s .tif  %s\n' "$n" "$d"; done < <(find "$PKG" -maxdepth 5 -type d -path '*rasters*' 2>/dev/null | sort)
      [[ -n "$any" ]] || say "  No rasters yet. Step 2 writes <calibration folder>/rasters/<Crop>/, step 3 results_finalrun/rasters_final/<Crop>/"
      [[ -n "$any" ]] || say "  and results_finalrun_miroc/rasters/ (MIROC6),"
      [[ -n "$any" ]] || say "  scenarios <results folder>/rasters/." ;;
    reproduction*) show_smoke ;;
    validation*)
      local v="$PKG/results_finalrun/validation"; [[ -d "$v" ]] || { say "No $v yet: run menu 3 first."; return; }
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
    best*) show_best ;;
    log*) local lf="$PKG/runs/pipeline_log.csv"; [[ -f "$lf" ]] && tail -n 30 "$lf" | table || say "No runs/pipeline_log.csv yet." ;;
    progress*)
      local out c p0; p0=$(calib_of Maize); [[ -z "$p0" ]] && for c in $CROPS_ALL; do p0=$(calib_of "$c"); [[ -n "$p0" ]] && break; done
      out=$(ask "Results folder of the calibration" "${p0%% *}")
      for c in $CROPS_ALL; do
        [[ -d "$PKG/$out/$c" ]] || continue
        local fl nf nl; fl=$(ls "$PKG/$out/$c"/summary_task/summary_task*.csv "$PKG/$out/$c"/summary_task*.csv 2>/dev/null)
        nf=$(printf '%s\n' "$fl" | grep -c . || true); nl=$( [[ -n "$fl" ]] && cat $fl | wc -l || echo 0); local done=$(( nl - nf ))
        printf '  %-12s %6s runs finished of %s   rows still missing: %s\n' "$c" "$done" "$(rows_of "$PKG/calibration_db/${c}_calibration_db.csv")" "$(missing_rows "$out" "$c" "calibration_db/${c}_calibration_db.csv" | cut -c1-60)"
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
  - test first: menu 1 with rows 1:50 tells you the real time of one run on this cluster; then menu 1 with 'all' runs
    the rest (the 50 done are skipped)
  - idle nodes now ($(idle_nodes)) are a hint only; SLURM starts the rest when nodes free up
  - a task killed at its time limit keeps the runs it finished; finished runs are NOT skipped when you submit again,
    so rerun only the missing rows (menu 1 suggests them when the results folder exists)
EOF
}

# ---- main loop -----------------------------------------------------------------------------------------------------------------
load_site || exit 1
[[ "$DRY" == 1 ]] && say "${B}DRY RUN: commands are printed, nothing is run or submitted.${N}"
show_site
now_line() {
  if [[ "${SCHEDULER:-slurm}" != local ]] && command -v squeue >/dev/null; then
    local r; r=$(squeue -u "$USER" -h -o '%j %T %M' 2>/dev/null | grep -E '^dssat|^wrap' | awk '{ c[$1 " " tolower($2)]++; t[$1 " " tolower($2)] = $3 } END { for (k in c) printf "%s%s x%d (%s)", (n++ ? ", " : ""), k, c[k], t[k] }')
    say "  ${B}Running now:${N} ${r:-nothing of this pipeline}"
  fi
  local tmp; tmp=$(mktemp); board > "$tmp"; cat "$tmp"
  # the same board, kept in the package: what has been done here, readable without the menu
  if [[ "$DRY" != 1 ]]; then mkdir -p "$PKG/runs"; { echo "Status of $PKG at $(date '+%F %T')"; sed 's/\x1b\[[0-9;]*m//g; s/\x1b(B//g' "$tmp"; echo; echo "Log of what was run: runs/pipeline_log.csv"; } > "$PKG/runs/STATUS.txt"; fi
  rm -f "$tmp"
}
LAST_JOBS=""
while true; do
  say; now_line
  area_line
  say "${B}DSSAT West Africa: what do you want to do?${N}"
  say "   0) study area and crops: choose your countries and crops"
  say "   1) calibration: rows of each crop's calibration table -> input files -> simulations on your study area (W5E5)"
  say "   2) best calibration: rank the runs on the observed yields, best set per province and per grid, table for step 3"
  say "   3) final run: best sets on every cell of your area -> input files, simulations, validation and rasters for W5E5,"
  say "      MIROC6 historical and MIROC6 hist-nat"
  say "   4) other scenarios: CO2 284 ppm, irrigation / nitrogen, sowing shifted, automatic sowing"
  say "   5) status of my jobs   6) results and log   7) smoke test (reproduction check)   8) check the site file"
  say "   s) setup   h) help   q) quit"
  c=$(ask "Choice" q)
  RECORD=""
  case "$c" in
    0) newrecord study_area; do_area ;; 1) do_calibration ;; 2) do_best ;; 3) do_final ;; 4) do_scen ;; 5) do_status ;; 6) do_results ;;
    7) do_smoke ;; 8) do_check ;; p|P) change_pkg; show_site ;; h|H) do_help ;; s|S) show_site; for c in $CROPS_ALL; do show_db "$c"; done ;; q|Q) exit 0 ;; *) say "?" ;;
  esac
  [[ -n "$RECORD" ]] && say "(record: ${RECORD#$PKG/})"
done
