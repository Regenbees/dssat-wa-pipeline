#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-12-04
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : tools/setup_cluster.sh
# =============================================================================
# SET UP A PACKAGE DIRECTLY ON THE CLUSTER, from a git clone: no laptop needed. Run it on a login node, from the root of the
# clone. It (1) chooses or writes the site file, (2) pulls the container if it is not there yet, (3) builds the package in
# PKG_ROOT (code, calibration databases, observations and input data from the clone; the W5E5 weather from the folder
# you give: it is not in git, it is sent separately), and (4) checks the site.
#
#   git clone https://github.com/Regenbees/dssat-wa-pipeline.git && cd dssat-wa-pipeline
#   bash tools/setup_cluster.sh                                  in a terminal: every value is asked
#   bash tools/setup_cluster.sh --site=<name> --weather=<folder> [site options of tools/configure.sh for a new site]
#   bash tools/setup_cluster.sh --site=<name> --code-only     later: git pull, then refresh only the code of the package
#
#   --site=NAME       an existing hpc/sites/NAME.env, or a new one written from TEMPLATE.env with the options below
#                     (--pkg-root= --account= --partition= --qos= --cores= --container= --container-module= ...,
#                     see tools/configure.sh); edit hpc/sites/NAME.env afterwards for anything else and run again
#   --like=OTHER      a new site file NAME is a copy of hpc/sites/OTHER.env (e.g. pik_hpc2024: same account, partition,
#                     modules) with only the values below changed:
#   --pkg-root=DIR --scratch=DIR --container=FILE --container-module=MOD   (with --like; without it they go to configure.sh)
#   --weather=DIR     the folder of the W5E5 weather files (*.WTH) on this cluster (copy them there first); written
#                     to the site file as W5E5_DIR, and linked into the package as inputs/weather/W5E5
#   --hist=DIR        optional, only for the climate scenarios: the MIROC6 historical weather on this cluster (one
#                     subfolder per realization with its *.WTH files; sent separately, not in git): MIROC_HIST_DIR
#   --histnat=DIR     the same for the MIROC6 hist-nat weather: MIROC_HISTNAT_DIR. Both are linked into
#                     <package>/inputs/weather/MIROC6/{historicalssp245,hist-nat}, which becomes MIROC_SRC
#   --miroc=DIR       instead of the two: one folder that holds hist-nat/ and historicalssp245/ (MIROC_SRC itself)
#   --data-from=DIR   optional: take the input data from this folder (laid out like a package: inputs/, shp/,
#                     calibration_db/<Crop>_final_run_db.csv) instead of from the clone
#   --code-only       the package exists: refresh R/, scripts/, slurm/, config/, tests/ and the site file only
#   --image=URI       the image to pull (default docker://ghcr.io/regenbees/dssat-wa-pipeline:latest)
#   --no-pull         do not pull the container (use the CONTAINER of the site file as it is)
#
# A package that already holds results is never rebuilt over (the builder refuses; use --code-only or a new PKG_ROOT).
set -euo pipefail
cd "$(dirname "$0")/.."
REPO="$(pwd)"
LIKE=""; SET=(); SITE=""; DATA=""; WEATHER=""; MIROC=""; HIST=""; HISTNAT=""; CODE=0; PULL=1; IMAGE="docker://ghcr.io/regenbees/dssat-wa-pipeline:latest"; CONF=()
for a in "$@"; do
  case "$a" in
    --site=*) SITE="${a#--site=}" ;;
    --data-from=*) DATA="${a#--data-from=}" ;;
    --weather=*) WEATHER="${a#--weather=}" ;;
    --miroc=*) MIROC="${a#--miroc=}" ;;
    --hist=*) HIST="${a#--hist=}" ;;
    --histnat=*) HISTNAT="${a#--histnat=}" ;;
    --code-only) CODE=1 ;;
    --image=*) IMAGE="${a#--image=}" ;;
    --no-pull) PULL=0 ;;
    --like=*) LIKE="${a#--like=}" ;;
    --scratch=*) SET+=("$a") ;;                                 # configure.sh has no option for it: set here
    --pkg-root=*|--container=*|--container-module=*) SET+=("$a"); CONF+=("$a") ;;
    -h|--help) sed -n 8,37p "$0"; exit 0 ;;
    *) CONF+=("$a") ;;                       # handed to tools/configure.sh
  esac
done
say() { printf '\n=== %s\n' "$*"; }
getv() { grep -E "^export $1=" hpc/config.env | tail -1 | sed -E "s/^export $1=//; s/[[:space:]]+#.*$//; s/^\"(.*)\"$/\\1/" \
  | sed -E "s#\\\$\\{?USER\\}?#$USER#g; s#\\\$\\{?HOME\\}?#$HOME#g"; }   # a value of the site file ($USER, $HOME read as the shell would)
mods() { type module >/dev/null 2>&1 && return 0
  [[ -f /etc/profile.d/modules.sh ]] && source /etc/profile.d/modules.sh
  [[ -f /usr/share/lmod/lmod/init/bash ]] && source /usr/share/lmod/lmod/init/bash; return 0; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
# ---- questions: run in a terminal, every value not given as an option is asked, with a suggestion found on this cluster ----
ask() { local p="$1" d="${2:-}" v; read -r -p "$p${d:+ [$d]}: " v || exit 1; echo "${v:-$d}"; }
need() { local v; while :; do v=$(ask "$1 (required)" "${2:-}"); [[ -n "$v" ]] && { echo "$v"; return; }; echo "  this value is required" >&2; done; }
optv() { local a; for a in ${SET[@]+"${SET[@]}"} ${CONF[@]+"${CONF[@]}"}; do [[ "$a" == "$1="* ]] && { echo "${a#*=}"; return 0; }; done; return 1; }
add() { SET+=("$1=$2"); [[ "$1" != --scratch ]] && CONF+=("$1=$2"); return 0; }
info() { local l; echo; for l in "$@"; do echo "  $l"; done; }
nreal() { local n=0 d; for d in "$1"/*/; do ls "$d" 2>/dev/null | grep -q '\.WTH$' && n=$((n + 1)); done; echo "$n"; }   # realization folders with weather
sitev() { local f; for f in "hpc/sites/$SITE.env" ${LIKE:+"hpc/sites/$LIKE.env"}; do [[ -f "$f" ]] && grep -E "^export $1=" "$f" | tail -1 \
  | sed -E "s/^export $1=//; s/[[:space:]]+#.*$//; s/\"//g; s#\\\$\\{?USER\\}?#$USER#g"; done | grep . | head -1 || true; }   # a value of your site file or the copied one   # the explanation shown above a question
sites() { ls hpc/sites/*.env 2>/dev/null | xargs -n1 basename | sed 's/\.env$//' | grep -v '^TEMPLATE$' | tr '\n' ' '; }
if [[ ( -t 0 || -n "${SETUP_ASK:-}" ) && "$CODE" == 0 ]]; then   # SETUP_ASK=1: answers from a pipe (tests)
  say "setup questions (Enter takes the suggestion in [ ])"
  info "All your answers are written to ONE text file, your site file hpc/sites/<name>.env, here in this clone on the" \
       "cluster (nothing is needed on your own computer). It holds every setting of your cluster and your folders; the" \
       "package keeps a copy as slurm/config.env. At the end it is shown, and you can open it in an editor to change any value."
  if [[ -z "$SITE" ]]; then
    info "Site file name: any short name for your setup, e.g. <cluster>_<your name>. A name that exists already" \
         "(here: $(sites)) changes that file."
    while :; do SITE=$(ask "Name of your site file (required; letters, digits, _ or -)" "")
      [[ "$SITE" =~ ^[A-Za-z0-9_-]+$ && "$SITE" != TEMPLATE ]] && break; echo "  give a name such as mycluster_test1"; done
  fi
  if [[ ! -f "hpc/sites/$SITE.env" && -z "$LIKE" ]]; then
    info "Cluster settings: the SLURM account, partition, QOS, cores per node and software modules. If a site file of" \
         "YOUR cluster exists already (here: $(sites)), its settings are copied and only your folders are changed." \
         "Type 'none' if your cluster has no site file yet: you are then asked for the SLURM values."
    while :; do LIKE=$(ask "Copy the cluster settings of which site file ('none' = my cluster has none)" "$(sites | awk '{print $1}')")
      [[ "$LIKE" == none || -f "hpc/sites/$LIKE.env" ]] && break
      echo "  hpc/sites/$LIKE.env does not exist; choose one of: $(sites), or none"; done
    [[ "$LIKE" == none ]] && LIKE=""
  fi
  base=""; for d in "${SCRATCH:-}" "${WORK:-}" "/p/tmp/$USER" "/scratch/$USER" "/work/$USER" "$HOME"; do
    [[ -n "$d" && -d "$d" && -w "$d" ]] && { base="$d"; break; }; done
  if ! pk=$(optv --pkg-root); then
    info "Package folder: your working copy of the pipeline. It holds the code, inputs and calibration databases, and" \
         "every result, log and record of the menu (it grows to tens of GB). Give a NEW folder on the cluster's large" \
         "file system (not your small home folder); it is created."
    n=1; while [[ -e "$base/dssat_wa_test$n" ]]; do n=$((n + 1)); done        # suggest a folder that does not exist yet
    while :; do pk=$(need "Package folder" "$base/dssat_wa_test$n")
      ls -d "$pk"/results_* "$pk"/results/* "$pk"/runs/* >/dev/null 2>&1 || break
      echo "  $pk is a package in use (it holds results or menu records): give a NEW folder" \
           "(or refresh its code: bash tools/setup_cluster.sh --site=<name> --code-only)"; done
    add --pkg-root "$pk"
  fi
  if ! optv --scratch >/dev/null; then
    info "Scratch folder: where DSSAT runs each simulation, in temporary folders of many small files that are deleted" \
         "after each task. Use a fast file system with room for many files; it is created."
    add --scratch "$(need "Scratch folder" "$(dirname "$pk")/dssat_scratch_$(basename "$pk")")"
  fi
  if ! optv --container >/dev/null; then
    info "Container file: one file (about 610 MB) holding R, DSSAT and every R package the pipeline uses, so the" \
         "cluster needs no R of its own. It is downloaded to this place if it is not there yet."
    add --container "$(need "Container file" "$pk/containers/dssat_wa.sif")"
  fi
  if ! optv --container-module >/dev/null; then
    m=""; if ! command -v apptainer >/dev/null && ! command -v singularity >/dev/null; then
      mods; m=$( { module -t avail apptainer 2>&1 || true; } | grep -E '^apptainer' | tail -1 || true)
      [[ -z "$m" ]] && m=$( { module -t avail singularity 2>&1 || true; } | grep -E '^singularity' | tail -1 || true); fi
    info "Apptainer module: apptainer is the program that runs the container. On most clusters it is loaded with" \
         "'module load <name>' (see: module avail apptainer). Leave it empty if the command apptainer already works."
    add --container-module "$(ask "Module that provides apptainer" "$m")"
  fi
  if [[ -z "$LIKE" && ! -f "hpc/sites/$SITE.env" ]]; then   # another cluster: the SLURM values, found with sacctmgr and sinfo
    info "SLURM values of your cluster: the account your jobs are charged to, the partition (queue) of CPU nodes," \
         "the QOS (time limit class, if any) and the cores of one node. Suggestions come from sacctmgr and sinfo."
    acc=$(sacctmgr -nP show assoc where user="$USER" format=account 2>/dev/null | sort -u | tr '\n' ' ' || true)
    optv --account >/dev/null || add --account "$(ask "SLURM account (yours: ${acc:-not found}; required if your cluster uses accounts)" "${acc%% *}")"
    parts=$(sinfo -h -o %P 2>/dev/null | tr '\n' ' ' || true)
    p=$(optv --partition) || { p=$(ask "Partition (here: ${parts:-not found}; * = default)" "$(tr ' ' '\n' <<< "$parts" | grep '\*' | tr -d '*' | head -1 || true)"); add --partition "$p"; }
    qa=$(sacctmgr -nP show assoc where user="$USER" account="$(optv --account || true)" format=qos 2>/dev/null | tr ',' '\n' | grep . | sort -u | tr '\n' ' ' || true)
    q0=""; for q in short normal standard; do grep -qw "$q" <<< "$qa" && { q0=$q; break; }; done
    optv --qos >/dev/null || add --qos "$(ask "QOS (time limit class; yours: ${qa:-none found}; required if your cluster uses QOS, empty if not)" "$q0")"
    optv --cores >/dev/null || add --cores "$(need "Cores of one compute node" "$(sinfo -h -p "$p" -o %c 2>/dev/null | head -1 || true)")"
  fi
  if [[ -z "$WEATHER" ]]; then
    w0=$( [[ -f "hpc/sites/$SITE.env" ]] && grep -E '^export W5E5_DIR=' "hpc/sites/$SITE.env" | tail -1 | sed -E 's/^export W5E5_DIR=//; s/[[:space:]]+#.*$//; s/"//g' || true)
    info "Weather folder: the daily W5E5 weather, one .WTH file per grid cell (2,359 files, 1.3 GB). It is not in git;" \
         "it is sent to you separately. Copy it to a folder on this cluster and give that folder here: the package" \
         "links to it, nothing is copied."
    while :; do WEATHER=$(ask "Folder with the W5E5 weather files (*.WTH; required)" "$w0")
      n=$(ls "$WEATHER" 2>/dev/null | grep -c '\.WTH$' || true); [[ "$n" -gt 0 ]] && { echo "  $n weather files found"; break; }
      echo "  no *.WTH files in '$WEATHER'"; done
  fi
  if [[ -z "$MIROC$HIST$HISTNAT" ]]; then
    m0=$(sitev MIROC_SRC); h0=$(sitev MIROC_HIST_DIR); n0=$(sitev MIROC_HISTNAT_DIR)
    [[ -z "$h0" && -n "$m0" ]] && h0="$m0/historicalssp245"; [[ -z "$n0" && -n "$m0" ]] && n0="$m0/hist-nat"
    [[ -d "$h0" ]] || h0=""; [[ -d "$n0" ]] || n0=""
    info "MIROC6 climate model weather (optional, only for the climate scenarios of menu 5): two sets, each with one" \
         "subfolder per realization (e.g. r1i1p1f1/) holding its *.WTH files:" \
         "  historical = the climate as it was (MIROC6 historical, extended with SSP2-4.5)" \
         "  hist-nat   = the same years without human influence on the climate" \
         "Like W5E5 they are not in git and are sent separately. Leave both empty if you do not run scenarios now;" \
         "add them later with --hist=<folder> --histnat=<folder> --code-only. A folder that holds both (subfolders" \
         "hist-nat/ and historicalssp245/) may be given at the first question."
    while :; do HIST=$(ask "Historical weather folder (optional)" "$h0")
      if [[ -z "$HIST" ]]; then break; fi
      if [[ -d "$HIST/hist-nat" && -d "$HIST/historicalssp245" ]]; then MIROC="$HIST"; HISTNAT="$HIST/hist-nat"; HIST="$HIST/historicalssp245"
        echo "  this folder holds both: historical $(nreal "$HIST") and hist-nat $(nreal "$HISTNAT") realizations"; break; fi
      n=$(nreal "$HIST"); [[ "$n" -gt 0 ]] && { echo "  $n realizations found"; break; }
      echo "  no realization folders with *.WTH files in '$HIST'"; done
    if [[ -n "$HIST" && -z "$HISTNAT" ]]; then
      while :; do HISTNAT=$(need "Hist-nat weather folder" "$n0")
        n=$(nreal "$HISTNAT"); [[ "$n" -gt 0 ]] && { echo "  $n realizations found"; break; }
        echo "  no realization folders with *.WTH files in '$HISTNAT'"; done
    fi
  fi
  say "your answers"
  printf '  site file    hpc/sites/%s.env%s\n' "$SITE" "${LIKE:+ (cluster settings copied from $LIKE)}"
  for a in ${SET[@]+"${SET[@]}"}; do printf '  %s\n' "${a#--}"; done
  for a in ${CONF[@]+"${CONF[@]}"}; do case "$a" in --pkg-root=*|--container=*|--container-module=*) ;; *) printf '  %s\n' "${a#--}" ;; esac; done
  printf '  weather      %s\n' "$WEATHER"
  printf '  historical   %s\n' "${HIST:-(none: no climate scenarios)}"
  printf '  hist-nat     %s\n' "${HISTNAT:-(none: no climate scenarios)}"
  [[ -n "$DATA" ]] && printf '  data from    %s\n' "$DATA"
  [[ "$(ask "Go ahead (y/n)" y)" == y* ]] || { echo "nothing done"; exit 0; }
fi
[[ -n "$SITE" ]] || die "give --site=<name> (bash tools/configure.sh --list shows the site files), or run without options in a terminal to be asked"

say "1/4 site file: $SITE"
setv() { local k="$1" v="$2" f="hpc/sites/$SITE.env"   # set one value of the site file (replace the line, or add it)
  if grep -qE "^export $k=" "$f"; then sed -i.bak -E "s#^export $k=.*#export $k=$v#" "$f" && rm -f "$f.bak"; else echo "export $k=$v" >> "$f"; fi; }
if [[ -n "$LIKE" ]]; then
  [[ -f "hpc/sites/$LIKE.env" ]] || die "hpc/sites/$LIKE.env not found (bash tools/configure.sh --list)"
  if [[ -f "hpc/sites/$SITE.env" ]]; then echo "hpc/sites/$SITE.env exists: --like ignored, the values below are set in it"
  else cp "hpc/sites/$LIKE.env" "hpc/sites/$SITE.env"; echo "hpc/sites/$SITE.env written from $LIKE.env"; fi
  for a in ${SET[@]+"${SET[@]}"}; do
    case "$a" in --pkg-root=*) setv PKG_ROOT "${a#*=}" ;; --scratch=*) setv SCRATCH_DIR "${a#*=}" ;;
                 --container=*) setv CONTAINER "${a#*=}" ;; --container-module=*) setv CONTAINER_MODULE "${a#*=}" ;; esac
  done
  [[ -n "$WEATHER" ]] && setv W5E5_DIR "$WEATHER"
  bash tools/configure.sh --site="$SITE"
else
  bash tools/configure.sh --site="$SITE" ${CONF[@]+"${CONF[@]}"}
  for a in ${SET[@]+"${SET[@]}"}; do [[ "$a" == --scratch=* ]] && setv SCRATCH_DIR "${a#*=}"; done
  [[ -n "$WEATHER" ]] && setv W5E5_DIR "$WEATHER"
  bash tools/configure.sh --site="$SITE" >/dev/null
fi
# MIROC6: a parent folder with both scenarios is MIROC_SRC itself; two folders are linked into one, which becomes MIROC_SRC
if [[ -n "$MIROC" && -z "$HIST" ]]; then HIST="$MIROC/historicalssp245"; HISTNAT="$MIROC/hist-nat"; fi
if [[ -n "$HIST$HISTNAT" ]]; then
  [[ -n "$HIST" && -n "$HISTNAT" ]] || die "give both the historical and the hist-nat weather folder (--hist= --histnat=)"
  for d in "$HIST" "$HISTNAT"; do [[ "$(nreal "$d")" -gt 0 ]] || die "no realization folders with *.WTH files in $d"; done
  setv MIROC_HIST_DIR "$HIST"; setv MIROC_HISTNAT_DIR "$HISTNAT"
  if [[ -n "$MIROC" ]]; then setv MIROC_SRC "$MIROC"
  else
    ms="$(getv PKG_ROOT)/inputs/weather/MIROC6"; mkdir -p "$ms"
    ln -sfn "$HIST" "$ms/historicalssp245"; ln -sfn "$HISTNAT" "$ms/hist-nat"; setv MIROC_SRC "$ms"
    echo "MIROC6 weather linked: $ms/historicalssp245 -> $HIST, $ms/hist-nat -> $HISTNAT"
  fi
  bash tools/configure.sh --site="$SITE" >/dev/null
fi
if ! grep -qE '^export WORK_BASE=[^[:space:]#]' "hpc/sites/$SITE.env"; then   # scenario weather links and cleaned weather go here
  setv WORK_BASE "$(getv PKG_ROOT)/work"; bash tools/configure.sh --site="$SITE" >/dev/null; fi
say "your site file hpc/sites/$SITE.env (here on the cluster; the package gets a copy as slurm/config.env)"
grep -E '^export ' "hpc/sites/$SITE.env" | sed -E 's/^export //; s/[[:space:]]+#.*$//; s/^/  /'
echo "  To change a value later: open the file in any editor, e.g.  vi hpc/sites/$SITE.env  (or nano), save, and run"
echo "  bash tools/setup_cluster.sh --site=$SITE  again (or --code-only once the package exists). TEMPLATE.env explains each value."
# ---- does SLURM accept a job with this account, partition and QOS? (sbatch --test-only: nothing is submitted) ----
slurm_test() { local a=() v; command -v sbatch >/dev/null && [[ "$(getv SCHEDULER)" != local ]] || return 0
  v=$(getv HPC_ACCOUNT); [[ -n "$v" ]] && a+=(--account="$v"); v=$(getv HPC_PARTITION); [[ -n "$v" ]] && a+=(--partition="$v")
  v=$(getv HPC_QOS); [[ -n "$v" ]] && a+=(--qos="$v"); v=$(getv HPC_TIME); a+=(--time="${v:-01:00:00}")
  SLURM_ERR=$(sbatch --test-only ${a[@]+"${a[@]}"} --nodes=1 --ntasks=1 --wrap=true 2>&1); }
if [[ "$CODE" == 0 ]]; then
  say "SLURM test: account $(getv HPC_ACCOUNT | grep . || echo '(none)'), partition $(getv HPC_PARTITION | grep . || echo '(default)'), QOS $(getv HPC_QOS | grep . || echo '(none)'), time $(getv HPC_TIME)"
  while ! slurm_test; do
    echo "  SLURM refuses a job with these values: $(tr '\n' ' ' <<< "$SLURM_ERR")"
    [[ -t 0 || -n "${SETUP_ASK:-}" ]] || die "correct HPC_ACCOUNT / HPC_PARTITION / HPC_QOS / HPC_TIME in hpc/sites/$SITE.env and run again"
    acc=$(sacctmgr -nP show assoc where user="$USER" format=account 2>/dev/null | sort -u | tr '\n' ' ' || true)
    v=$(ask "SLURM account (yours: ${acc:-not found})" "$(getv HPC_ACCOUNT)"); setv HPC_ACCOUNT "$v"
    v=$(ask "Partition (here: $(sinfo -h -o %P 2>/dev/null | tr '\n' ' '))" "$(getv HPC_PARTITION)"); setv HPC_PARTITION "$v"
    qa=$(sacctmgr -nP show assoc where user="$USER" account="$(getv HPC_ACCOUNT)" format=qos 2>/dev/null | tr ',' '\n' | grep . | sort -u | tr '\n' ' ' || true)
    v=$(ask "QOS (yours: ${qa:-none found}; limits: sacctmgr show qos format=name,maxwall)" "$(getv HPC_QOS)"); setv HPC_QOS "$v"
    v=$(ask "Wall time of the long tasks (at most the limit of the QOS)" "$(getv HPC_TIME)"); setv HPC_TIME "$v"
    bash tools/configure.sh --site="$SITE" >/dev/null
  done
  echo "  OK: SLURM accepts a job with these values (tested with sbatch --test-only; nothing was submitted)"
fi
if [[ ( -t 0 || -n "${SETUP_ASK:-}" ) && "$CODE" == 0 ]] && [[ "$(ask "Open it in an editor now to change a value (y/n)" n)" == y* ]]; then
  "${EDITOR:-vi}" "hpc/sites/$SITE.env"; bash tools/configure.sh --site="$SITE" >/dev/null; echo "  site file saved"
fi
# read only the values needed here (sourcing the site file would put the container wrappers first on the PATH)
PKG_ROOT=$(getv PKG_ROOT); CONTAINER=$(getv CONTAINER); CONTAINER_MODULE=$(getv CONTAINER_MODULE)
CONTAINER_RUNTIME=$(getv CONTAINER_RUNTIME); R_MODULE=$(getv R_MODULE); WEATHER=$(getv W5E5_DIR)
[[ -n "${PKG_ROOT:-}" ]] || die "PKG_ROOT is empty in hpc/sites/$SITE.env"
echo "PKG_ROOT=$PKG_ROOT  SCRATCH_DIR=$(getv SCRATCH_DIR)  CONTAINER=${CONTAINER:-(none)}"
if [[ "$CODE" == 0 ]]; then
  if [[ -n "$DATA" ]]; then
    [[ -d "$DATA/inputs" ]] || die "$DATA/inputs not found: --data-from must be a folder laid out like a package"
    DATA="$(cd "$DATA" && pwd)"
  else
    [[ -d inputs/soil ]] || die "this clone has no inputs/: give --data-from=<folder with inputs/>"
  fi
  [[ -n "$WEATHER" ]] || die "give --weather=<folder of the W5E5 *.WTH files on this cluster> (it is not in git)"
  n=$(ls "$WEATHER" 2>/dev/null | grep -c '\.WTH$' || true)
  [[ "$n" -gt 0 ]] || die "no *.WTH files in $WEATHER (W5E5_DIR): copy the weather files there first"
  echo "weather: $n files in $WEATHER"
else
  [[ -f "$PKG_ROOT/slurm/config.env" ]] || die "--code-only: $PKG_ROOT is not a package yet (build it first with --data-from)"
fi

say "2/4 container"
RT="${CONTAINER_RUNTIME:-apptainer}"
if [[ -n "${CONTAINER:-}" && ( "$RT" == apptainer || "$RT" == singularity ) ]]; then
  if [[ -n "${CONTAINER_MODULE:-}" ]] && ! command -v "$RT" >/dev/null; then
    mods; module load "$CONTAINER_MODULE" 2>/dev/null || true
  fi
  command -v "$RT" >/dev/null || die "$RT not found: set CONTAINER_MODULE in hpc/sites/$SITE.env (module avail apptainer)"
  if [[ -f "$CONTAINER" ]]; then echo "found $CONTAINER ($(du -h "$CONTAINER" | cut -f1))"
  elif [[ "$PULL" == 1 ]]; then
    mkdir -p "$(dirname "$CONTAINER")"
    echo "pulling $IMAGE -> $CONTAINER (about 610 MB; a private image needs '$RT registry login -u <github user> docker://ghcr.io' first)"
    "$RT" pull "$CONTAINER" "$IMAGE"
  else die "$CONTAINER not found (and --no-pull)"; fi
  "$RT" exec "$CONTAINER" cat /opt/dssat/BUILD_INFO.txt 2>/dev/null | head -4 || true
else echo "no container in the site file: R and DSSAT come from modules (docs/PORTING.md, steps 5 and 6)"; fi

say "3/4 package in $PKG_ROOT"
mkdir -p "$PKG_ROOT"
ARGS=("$PKG_ROOT"); [[ "$CODE" == 1 ]] && ARGS+=(--code-only); [[ "$CODE" == 0 && -n "$DATA" ]] && ARGS+=("--data-from=$DATA")
if command -v Rscript >/dev/null; then Rscript scripts/42_build_hpc_package.R "${ARGS[@]}"
elif [[ -n "${CONTAINER:-}" && -f "${CONTAINER:-}" ]]; then
  B="$REPO,$(dirname "$PKG_ROOT")"; [[ -n "$DATA" ]] && B="$B,$DATA"; [[ -d "${WEATHER:-}" ]] && B="$B,$WEATHER"
  "$RT" exec -B "$B" "$CONTAINER" Rscript scripts/42_build_hpc_package.R "${ARGS[@]}"
else
  [[ -n "${R_MODULE:-}" ]] && { mods; module load "$R_MODULE"; }
  command -v Rscript >/dev/null || die "no Rscript: set CONTAINER or R_MODULE in hpc/sites/$SITE.env"
  Rscript scripts/42_build_hpc_package.R "${ARGS[@]}"
fi
echo "$(date '+%F %T') built from $(git rev-parse --short HEAD 2>/dev/null || echo '?') ($( [[ "$CODE" == 1 ]] && echo code only || echo "data from ${DATA:-the clone}, weather $WEATHER"))" >> "$PKG_ROOT/BUILT_FROM.txt"

say "4/4 check of the site"
( cd "$PKG_ROOT" && bash slurm/check_site.sh ) || echo "fix the FAIL lines in hpc/sites/$SITE.env, then run this again"

say "done. Next:  cd $PKG_ROOT && bash slurm/menu.sh"
