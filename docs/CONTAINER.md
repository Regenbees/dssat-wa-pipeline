# The pipeline container: same DSSAT and R on every machine

Created by Ponraj. Version of 2026-12-02.

DSSAT, R and every R package of the pipeline are in one container image. The pipeline code and the data stay outside it and
are mounted in when a job runs, so the same image serves every run, on a cluster, a workstation or a cloud machine. Two
settings in the site file (`slurm/config.env`) choose how the pipeline runs:

| Setting | Values | What it does |
|---|---|---|
| `CONTAINER` | path of a `.sif` file, or a Docker image name; empty = no container | every `Rscript` (and DSSAT, which R starts) runs inside the image |
| `CONTAINER_RUNTIME` | `apptainer`, `singularity` (clusters), `docker`, `podman` (workstations) | the program that runs the image |
| `SCHEDULER` | `slurm`, or `local` | `local`: no SLURM needed, every job runs at once on this machine's cores (`LOCAL_CORES`) |

```
                      SCHEDULER=slurm                        SCHEDULER=local
 CONTAINER=<image>    any SLURM cluster with Apptainer        any Linux machine with Docker, Podman or Apptainer
 CONTAINER empty      a SLURM cluster with modules (PIK)      a Linux machine with R and DSSAT installed
```

## What is in the image

| Path in the image | Content |
|---|---|
| `/opt/dssat/dscsm048` | DSSAT 4.8, built from source (`dssat-csm-os`) at the version of `config/dssat_version.env`; always call it by this full path (by its bare name it does not find its data files) |
| `/opt/dssat/` | `DSSATPRO.L48`, `MODEL.ERR`, the DSSAT data folders (genotype, soil, weather examples) |
| `/opt/dssat/BUILD_INFO.txt` | the exact DSSAT and data commits, the compiler, the build date |
| `/usr/local/bin/Rscript` | R 4.3.2 (the version of the PIK runs); its CRAN mirror is frozen at that release, so package versions do not drift |
| `/opt/R_PACKAGES_IN_IMAGE.csv` | every R package and version in the image |

Recipe: `container/Dockerfile`. Image for x86-64 (`linux/amd64`), the architecture of HPC clusters.

## Get the image

**From GitHub (normal way).** GitHub Actions builds, tests and publishes the image when the recipe, the DSSAT version or the
R package list change (`.github/workflows/container.yml`), as `ghcr.io/regenbees/dssat-wa-pipeline:<tag>` with the tags
`latest`, `dssat-<DSSAT version>`, `sha-<commit>` and the release tag `v...`. Use a fixed tag, not `latest`, for results you
publish.

```bash
# on the cluster (Apptainer and Singularity pull Docker images and convert them to one .sif file)
apptainer pull dssat_wa.sif docker://ghcr.io/regenbees/dssat-wa-pipeline:dssat-<version>
# on a workstation
docker pull ghcr.io/regenbees/dssat-wa-pipeline:dssat-<version>
```

The repository is private, so the image is too: log in first with a GitHub token that may read packages
(`apptainer registry login -u <github user> docker://ghcr.io`, or `docker login ghcr.io`). To share the image without
accounts, make the package public on GitHub (Packages, dssat-wa-pipeline, Package settings, Change visibility).

**Build it yourself** (any machine with Docker; ARM laptops build for their own architecture unless `--platform`):

```bash
bash container/build.sh                          # Docker image dssat-wa:<DSSAT version>, then runs the DSSAT example in it
bash container/build.sh --platform=linux/amd64   # for x86-64 clusters
bash container/build.sh --sif                    # and dssat_wa.sif (needs apptainer)
```

Clusters that cannot pull build the `.sif` from `container/dssat_wa.def` (`apptainer build dssat_wa.sif container/dssat_wa.def`),
or copy a `.sif` made elsewhere: it is one file.

## Use it

In the site file:

```bash
export CONTAINER=/work/<project>/containers/dssat_wa.sif    # or a Docker image name with CONTAINER_RUNTIME=docker
export CONTAINER_RUNTIME=apptainer
export SCHEDULER=slurm                                       # or local
```

Then nothing else changes: `bash slurm/check_site.sh` checks the image (DSSAT version, R and packages), and every submit
script, job and `Rscript` call of the pipeline runs inside the image. `slurm/build_dssat.sh` and `00_install_deps.R` are not
needed. Leave the R, GDAL and DSSAT modules empty: with a container they are not loaded.

How it works: `slurm/common_env.sh` puts `slurm/container_bin/` first on the PATH; its `Rscript` and `R` run the same command
inside the image, in the same folder, with the pipeline folders (`PKG_ROOT`, `WORK_BASE`, `SCRATCH_DIR`, `PROJECT_DIR`,
`MIROC_SRC`, and `CONTAINER_EXTRA_BINDS` for anything else) mounted at their own paths. The R packages of your home folder are
never mixed in. With `SCHEDULER=local`, `slurm/local_slurm/` stands in for `sbatch`, `squeue`, `sacct`, `sinfo`, `srun` and
`scancel`: a job runs as soon as it is submitted, array tasks side by side on the cores of the machine (at most the `%N`
throttle of the array), and `sbatch` returns when it has finished, so jobs that depend on each other run in the right order.

## Reproduce the project with the image

```bash
bash slurm/check_site.sh
bash slurm/smoke_test.sh --submit          # SCHEDULER=local: runs here and prints the result
cat results_smoke/SMOKE_RESULT.csv         # PASS for every crop = the image gives the project's yields
```

The project's results were made with DSSAT built on the PIK cluster (`/p/projects/climakid/dssat485`) and R 4.3.2 from modules,
not with this image. The smoke test shows whether the image gives the same yields; record the PIK DSSAT commit in
`config/dssat_version.env` first (docs/PORTING.md, step 5) so that the image is built from the same DSSAT version.

## Notes

- One image is about 2 GB. Put the `.sif` on project storage, not in scratch that is cleaned.
- Apptainer runs as your own user and needs no administrator rights; Docker on a shared server usually does.
- A new DSSAT version or R package list means a new image: change `config/dssat_version.env` or `config/r_packages.csv` on
  main, and GitHub builds and tags it (`dssat-<version>`). Old tags stay, so older results remain reproducible.
