#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-12-02
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/check_site.sh
# =============================================================================
# CHECK THE SITE FILE OF A CLUSTER (slurm/config.env) BEFORE ANY JOB: every value is tested on the cluster itself. Reads only.
#   bash slurm/check_site.sh
# Each line is OK, WARN (works, but check) or FAIL (fix it in slurm/config.env first). Exit code 1 if anything FAILs.
set -uo pipefail
cd "$(dirname "$0")/.."
nf=0; nw=0
ok()   { printf "  [ OK ] %s\n" "$*"; }
warn() { printf "  [WARN] %s\n" "$*"; nw=$((nw + 1)); }
fail() { printf "  [FAIL] %s\n" "$*"; nf=$((nf + 1)); }
[[ -f slurm/config.env ]] || { echo "slurm/config.env missing: copy hpc/sites/TEMPLATE.env (or your site file) to slurm/config.env"; exit 1; }
source slurm/config.env || { echo "slurm/config.env could not be read"; exit 1; }
echo "SITE CHECK $(date '+%F %T') on $(hostname) for $USER, package $PKG_ROOT"

echo "SCHEDULER: $SCHEDULER${CONTAINER:+ | CONTAINER: $CONTAINER ($CONTAINER_RUNTIME)}"
if [[ "$SCHEDULER" == local ]]; then ok "local scheduler: jobs run on this machine, ${LOCAL_CORES:-$(nproc 2>/dev/null || sysctl -n hw.ncpu)} cores ($(command -v sbatch))"; else
command -v sbatch >/dev/null && ok "sbatch found ($(sbatch --version 2>/dev/null))" || fail "sbatch not found: this pipeline needs SLURM"
if [[ -n "${HPC_ACCOUNT:-}" ]]; then
  if command -v sacctmgr >/dev/null; then sacctmgr -nP show assoc where user="$USER" format=account 2>/dev/null | grep -qx "$HPC_ACCOUNT" \
    && ok "account $HPC_ACCOUNT is yours" || fail "account $HPC_ACCOUNT is not among yours: $(sacctmgr -nP show assoc where user=$USER format=account 2>/dev/null | sort -u | tr '\n' ' ')"
  else warn "sacctmgr not available: account $HPC_ACCOUNT not checked"; fi
else ok "no account set (sbatch gets none)"; fi
if [[ -n "${HPC_PARTITION:-}" ]]; then sinfo -h -p "$HPC_PARTITION" >/dev/null 2>&1 && [[ -n "$(sinfo -h -p "$HPC_PARTITION" 2>/dev/null)" ]] \
  && ok "partition $HPC_PARTITION exists (time limit $(sinfo -h -p "$HPC_PARTITION" -o %l 2>/dev/null | head -1))" || fail "partition $HPC_PARTITION not found: $(sinfo -h -o %P 2>/dev/null | tr '\n' ' ')"
else warn "no partition set: jobs go to the default partition"; fi
if [[ -n "${HPC_QOS:-}" ]]; then sacctmgr -nP show qos format=name 2>/dev/null | grep -qx "$HPC_QOS" && ok "QOS $HPC_QOS exists" || fail "QOS $HPC_QOS not found"
else ok "no QOS set (sbatch gets none)"; fi
if command -v sbatch >/dev/null; then   # the real test: does SLURM accept a job with these values? (nothing is submitted)
  _o=$(sbatch --test-only --nodes=1 --ntasks=1 --time="${HPC_TIME:-01:00:00}" --wrap=true 2>&1) \
    && ok "SLURM accepts a job with account ${HPC_ACCOUNT:-(none)}, partition ${HPC_PARTITION:-(default)}, QOS ${HPC_QOS:-(none)}, time ${HPC_TIME:-01:00:00}" \
    || fail "SLURM refuses a job with these values: $(tr '\n' ' ' <<< "$_o")(set HPC_ACCOUNT / HPC_PARTITION / HPC_QOS / HPC_TIME; your QOS: $(sacctmgr -nP show assoc where user=$USER account=${HPC_ACCOUNT:-x} format=qos 2>/dev/null | sort -u | tr '\n' ' '))"
  unset _o
fi
fi
[[ "${CORES_PER_NODE:-0}" -ge 1 ]] && ok "CORES_PER_NODE=$CORES_PER_NODE" || fail "CORES_PER_NODE not set"
for _v in PAR_CORES PAR_AT_ONCE; do _x="${!_v:-}"; if [[ -z "$_x" ]]; then :; elif [[ "$_x" =~ ^[1-9][0-9]*$ ]]; then ok "$_v=$_x"; else fail "$_v='$_x' is not a whole number"; fi; done
[[ -z "${PAR_TASK_HOURS:-}" || "$PAR_TASK_HOURS" =~ ^[0-9]+(\.[0-9]+)?$ ]] || fail "PAR_TASK_HOURS='$PAR_TASK_HOURS' is not a number of hours"

echo "FOLDERS"
for v in PKG_ROOT WORK_BASE SCRATCH_DIR PROJECT_DIR; do d="${!v:-}"
  if [[ -z "$d" ]]; then fail "$v empty"; elif mkdir -p "$d" 2>/dev/null && [[ -w "$d" ]]; then ok "$v=$d writable ($(df -h "$d" | awk 'NR==2{print $4}') free)"; else fail "$v=$d not writable"; fi; done
[[ "$(cd "$PKG_ROOT" && pwd)" == "$(pwd)" ]] && ok "this folder is PKG_ROOT" || warn "this folder ($(pwd)) is not PKG_ROOT ($PKG_ROOT)"
if [[ -n "${MIROC_SRC:-}" && -d "${MIROC_SRC:-}" ]]; then
  for _s in historicalssp245 hist-nat; do _n=$(ls -d "$MIROC_SRC/$_s"/*/ 2>/dev/null | wc -l | tr -d ' ')
    [[ "$_n" -gt 0 ]] && ok "MIROC6 $_s: $_n realizations ($(readlink -f "$MIROC_SRC/$_s" 2>/dev/null || echo "$MIROC_SRC/$_s"))" \
      || warn "MIROC6 $_s: no realization folders in $MIROC_SRC/$_s (needed only for the climate scenarios)"; done; unset _s _n
else warn "MIROC6 weather not set or not found (MIROC_SRC=${MIROC_SRC:-empty}; needed only for the climate scenarios: bash tools/setup_cluster.sh --site=<name> --hist=<folder> --histnat=<folder> --code-only)"; fi
[[ -n "${SHARE_GROUP:-}" ]] && { id -nG | tr ' ' '\n' | grep -qx "$SHARE_GROUP" && ok "you are in group $SHARE_GROUP" || fail "you are not in group $SHARE_GROUP"; } || ok "no sharing group"
if [[ -n "${W5E5_DIR:-}" ]]; then n=$(ls "$W5E5_DIR" 2>/dev/null | grep -c '\.WTH$' || true)
  [[ "$n" -gt 0 ]] && ok "W5E5_DIR=$W5E5_DIR ($n weather files)" || fail "W5E5_DIR=$W5E5_DIR has no *.WTH files (copy the weather there)"
else warn "W5E5_DIR empty: the package must hold the weather itself in inputs/weather/W5E5"; fi
n=$(ls inputs/weather/W5E5/ 2>/dev/null | grep -c '\.WTH$' || true)
[[ "$n" -gt 0 ]] && ok "package weather inputs/weather/W5E5 ($n files$( [[ -L inputs/weather/W5E5 ]] && echo ", link to $(readlink inputs/weather/W5E5)"))" || fail "package has no weather in inputs/weather/W5E5 (set W5E5_DIR and rebuild: bash tools/setup_cluster.sh)"
for d in inputs/soil inputs/genotype calibration_db scripts R; do [[ -d "$d" ]] && ok "package has $d ($(ls "$d" | wc -l) files)" || fail "package lacks $d"; done

echo "SOFTWARE"
if [[ -n "${CONTAINER:-}" ]]; then
  command -v "$CONTAINER_RUNTIME" >/dev/null && ok "$CONTAINER_RUNTIME found" || fail "$CONTAINER_RUNTIME not found (module load apptainer?)"
  [[ "$CONTAINER_RUNTIME" =~ ^(docker|podman)$ || -f "$CONTAINER" ]] && ok "image $CONTAINER" || fail "image $CONTAINER not found (docs/CONTAINER.md: apptainer pull)"
  v=$(slurm/container_bin/_in_container cat /opt/dssat/BUILD_INFO.txt 2>/dev/null | sed -n 2p); [[ -n "$v" ]] && ok "DSSAT in the image: $v" || fail "no DSSAT in the image"
  r=$(Rscript -e 'p <- c("data.table","R.utils","terra","sf","ggplot2"); cat(R.version.string, "|", if (all(vapply(p, requireNamespace, TRUE, quietly = TRUE))) "packages OK" else "packages MISSING")' 2>/dev/null)
  [[ "$r" == *"packages OK"* ]] && ok "R in the image: $r" || fail "R in the image: ${r:-does not start}"
  echo; if [[ $nf -gt 0 ]]; then echo "RESULT: $nf FAIL, $nw WARN - fix the FAIL lines in slurm/config.env"; exit 1; fi
  echo "RESULT: ready ($nw WARN). Next: bash slurm/smoke_test.sh --submit"; exit 0
fi
if load_modules "$R_MODULE" "$GDAL_MODULE" "$PROJ_MODULE" "$SQLITE_MODULE" "$GEOS_MODULE" "$DSSAT_MODULE" 2>/dev/null; then ok "modules load: ${R_MODULE:-} ${DSSAT_MODULE:-} ${GDAL_MODULE:-}"; else fail "a module does not load (module avail)"; fi
command -v "$R_BIN" >/dev/null && ok "$($R_BIN --version 2>&1 | head -1)" || fail "$R_BIN not found"
miss=$($R_BIN -e 'p <- c("data.table","R.utils","yaml","jsonlite","terra","sf","ggplot2"); cat(p[!vapply(p, requireNamespace, TRUE, quietly = TRUE)])' 2>/dev/null)
[[ -z "$miss" ]] && ok "R packages present" || fail "R packages missing: $miss (Rscript scripts/00_install_deps.R --lib=\$R_LIBS_USER --pinned)"
if [[ -x "${DSSAT_EXE:-}" ]]; then ok "DSSAT_EXE=$DSSAT_EXE"
  ls "$(dirname "$DSSAT_EXE")"/DSSATPRO.* >/dev/null 2>&1 && ok "DSSATPRO file next to the executable" || fail "no DSSATPRO file next to $DSSAT_EXE"
  [[ -f "$(dirname "$DSSAT_EXE")/BUILD_INFO.txt" ]] && ok "built: $(sed -n 2p "$(dirname "$DSSAT_EXE")/BUILD_INFO.txt")" || warn "no BUILD_INFO.txt: DSSAT version not recorded (built before build_dssat.sh?)"
  ldd "$DSSAT_EXE" 2>/dev/null | grep -q "not found" && fail "DSSAT misses libraries: $(ldd "$DSSAT_EXE" | grep 'not found' | head -2 | tr -s ' ')" || ok "DSSAT libraries resolved"
else fail "DSSAT_EXE=${DSSAT_EXE:-} is not an executable (bash slurm/build_dssat.sh)"; fi

echo; if [[ $nf -gt 0 ]]; then echo "RESULT: $nf FAIL, $nw WARN - fix the FAIL lines in slurm/config.env"; exit 1; fi
echo "RESULT: ready ($nw WARN). Next: bash slurm/smoke_test.sh --submit"
