# Running the pipeline on another cluster

Created by Ponraj. Version of 2026-12-02.

The pipeline runs on any Linux cluster with SLURM, and with `SCHEDULER=local` on any Linux machine without it. The easiest
and most reproducible way is the **container** (`docs/CONTAINER.md`): DSSAT, R and the R packages come in one image, so steps
5 and 6 below are replaced by one `apptainer pull` and two lines of the site file (`CONTAINER=`, `CONTAINER_RUNTIME=`).
Without a container the steps below build everything on the cluster itself.

The pipeline runs on any Linux cluster with SLURM. Nothing in the scripts belongs to one cluster: every value that does
(account, partition, quality of service, folders, modules, the DSSAT executable, the sharing group) is in **one site file**,
`hpc/config.env`, which becomes `slurm/config.env` in the package on the cluster. The steps below take a new cluster from
nothing to a check that it reproduces the project's yields.

```
 laptop                                              cluster
 1 site file    tools/configure.sh                   4 check         bash slurm/check_site.sh
 2 data         copy the PIK data (once)             5 DSSAT         bash slurm/build_dssat.sh
 3 package      scripts/42_build_hpc_package.R       6 R packages    Rscript scripts/00_install_deps.R --pinned
                + rsync to the cluster               7 reproduce     bash slurm/smoke_test.sh --submit
```

## 1. Write the site file (laptop)

Find the values on the new cluster first:

```bash
sacctmgr -p show assoc where user=$USER     # your SLURM account(s)
sinfo -s                                     # partitions and their time limits
sacctmgr show qos format=name,maxwall        # qualities of service, if the cluster uses them
module avail R gcc cmake gdal proj geos sqlite
```

Which folders to use: every cluster has a home folder (small, backed up), a large fast work or scratch file system
(where the package, its results and the DSSAT run folders belong) and often a persistent project storage. Their names
differ per cluster; find them with:

```bash
echo "home=$HOME  scratch=${SCRATCH:-}  work=${WORK:-}  project=${PROJECT:-}"   # many clusters set some of these
df -h $HOME /scratch /work /p/tmp 2>/dev/null                                  # which file systems exist, and how large
lfs quota -u $USER /scratch 2>/dev/null || quota -s                            # your space and file-count limits
```

or in the cluster's user documentation ("file systems", "storage"). Then set `PKG_ROOT` to a new folder on the large work
or scratch file system (e.g. `/scratch/<you>/dssat_wa`), `SCRATCH_DIR` to a folder next to it on the same fast file system
(e.g. `/scratch/<you>/dssat_scratch`; one per package when two packages run at the same time), `PROJECT_DIR` to the
persistent storage, and `CONTAINER` to where the `.sif` file will be pulled (inside `PKG_ROOT` is fine, about 610 MB).
The folders need not exist yet: `bash slurm/check_site.sh` on the cluster creates the missing ones and says for each
whether it is writable and how much space is free (FAIL means: choose another folder). Calibration writes many files (tens of thousands per crop), so mind the
file-count limit, not only the space.

Then, from the repository root (a new name writes `hpc/sites/<name>.env` from `hpc/sites/TEMPLATE.env` and makes it the
active `hpc/config.env`):

```bash
bash tools/configure.sh --site=mycluster --pkg-root=/scratch/<you>/dssat_wa --account=<account> --partition=<partition> \
     --qos= --cores=128 --project-dir=/work/<project>/<you> --dssat-exe=/work/<project>/dssat485/dscsm048 \
     --r-module=<R module> --gcc-module=<gcc module> --cmake-module=<cmake module> \
     --gdal-module=<..> --proj-module=<..> --sqlite-module=<..> --geos-module=<..> --group=<unix group or empty>
```

Leave a value empty when the cluster does not have it: an empty `HPC_QOS` or `HPC_ACCOUNT` is simply not passed to
`sbatch`, an empty module is not loaded (software already on the PATH), an empty `SHARE_GROUP` leaves files private.
Anything not covered by the options: edit `hpc/sites/<name>.env` and run `bash tools/configure.sh --site=<name>` again.
`bash tools/configure.sh --list` shows the site files; `hpc/sites/pik_hpc2024.env` is the one all project results were made with.

| Setting | Meaning |
|---|---|
| `HPC_ACCOUNT`, `HPC_PARTITION`, `HPC_QOS` | SLURM account, partition, quality of service (exported as `SBATCH_ACCOUNT` etc., so every job uses them) |
| `HPC_TIME`, `CORES_PER_NODE` | wall time of the long calibration tasks (at most the limit of the partition), cores of one node |
| `PKG_ROOT` | the package folder on the cluster; every job is submitted from it, and job logs go to `PKG_ROOT/logs` |
| `WORK_BASE`, `SCRATCH_DIR` | large working folders (weather links, exports) and temporary DSSAT folders (a fast file system) |
| `PROJECT_DIR` | persistent, backed-up storage for packages and zips |
| `MIROC_SRC` | raw MIROC6 weather (only for the climate scenarios) |
| `R_MODULE`, `GDAL_MODULE` … `GEOS_MODULE`, `DSSAT_MODULE`, `CMAKE_MODULE` | environment modules (empty = not used) |
| `DSSAT_EXE` | the DSSAT 4.8 executable built in step 5 |
| `SHARE_GROUP` | Unix group that may read and write the results |

## 2. Get the data (once)

The repository holds the code and the data: `inputs/` (soils, genotype files, templates, grid and sowing tables,
observations), `shp/`, and `calibration_db/` (calibration databases, the final parameters of every province, the
automatic-sowing settings). Only the weather is not in git; it is sent separately:

| Folder | What it is | Site file value | Needed for |
|---|---|---|---|
| W5E5 weather | one `.WTH` file per cell, 1979-2017 (1.3 GB) | `W5E5_DIR` | everything |
| MIROC6 weather | 50 realizations, hist-nat and historical | `MIROC_SRC` | climate scenarios only |

Copy the W5E5 files to a folder on the cluster's large file system and give that folder when `setup_cluster.sh` asks
(or `--weather=<folder>`).

## 3. Build the package

On the cluster, from the clone (recommended; it also pulls the container and runs step 4):

```bash
bash tools/setup_cluster.sh --site=<name> --weather=<folder of the W5E5 *.WTH files>
```

Inputs come from the clone; the weather is linked from `--weather`. Or, from a laptop that holds the project folders,
build and copy:


```bash
Rscript scripts/42_build_hpc_package.R <package folder>
rsync -av <package folder>/ <user>@<login host>:<PKG_ROOT>/
rsync -av <PIK copy of inputs>/ <user>@<login host>:<PKG_ROOT>/inputs/          # step 2
```

The builder copies every file listed in `hpc/MANIFEST.csv` (source folder, file, package folder) and the site file. A new
cluster script must be added to the manifest, or the package will not contain it.

## 4. Check the site (cluster)

```bash
cd <PKG_ROOT> && bash slurm/check_site.sh
```

It tests every value on the cluster itself: the account is yours, the partition and QOS exist, the folders are writable,
the modules load, R and its packages are there, DSSAT runs and finds its libraries, the package has its inputs. Fix every
`FAIL` line in `slurm/config.env` before going on.

## 5. Build DSSAT (cluster, once)

```bash
bash slurm/build_dssat.sh
```

DSSAT is built from source at the version in `config/dssat_version.env` (`DSSAT_REF`), so every cluster runs the same model.
The script switches off static linking where the system has no static C libraries (needed on DKRZ Levante and PIK),
installs into the folder of `DSSAT_EXE`, points `DSSATPRO.L48` at it, runs the maize example, and records the versions in
`BUILD_INFO.txt`. **Before the first use on a new cluster, record the PIK version once** (on the PIK cluster):
`git -C /p/projects/climakid/dssat485 rev-parse HEAD`, and paste it as `DSSAT_REF` in `config/dssat_version.env`.

## 6. R packages (cluster, once)

```bash
source slurm/config.env && load_modules "$R_MODULE" "$GDAL_MODULE" "$PROJ_MODULE" "$SQLITE_MODULE" "$GEOS_MODULE" "$DSSAT_MODULE"
Rscript scripts/00_install_deps.R --lib="$R_LIBS_USER" --pinned
```

`--pinned` installs exactly the versions in `config/r_packages.csv`. **Record that file once on the PIK cluster**, where the
results were produced: `Rscript scripts/00_install_deps.R --record`, then commit it. Use the same R version if the cluster
offers it (the file names it).

## 7. Reproduce (cluster)

```bash
bash slurm/smoke_test.sh --submit
cat results_smoke/SMOKE_RESULT.csv
```

One province per crop (8 grid cells, W5E5 1979-2017, final parameters) is simulated with this cluster's DSSAT and R and
compared grid-year by grid-year with the yields of the project's final run (`tests/reference/smoke_reference_w5e5.csv`).
Every crop must show `PASS` (99 % of the grid-years within 1 kg/ha). Then the full pipeline can run (`docs/HOW_TO_RUN.md`).

### If the smoke test fails

| Symptom | Likely cause |
|---|---|
| no `<Crop>_simulated_grid_year.csv.gz` | DSSAT did not run: `logs/smoke_<Crop>.log`, `bash slurm/check_site.sh` |
| all crops off by a few per cent | a different DSSAT version or data files: compare `BUILD_INFO.txt` with `config/dssat_version.env` |
| one crop off | its genotype or species file differs (`inputs/genotype/`), or its `final_run_db` row |
| small differences in a few years | compiler or optimisation level; acceptable only if below 1 kg/ha |

## What changed to make this possible (2026-12-02)

- every `/p/tmp/ponraj`, `/p/projects/climakid`, account, QOS and module name moved out of the scripts into the site file
- job logs relative to the package (`logs/`), jobs read the site file from the submit folder
- `--qos` removed from every script; QOS, account and partition come from the site file and are left out when empty
- `module load` replaced by `load_modules`, which skips empty names and works on clusters without modules
- the package builder copies every file of `hpc/MANIFEST.csv`; before, scripts added after October were left out
- new: `check_site.sh`, `build_dssat.sh`, `smoke_test.sh`, pinned R packages, the DSSAT version file
- the container (`container/`, published by GitHub Actions) and the local scheduler for machines without SLURM (`docs/CONTAINER.md`)
