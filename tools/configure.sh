#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-12-02 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : tools/configure.sh
# =============================================================================
# CHOOSE OR WRITE THE SITE FILE hpc/config.env (everything that belongs to one cluster). No script is changed: every script
# reads its cluster values from this one file (slurm/config.env in the package). Run from the repository root.
#
#   bash tools/configure.sh --list                              the site files that exist (hpc/sites/*.env)
#   bash tools/configure.sh --site=pik_hpc2024                  use an existing site file
#   bash tools/configure.sh --site=<new name> --pkg-root=/scratch/<you>/dssat_wa --account=<acct> --partition=<part>
#        [--qos=<qos or empty>] [--cores=128] [--project-dir=<persistent folder>] [--dssat-exe=<folder>/dscsm048]
#        [--r-module=R/4.3.2] [--gcc-module=gcc/13] [--cmake-module=cmake] [--gdal-module=..] [--proj-module=..]
#        [--sqlite-module=..] [--geos-module=..] [--group=<unix group>] [--miroc-src=<folder>]
#        [--container=<.sif file or docker image>] [--runtime=apptainer|singularity|docker|podman] [--container-module=apptainer] [--scheduler=slurm|local]
#        [--local-cores=N]            (container and local scheduler: docs/CONTAINER.md)
#                                                               write hpc/sites/<new name>.env from TEMPLATE.env and use it
# Afterwards: build the package (scripts/42_build_hpc_package.R), copy it to the cluster, and there run
# bash slurm/check_site.sh (checks every value on the cluster itself). See docs/PORTING.md.
set -euo pipefail
cd "$(dirname "$0")/.."
S=hpc/sites; SITE=""; KEYS=(); VALS=()                # plain arrays: macOS still ships bash 3.2
setv() { KEYS+=("$1"); VALS+=("$2"); }
for a in "$@"; do
  case "$a" in
    --list) ls $S/*.env | xargs -n1 basename | sed 's/\.env$//'; exit 0 ;;
    --site=*) SITE="${a#*=}" ;;
    --pkg-root=*) setv PKG_ROOT "${a#*=}" ;;           --account=*) setv HPC_ACCOUNT "${a#*=}" ;;
    --partition=*) setv HPC_PARTITION "${a#*=}" ;;     --qos=*) setv HPC_QOS "${a#*=}" ;;
    --cores=*) setv CORES_PER_NODE "${a#*=}" ;;        --project-dir=*) setv PROJECT_DIR "${a#*=}" ;;
    --dssat-exe=*) setv DSSAT_EXE "${a#*=}" ;;         --r-module=*) setv R_MODULE "${a#*=}" ;;
    --gcc-module=*) setv DSSAT_MODULE "${a#*=}" ;;     --cmake-module=*) setv CMAKE_MODULE "${a#*=}" ;;
    --gdal-module=*) setv GDAL_MODULE "${a#*=}" ;;     --proj-module=*) setv PROJ_MODULE "${a#*=}" ;;
    --sqlite-module=*) setv SQLITE_MODULE "${a#*=}" ;; --geos-module=*) setv GEOS_MODULE "${a#*=}" ;;
    --group=*) setv SHARE_GROUP "${a#*=}" ;;           --miroc-src=*) setv MIROC_SRC "${a#*=}" ;;
    --container=*) setv CONTAINER "${a#*=}" ;;        --runtime=*) setv CONTAINER_RUNTIME "${a#*=}" ;;
    --container-module=*) setv CONTAINER_MODULE "${a#*=}" ;;
    --scheduler=*) setv SCHEDULER "${a#*=}" ;;        --local-cores=*) setv LOCAL_CORES "${a#*=}" ;;
    *) echo "unknown option $a"; sed -n '8,21p' "$0"; exit 2 ;;
  esac
done
[[ -n "$SITE" ]] || { sed -n '8,21p' "$0"; exit 2; }
F="$S/$SITE.env"
if [[ ! -f "$F" ]]; then
  [[ ${#KEYS[@]} -gt 0 ]] || { echo "no site file $F; give at least --pkg-root= and --account= to write it"; exit 2; }
  sed "s#File       : hpc/sites/TEMPLATE.env#File       : hpc/sites/$SITE.env#" $S/TEMPLATE.env > "$F"; echo "new site file $F"
fi
for (( i = 0; i < ${#KEYS[@]}; i++ )); do      # set KEY=value in the site file, keeping its comment
  k="${KEYS[$i]}"; v="${VALS[$i]}"; grep -q "^export $k=" "$F" || { echo "export $k=$v" >> "$F"; continue; }
  K="$k" VAL="$v" perl -pi -e 's{^(export \Q$ENV{K}\E=)(\S*)(\s*#.*)?$}{ my $c = defined $3 ? $3 : ""; "$1$ENV{VAL}$c" }e' "$F"
done
sed "s#^\(\# File       : \).*#\1hpc/config.env  (active copy of hpc/sites/$SITE.env)#" "$F" > hpc/config.env
echo "hpc/config.env now = $F"; grep -E '^export (PKG_ROOT|HPC_ACCOUNT|HPC_PARTITION|HPC_QOS|DSSAT_EXE|R_MODULE)=' hpc/config.env | sed 's/  *#.*//; s/^export /  /'
empty=$(grep -E '^export (PKG_ROOT|HPC_PARTITION)=\s*(#|$)' hpc/config.env | sed 's/=.*//; s/export //' | tr '\n' ' ' || true)
[[ -n "$empty" ]] && echo "still empty: $empty- edit hpc/config.env (and $F) by hand" || true
