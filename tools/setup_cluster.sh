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
LIKE=""; SET=(); SITE=""; DATA=""; WEATHER=""; CODE=0; PULL=1; IMAGE="docker://ghcr.io/regenbees/dssat-wa-pipeline:latest"; CONF=()
for a in "$@"; do
  case "$a" in
    --site=*) SITE="${a#--site=}" ;;
    --data-from=*) DATA="${a#--data-from=}" ;;
    --weather=*) WEATHER="${a#--weather=}" ;;
    --code-only) CODE=1 ;;
    --image=*) IMAGE="${a#--image=}" ;;
    --no-pull) PULL=0 ;;
    --like=*) LIKE="${a#--like=}" ;;
    --scratch=*) SET+=("$a") ;;                                 # configure.sh has no option for it: set here
    --pkg-root=*|--container=*|--container-module=*) SET+=("$a"); CONF+=("$a") ;;
    -h|--help) sed -n 8,31p "$0"; exit 0 ;;
    *) CONF+=("$a") ;;                       # handed to tools/configure.sh
  esac
done
say() { printf '\n=== %s\n' "$*"; }
getv() { grep -E "^export $1=" hpc/config.env | tail -1 | sed -E "s/^export $1=//; s/[[:space:]]+#.*$//; s/^\"(.*)\"$/\\1/"; }   # a value of the site file
mods() { type module >/dev/null 2>&1 && return 0
  [[ -f /etc/profile.d/modules.sh ]] && source /etc/profile.d/modules.sh
  [[ -f /usr/share/lmod/lmod/init/bash ]] && source /usr/share/lmod/lmod/init/bash; return 0; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
# ---- questions: run in a terminal, every value not given as an option is asked, with a suggestion found on this cluster ----
ask() { local p="$1" d="${2:-}" v; read -r -p "$p${d:+ [$d]}: " v || exit 1; echo "${v:-$d}"; }
optv() { local a; for a in ${SET[@]+"${SET[@]}"} ${CONF[@]+"${CONF[@]}"}; do [[ "$a" == "$1="* ]] && { echo "${a#*=}"; return 0; }; done; return 1; }
add() { SET+=("$1=$2"); [[ "$1" != --scratch ]] && CONF+=("$1=$2"); return 0; }
if [[ -t 0 && "$CODE" == 0 ]]; then
  say "setup questions: Enter takes the suggestion in [ ]; every answer goes into your own site file hpc/sites/<name>.env"
  if [[ -z "$SITE" ]]; then
    echo "site files here: $(ls hpc/sites/*.env | xargs -n1 basename | sed 's/\.env$//' | grep -v TEMPLATE | tr '\n' ' ')"
    SITE=$(ask "Name of your site file (new name = new file; an existing name changes that file)" "${USER}_test1")
  fi
  if [[ ! -f "hpc/sites/$SITE.env" && -z "$LIKE" ]]; then
    LIKE=$(ask "Copy the cluster settings (account, partition, QOS, modules) of which site file? 'none' = another cluster" pik_hpc2024)
    [[ "$LIKE" == none ]] && LIKE=""
  fi
  base=""; for d in "${SCRATCH:-}" "${WORK:-}" "/p/tmp/$USER" "/scratch/$USER" "/work/$USER" "$HOME"; do
    [[ -n "$d" && -d "$d" && -w "$d" ]] && { base="$d"; break; }; done
  pk=$(optv --pkg-root) || { pk=$(ask "Package folder (a NEW folder on the large fast file system)" "$base/dssat_wa_test1"); add --pkg-root "$pk"; }
  optv --scratch >/dev/null || add --scratch "$(ask "Scratch folder for the DSSAT run folders" "$(dirname "$pk")/dssat_scratch_$(basename "$pk")")"
  optv --container >/dev/null || add --container "$(ask "Container file (pulled there if it is not there yet)" "$pk/containers/dssat_wa.sif")"
  if ! optv --container-module >/dev/null; then
    m=""; if ! command -v apptainer >/dev/null && ! command -v singularity >/dev/null; then
      mods; m=$( { module -t avail apptainer 2>&1 || true; } | grep -E '^apptainer' | tail -1 || true)
      [[ -z "$m" ]] && m=$( { module -t avail singularity 2>&1 || true; } | grep -E '^singularity' | tail -1 || true); fi
    add --container-module "$(ask "Module that provides apptainer (empty if apptainer is already on the PATH)" "$m")"
  fi
  if [[ -z "$LIKE" && ! -f "hpc/sites/$SITE.env" ]]; then   # another cluster: the SLURM values, found with sacctmgr and sinfo
    acc=$(sacctmgr -nP show assoc where user="$USER" format=account 2>/dev/null | sort -u | tr '\n' ' ' || true)
    optv --account >/dev/null || add --account "$(ask "SLURM account (yours: ${acc:-not found})" "${acc%% *}")"
    parts=$(sinfo -h -o %P 2>/dev/null | tr '\n' ' ' || true)
    p=$(optv --partition) || { p=$(ask "Partition (here: ${parts:-not found}; * = default)" "$(tr ' ' '\n' <<< "$parts" | grep '\*' | tr -d '*' | head -1 || true)"); add --partition "$p"; }
    optv --qos >/dev/null || add --qos "$(ask "QOS (empty if the cluster has none; list: sacctmgr show qos format=name,maxwall)" "")"
    optv --cores >/dev/null || add --cores "$(ask "Cores of one compute node" "$(sinfo -h -p "$p" -o %c 2>/dev/null | head -1 || true)")"
  fi
  if [[ -z "$WEATHER" ]]; then
    w0=$( [[ -f "hpc/sites/$SITE.env" ]] && grep -E '^export W5E5_DIR=' "hpc/sites/$SITE.env" | tail -1 | sed -E 's/^export W5E5_DIR=//; s/[[:space:]]+#.*$//; s/"//g' || true)
    [[ -z "$w0" && -n "$LIKE" && -f "hpc/sites/$LIKE.env" ]] && w0=$(grep -E '^export W5E5_DIR=' "hpc/sites/$LIKE.env" | tail -1 | sed -E 's/^export W5E5_DIR=//; s/[[:space:]]+#.*$//; s/"//g' || true)
    while :; do WEATHER=$(ask "Folder with the W5E5 weather files (*.WTH; sent separately, copy them to this cluster first)" "$w0")
      n=$(ls "$WEATHER" 2>/dev/null | grep -c '\.WTH$' || true); [[ "$n" -gt 0 ]] && { echo "  $n weather files found"; break; }
      echo "  no *.WTH files in '$WEATHER'"; done
  fi
  say "your answers"
  printf '  site file    hpc/sites/%s.env%s\n' "$SITE" "${LIKE:+ (cluster settings copied from $LIKE)}"
  for a in ${SET[@]+"${SET[@]}"}; do printf '  %s\n' "${a#--}"; done
  for a in ${CONF[@]+"${CONF[@]}"}; do case "$a" in --pkg-root=*|--container=*|--container-module=*) ;; *) printf '  %s\n' "${a#--}" ;; esac; done
  printf '  weather      %s\n' "$WEATHER"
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
