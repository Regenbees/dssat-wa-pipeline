#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-12-02
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : container/build.sh
# =============================================================================
# BUILD THE PIPELINE CONTAINER YOURSELF (GitHub Actions does the same on every release: .github/workflows/container.yml).
#   bash container/build.sh                         Docker image dssat-wa:<DSSAT version> for this machine's architecture
#   bash container/build.sh --platform=linux/amd64  for x86-64 clusters (slow on an ARM laptop: emulated)
#   bash container/build.sh --sif                   and an Apptainer image dssat_wa.sif from it (needs apptainer)
#   bash container/build.sh --ref=v4.8.5.62         another DSSAT version than config/dssat_version.env
# Then test it:  docker run --rm dssat-wa:<tag> bash -c 'cat /opt/dssat/BUILD_INFO.txt; Rscript -e "library(terra)"'
set -euo pipefail
cd "$(dirname "$0")/.."
source config/dssat_version.env
REF="$DSSAT_REF"; DREF="${DSSAT_DATA_REF:-}"; PLAT=""; SIF=0; NOTE="config/dssat_version.env"
for a in "$@"; do case "$a" in --ref=*) REF="${a#*=}"; NOTE="given with --ref" ;; --data-ref=*) DREF="${a#*=}" ;; --platform=*) PLAT="${a#*=}" ;; --sif) SIF=1 ;;
  *) echo "unknown option $a"; exit 2 ;; esac; done
if [[ "$REF" == unknown || -z "$REF" ]]; then
  REF=v4.8.5.62; NOTE="NOT the recorded project version: config/dssat_version.env has none yet (default v4.8.5.62)"
  echo "WARNING: $NOTE"
fi
TAG="dssat-wa:${REF//\//_}"
docker build -f container/Dockerfile -t "$TAG" ${PLAT:+--platform "$PLAT"} \
  --build-arg DSSAT_REF="$REF" --build-arg DSSAT_DATA_REF="$DREF" --build-arg DSSAT_REF_NOTE="$NOTE" .
docker run --rm "$TAG" bash -c 'cat /opt/dssat/BUILD_INFO.txt; T=$(mktemp -d); cp -r /opt/dssat/Maize/. /opt/dssat/DSSATPRO.L48 /opt/dssat/MODEL.ERR $T/; cd $T && /opt/dssat/dscsm048 A UFGA8201.MZX >/dev/null && test -s Summary.OUT && echo "DSSAT OK"'
echo "image: $TAG"
if [[ "$SIF" == 1 ]]; then command -v apptainer >/dev/null || { echo "apptainer not found: build the .sif on the cluster (docs/CONTAINER.md)"; exit 2; }
  apptainer build dssat_wa.sif "docker-daemon://$TAG"; echo "Apptainer image: $(pwd)/dssat_wa.sif"; fi
