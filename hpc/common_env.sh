#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-12-02
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/common_env.sh
# =============================================================================
# SHARED PART OF THE CLUSTER SETTINGS. Sourced at the end of slurm/config.env (the site file); never edited per cluster.
# It fills the folders a site file leaves empty, makes the SLURM quality of service optional, and gives every script
# two helpers so that no script depends on one cluster:
#   load_modules <module> ...   loads the named environment modules; empty names are skipped, and on a cluster without
#                               the module command (software already on the PATH) it does nothing
#   set_group [-R] <path> ...   gives files to the sharing group SHARE_GROUP (and group read/write); nothing if it is empty

: "${PKG_ROOT:?PKG_ROOT is not set: copy hpc/sites/TEMPLATE.env to slurm/config.env and fill it in}"
export WORK_BASE="${WORK_BASE:-$(dirname "$PKG_ROOT")}"            # base for the large working folders (weather links, exports)
export SCRATCH_DIR="${SCRATCH_DIR:-$WORK_BASE/dssat_scratch}"      # temporary DSSAT run folders
export PROJECT_DIR="${PROJECT_DIR:-$WORK_BASE}"                    # persistent storage for packages and zips
export MIROC_OUT="${MIROC_OUT:-$WORK_BASE/miroc_weather}"          # renamed MIROC6 weather (links)
export CLEAN_OUT="${CLEAN_OUT:-$WORK_BASE/miroc_weather_clean}"    # cleaned MIROC6 weather used by the scenario runs
export R_BIN="${R_BIN:-Rscript}"
export R_LIBS_USER="${R_LIBS_USER:-$HOME/R/library}"

# SLURM reads these as defaults for every sbatch call (a command-line option or #SBATCH line still wins). An empty value
# means "not used on this cluster": the variable is removed so that sbatch does not receive an empty option.
for _v in ACCOUNT PARTITION QOS; do
  _src="HPC_$_v"; if [[ -n "${!_src:-}" ]]; then export "SBATCH_$_v=${!_src}"; else unset "SBATCH_$_v"; fi
done
unset _v _src

load_modules() {
  local m=(); for x in "$@"; do [[ -n "$x" ]] && m+=("$x"); done
  [[ ${#m[@]} -eq 0 ]] && return 0
  if ! type module >/dev/null 2>&1; then
    [[ -f /etc/profile.d/modules.sh ]] && source /etc/profile.d/modules.sh
    [[ -f /usr/share/lmod/lmod/init/bash ]] && source /usr/share/lmod/lmod/init/bash
  fi
  if type module >/dev/null 2>&1; then module load "${m[@]}"
  else echo "note: no module command on this machine; expecting ${m[*]} on the PATH" >&2; fi
}
set_group() {
  [[ -n "${SHARE_GROUP:-}" ]] || return 0
  local r=(); [[ "${1:-}" == "-R" ]] && { r=(-R); shift; }
  chgrp "${r[@]}" "$SHARE_GROUP" "$@" 2>/dev/null; chmod "${r[@]}" g+rwX "$@" 2>/dev/null; return 0
}
export -f load_modules set_group
