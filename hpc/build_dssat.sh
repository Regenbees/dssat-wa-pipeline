#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-12-02
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/build_dssat.sh
# =============================================================================
# BUILD DSSAT 4.8 FROM SOURCE AT A FIXED VERSION, the same way on any Linux cluster (the recipe used on DKRZ Levante and PIK).
# The version comes from config/dssat_version.env (DSSAT_REF for dssat-csm-os, DSSAT_DATA_REF for dssat-csm-data), so every
# cluster builds exactly the model the project used. The executable goes to the folder of DSSAT_EXE in slurm/config.env.
#
#   bash slurm/build_dssat.sh [--prefix=<install folder>] [--ref=<tag or commit>] [--data-ref=<tag or commit>] [--force]
#
#   1  clone dssat-csm-os and dssat-csm-data and check out the recorded versions
#   2  the -static link flag is switched off when this system has no static C/math libraries (needed on Levante and PIK)
#   3  cmake + make with gfortran of DSSAT_MODULE (CMAKE_MODULE if cmake is a module), install dscsm048 and the data files
#   4  DSSATPRO.L48 pointed at the install folder; test: the maize example experiment must give a Summary.OUT
#   5  BUILD_INFO.txt in the install folder: versions, compiler, date
# Needs: git, cmake (3.x), gfortran. An existing build is kept unless --force.
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
[[ -n "${CONTAINER:-}" ]] && { echo "CONTAINER is set: DSSAT is already built inside the image ($CONTAINER); nothing to build"; exit 0; }
[[ -f config/dssat_version.env ]] && source config/dssat_version.env
PREFIX="$(dirname "${DSSAT_EXE:-/nonexistent/dscsm048}")"; REF="${DSSAT_REF:-}"; DREF="${DSSAT_DATA_REF:-}"; FORCE=0
for a in "$@"; do case "$a" in --prefix=*) PREFIX="${a#*=}" ;; --ref=*) REF="${a#*=}" ;; --data-ref=*) DREF="${a#*=}" ;; --force) FORCE=1 ;;
  *) echo "unknown option $a"; exit 2 ;; esac; done
[[ -n "$REF" && "$REF" != "unknown" ]] || { echo "ERROR: no DSSAT version: set DSSAT_REF in config/dssat_version.env (see the comment there) or give --ref="; exit 2; }
[[ -e "$PREFIX/dscsm048" && "$FORCE" == 0 ]] && { echo "ERROR: $PREFIX/dscsm048 exists; --force rebuilds it"; exit 2; }
load_modules "${CMAKE_MODULE:-}" "$DSSAT_MODULE"
for t in git cmake gfortran; do command -v $t >/dev/null || { echo "ERROR: $t not found (load its module: CMAKE_MODULE / DSSAT_MODULE in slurm/config.env)"; exit 2; }; done
SRC="$PREFIX/src"; mkdir -p "$PREFIX"
echo "=== DSSAT $REF (data ${DREF:-same as code}) -> $PREFIX  ($(gfortran --version | head -1))"

# 1 sources at the recorded versions
rm -rf "$SRC"; git clone -q https://github.com/DSSAT/dssat-csm-os.git "$SRC"; git -C "$SRC" checkout -q "$REF"
T=$(mktemp -d); git clone -q https://github.com/DSSAT/dssat-csm-data.git "$T/data"
if [[ -n "$DREF" ]]; then git -C "$T/data" checkout -q "$DREF"; fi
cp -r "$T/data/"* "$SRC/Data/"; rm -rf "$T"

# 2 static linking only where the system has static libc/libm
printf 'program t\nend program t\n' > /tmp/dssat_static_$$.f90
if ! gfortran -static /tmp/dssat_static_$$.f90 -o /tmp/dssat_static_$$ >/dev/null 2>&1; then
  sed -i '/-static/ s/^/#/' "$SRC/cmake/Modules/SetFortranFlags.cmake"; echo "  no static C/math libraries: -static switched off"
fi
rm -f /tmp/dssat_static_$$*

# 3 build and install
mkdir -p "$SRC/build" && cd "$SRC/build"
cmake .. -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_Fortran_COMPILER="$(command -v gfortran)" -DCMAKE_BUILD_TYPE=RELEASE > "$PREFIX/build_cmake.log" 2>&1 || { tail -20 "$PREFIX/build_cmake.log"; exit 1; }
make -j4 > "$PREFIX/build_make.log" 2>&1 || { tail -20 "$PREFIX/build_make.log"; exit 1; }
cp bin/dscsm048 "$PREFIX/"; cp -r "$SRC/Data/"* "$PREFIX/"

# 4 DSSATPRO paths and a test run
sed -i "s#/usr/local#$PREFIX#g" "$PREFIX/DSSATPRO.L48"
cd "$PREFIX/Maize" && "$PREFIX/dscsm048" A UFGA8201.MZX > "$PREFIX/build_test.log" 2>&1 || true
[[ -s "$PREFIX/Maize/Summary.OUT" ]] || { echo "ERROR: the test experiment gave no Summary.OUT (see $PREFIX/build_test.log)"; exit 1; }

# 5 record what was built
{ echo "DSSAT built $(date '+%F %T') by $USER on $(hostname)"; echo "dssat-csm-os   $(git -C "$SRC" rev-parse HEAD) ($REF)"
  echo "dssat-csm-data ${DREF:-default branch at build time}"; echo "compiler       $(gfortran --version | head -1)"; echo "cmake          $(cmake --version | head -1)"; } > "$PREFIX/BUILD_INFO.txt"
cat "$PREFIX/BUILD_INFO.txt"; echo "OK: $PREFIX/dscsm048 (set DSSAT_EXE to it in slurm/config.env)"
