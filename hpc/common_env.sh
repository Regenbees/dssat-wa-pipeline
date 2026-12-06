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
#                               the module command (software already on the PATH), or with a CONTAINER, it does nothing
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

# ---- runtime: CONTAINER (Apptainer/Singularity .sif, or a Docker image) and SCHEDULER (slurm, or local = this machine) ----------
# With a container, R and DSSAT come from the image: the wrappers in container_bin/ (first on the PATH) run every Rscript of the
# pipeline inside it, with the pipeline folders mounted at their own paths. Modules for R, GDAL ... and DSSAT are then not needed.
# With SCHEDULER=local, local_slurm/ (first on the PATH) stands in for sbatch, squeue, sacct, sinfo, srun and scancel: every job
# runs at once on this machine's cores (LOCAL_CORES), so the same submit scripts work on a workstation or a cloud machine.
_cenv_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export CONTAINER="${CONTAINER:-}" CONTAINER_RUNTIME="${CONTAINER_RUNTIME:-apptainer}" SCHEDULER="${SCHEDULER:-slurm}"
if [[ -n "$CONTAINER" ]]; then
  export DSSAT_EXE=/opt/dssat/dscsm048 R_BIN=Rscript
  _b=""; for _d in "$PKG_ROOT" "$WORK_BASE" "$SCRATCH_DIR" "$PROJECT_DIR" "${MIROC_SRC:-}" "${MIROC_HIST_DIR:-}" "${MIROC_HISTNAT_DIR:-}" "${W5E5_DIR:-}" "${CONTAINER_EXTRA_BINDS:-}"; do
    if [[ -n "$_d" && -d "$_d" && ",$_b," != *",$_d,"* ]]; then _b="${_b:+$_b,}$_d"; fi; done
  export CONTAINER_BINDS="$_b" APPTAINER_BINDPATH="$_b" SINGULARITY_BINDPATH="$_b"
  chmod +x "$_cenv_dir/container_bin/"* 2>/dev/null; case ":$PATH:" in *":$_cenv_dir/container_bin:"*) ;; *) export PATH="$_cenv_dir/container_bin:$PATH" ;; esac
  unset _b _d
fi
if [[ "$SCHEDULER" == local ]]; then
  chmod +x "$_cenv_dir/local_slurm/"* 2>/dev/null; case ":$PATH:" in *":$_cenv_dir/local_slurm:"*) ;; *) export PATH="$_cenv_dir/local_slurm:$PATH" ;; esac
fi
unset _cenv_dir

load_modules() {
  [[ -n "${CONTAINER:-}" ]] && return 0          # with a container, R, GDAL ... and DSSAT come from the image, not from modules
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

# the container runtime itself may be a module (module load apptainer): load it here, also inside batch jobs
if [[ -n "${CONTAINER:-}" && -n "${CONTAINER_MODULE:-}" ]] && ! command -v "${CONTAINER_RUNTIME:-apptainer}" >/dev/null 2>&1; then
  if ! type module >/dev/null 2>&1; then
    [[ -f /etc/profile.d/modules.sh ]] && source /etc/profile.d/modules.sh
    [[ -f /usr/share/lmod/lmod/init/bash ]] && source /usr/share/lmod/lmod/init/bash
  fi
  type module >/dev/null 2>&1 && module load "$CONTAINER_MODULE"
  # module load may have put other folders first: the container wrappers must stay in front
  _cb="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/container_bin"; export PATH="$_cb:${PATH//$_cb:/}"; unset _cb
fi
