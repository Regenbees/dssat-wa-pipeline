# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-12-02
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : container/Dockerfile
# =============================================================================
# THE RUNTIME OF THE PIPELINE IN ONE IMAGE: DSSAT 4.8 built from source at a fixed version, R at the version used on the PIK
# cluster, and every R package the pipeline needs. The pipeline code and the data stay OUTSIDE the image (bound in at run time),
# so one image serves every run, and a new version of the code needs no new image.
#   /opt/dssat/dscsm048          DSSAT executable, with DSSATPRO.L48, MODEL.ERR and the DSSAT data folders next to it
#   /opt/dssat/BUILD_INFO.txt    the DSSAT and data versions, compiler, date
#   /usr/local/bin/Rscript       R (rocker/r-ver: its CRAN mirror is frozen at the release date of that R version)
# Build (from the repository root):
#   docker build -f container/Dockerfile -t dssat-wa:local --build-arg DSSAT_REF=<tag or commit> .
#   bash container/build.sh            (reads the DSSAT version from config/dssat_version.env, also makes the Apptainer image)
# On a cluster: apptainer pull dssat_wa.sif docker://ghcr.io/<owner>/dssat-wa-pipeline:<tag>   (docs/CONTAINER.md)
ARG R_VERSION=4.3.2
FROM rocker/r-ver:${R_VERSION}

ARG DSSAT_REF=v4.8.5.62
ARG DSSAT_DATA_REF=
ARG DSSAT_REF_NOTE="set by --build-arg DSSAT_REF"
LABEL org.opencontainers.image.title="DSSAT West Africa pipeline runtime" \
      org.opencontainers.image.description="DSSAT 4.8 built from source, R and the R packages of the DSSAT West Africa pipeline" \
      org.opencontainers.image.authors="Ponraj" \
      dssat.ref="${DSSAT_REF}" dssat.ref.note="${DSSAT_REF_NOTE}"

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
        gfortran cmake make git ca-certificates \
        libgdal-dev libgeos-dev libproj-dev libsqlite3-dev libudunits2-dev \
        libcurl4-openssl-dev libssl-dev libxml2-dev libfontconfig1-dev libfreetype6-dev libpng-dev libtiff5-dev libjpeg-dev \
        zip unzip rsync procps bc \
    && rm -rf /var/lib/apt/lists/*

# ---- DSSAT: the same steps as hpc/build_dssat.sh ------------------------------------------------------------------------------
RUN set -eux; P=/opt/dssat; S=/tmp/dssat-src; \
    git clone -q https://github.com/DSSAT/dssat-csm-os.git "$S"; git -C "$S" checkout -q "${DSSAT_REF}"; \
    git clone -q https://github.com/DSSAT/dssat-csm-data.git /tmp/dssat-data; \
    if [ -n "${DSSAT_DATA_REF}" ]; then git -C /tmp/dssat-data checkout -q "${DSSAT_DATA_REF}"; fi; \
    cp -r /tmp/dssat-data/* "$S/Data/"; \
    printf 'program t\nend program t\n' > /tmp/t.f90; \
    if ! gfortran -static /tmp/t.f90 -o /tmp/t >/dev/null 2>&1; then sed -i '/-static/ s/^/#/' "$S/cmake/Modules/SetFortranFlags.cmake"; fi; \
    mkdir -p "$S/build" "$P"; cd "$S/build"; \
    cmake .. -DCMAKE_INSTALL_PREFIX="$P" -DCMAKE_Fortran_COMPILER="$(command -v gfortran)" -DCMAKE_BUILD_TYPE=RELEASE > /dev/null; \
    make -j"$(nproc)" > /dev/null; \
    cp bin/dscsm048 "$P/"; cp -r "$S/Data/"* "$P/"; \
    sed -i "s#/usr/local#$P#g" "$P/DSSATPRO.L48"; \
    cd "$P/Maize" && "$P/dscsm048" A UFGA8201.MZX > /dev/null; test -s "$P/Maize/Summary.OUT"; rm -f "$P"/Maize/*.OUT; \
    { echo "DSSAT built $(date -u '+%F %T') UTC in the container image"; \
      echo "dssat-csm-os   $(git -C "$S" rev-parse HEAD) (${DSSAT_REF}; ${DSSAT_REF_NOTE})"; \
      echo "dssat-csm-data $(git -C /tmp/dssat-data rev-parse HEAD) (${DSSAT_DATA_REF:-default branch at build time})"; \
      echo "compiler       $(gfortran --version | head -1)"; } > "$P/BUILD_INFO.txt"; \
    rm -rf "$S" /tmp/dssat-data /tmp/t*; chmod -R a+rX "$P"
# Call DSSAT by its FULL path (as the pipeline does with DSSAT_EXE): it finds its data files through the path it was started with,
# so "dscsm048" found on the PATH stops with "SIMULATION.CDE not found".
ENV DSSAT_EXE=/opt/dssat/dscsm048 \
    PATH=/opt/dssat:${PATH}

# ---- R packages: the recorded versions (config/r_packages.csv) when the file exists, else the frozen CRAN of this R version ----
COPY scripts/00_install_deps.R /tmp/deps/scripts/00_install_deps.R
COPY config/ /tmp/deps/config/
RUN set -eux; if [ -f /tmp/deps/config/r_packages.csv ]; then Rscript /tmp/deps/scripts/00_install_deps.R --pinned; \
    else Rscript /tmp/deps/scripts/00_install_deps.R; fi; \
    Rscript -e 'for (p in c("data.table","R.utils","terra","sf","ggplot2","patchwork","writexl","readxl","yaml","jsonlite")) stopifnot(requireNamespace(p, quietly = TRUE))'; \
    Rscript -e 'ip <- installed.packages()[, c("Package","Version")]; write.csv(ip, "/opt/R_PACKAGES_IN_IMAGE.csv", row.names = FALSE)'; \
    rm -rf /tmp/deps /tmp/downloaded_packages

# R packages of the host (R_LIBS_USER) must never mix with the ones in the image
ENV R_LIBS_USER=/nonexistent
WORKDIR /work
CMD ["bash"]
