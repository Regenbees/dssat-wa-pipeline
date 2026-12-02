#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-23
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/build_run_package.sh
# =============================================================================
# STAND-ALONE DSSAT RUN PACKAGE (2026-11-23): one folder with the DSSAT executable, the FileX of every simulation (all grid cells of a
# crop together, 99 per FileX, every cell with the cultivar of its province), the soil and weather files, run scripts and a README for
# people outside the project. Built from the FileX export of slurm/export_filex_all.sh (which must have finished).
#
#   bash slurm/build_run_package.sh [--submit] [--export=$WORK_BASE/wa_filex_all] [--out=$PROJECT_DIR/DSSAT_WA_run_package]
#        [--miroc=r1i1p1f1 | --miroc=r1i1p1f1,r2i1p1f1 | --miroc=none] [--miroc-links=$WORK_BASE/miroc_weather_clean/links]
#        [--no-test] [--no-zip] [--resume]
#   bash slurm/build_run_package.sh --workshop --submit      ONE SAMPLE FOLDER for a workshop (see --workshop below), about 1 to 2 hours
#
#   1  dssat/      the executable of the runs ($DSSAT_EXE), MODEL.ERR, DSSATPRO.L48 as DSSATPRO.template (its install path replaced by
#                  @DSSAT_HOME@, filled in by run_dssat.sh), the data folders DSSATPRO points to, and lib/ with the gfortran libraries
#   2  soil/WA.SOL inputs/soil/WAF.SOL (the runs use it under the name WA.SOL)
#   3  weather/    W5E5 (inputs/weather/W5E5) and the MIROC6 weather of the chosen realizations, historical and hist-nat (the cleaned
#                  weather the scenario runs used), copied as real files
#   4  simulations/  scripts/91c_merge_filex_package.R: per crop and simulation one folder, FileX checked treatment by treatment
#   5  run_dssat.sh, run_all.sh, README.txt, CONTENTS.csv
#   6  test (unless --no-test): the package's own DSSAT runs A_fixed_sowing_date/standard/w5e5_1979-2017/Sorghum and the yields are
#      compared with database_reports/standard/Sorghum/Sorghum_grid_year_w5e5.csv.gz (99 % within 1 kg/ha required) -> TEST_RESULT.csv
#   7  the sharing group (SHARE_GROUP) with read and write, and <out>.zip next to the folder (unless --no-zip)
# The export, the inputs and the results are only read. An existing package folder is refused unless --resume (then finished parts are kept).
set -uo pipefail
cd "$(dirname "$0")/.."; PKG_ROOT="$PWD"
source slurm/config.env
EXPD=$WORK_BASE/wa_filex_all; OUT=""; MIROC=""; WS=0
MLINKS=$WORK_BASE/miroc_weather_clean/links; TEST=1; ZIP=""; RESUME=0; SUBMIT=0; ARGS=()
for a in "$@"; do case "$a" in
  --export=*) EXPD="${a#*=}" ;; --out=*) OUT="${a#*=}" ;; --miroc=*) MIROC="${a#*=}" ;; --miroc-links=*) MLINKS="${a#*=}" ;;
  --workshop) WS=1 ;; --no-test) TEST=0 ;; --no-zip) ZIP=0 ;; --resume) RESUME=1 ;; --submit) SUBMIT=1; continue ;; *) echo "unknown option $a"; exit 2 ;; esac
  ARGS+=("$a"); done
# --workshop (2026-11-23): ONE SAMPLE FOLDER for workshop participants: only the baseline (fixed sowing date, standard, W5E5) of the
# five crops, its FileX built here directly (no need for the full export), W5E5 weather only, no zip, readable by every cluster user.
if [[ "$WS" == 1 ]]; then OUT="${OUT:-$PROJECT_DIR/DSSAT_WA_workshop}"; MIROC="${MIROC:-none}"; ZIP="${ZIP:-0}"
else OUT="${OUT:-$PROJECT_DIR/DSSAT_WA_run_package}"; MIROC="${MIROC:-r1i1p1f1}"; ZIP="${ZIP:-1}"; fi
if [[ "$SUBMIT" == 1 ]]; then
  mkdir -p logs
  J=$(sbatch --parsable ${HPC_ACCOUNT:+--account="$HPC_ACCOUNT"} ${HPC_PARTITION:+--partition="$HPC_PARTITION"} --nodes=1 --ntasks=1 --cpus-per-task=4 --mem=16G \
        --time=16:00:00 --job-name=dssat_pkg --output="$PKG_ROOT/logs/build_run_package_%j.out" --error="$PKG_ROOT/logs/build_run_package_%j.err" \
        --wrap="cd $PKG_ROOT && source slurm/config.env && load_modules $R_MODULE $DSSAT_MODULE && bash slurm/build_run_package.sh ${ARGS[*]:-}")
  echo "run package job $J submitted: $OUT"; echo "follow it with: tail -f logs/build_run_package_${J}.out"; exit 0
fi
step() { echo; echo "=== $* $(date '+%F %T') ==="; }
fail() { echo "STOP: $*"; exit 1; }
RB="${R_BIN:-Rscript}"

step "0 checks"
echo "export $EXPD"; echo "out    $OUT"; echo "miroc  $MIROC ($MLINKS)"
[[ -e "$OUT" && "$RESUME" == 0 ]] && fail "$OUT exists; give another --out, or --resume to complete it"
for f in pkg_run_dssat.sh pkg_run_all.sh pkg_README.txt pkg_README_workshop.txt; do [[ -f "slurm/$f" ]] || fail "slurm/$f missing (push the scripts)"; done
for f in 91_export_filex.R 91c_merge_filex_package.R 91d_check_run_package.R; do [[ -f "scripts/$f" ]] || fail "scripts/$f missing (push the scripts)"; done
[[ -x "$DSSAT_EXE" ]] || fail "DSSAT executable $DSSAT_EXE not found"
if [[ "$WS" == 1 ]]; then                                     # the baseline FileX of the five crops, built now (same code as the runs)
  EXPD="${SCRATCH_DIR:-$WORK_BASE/dssat_scratch}/workshop_filex"; L="A_fixed_sowing_date/standard/w5e5_1979-2017"
  for cr in Maize Rice Sorghum PearlMillet Cassava; do
    [[ -f "$EXPD/$L/${cr}_FILEX_INDEX.csv" ]] && { echo "  $cr: FileX built before - kept"; continue; }
    env -u ADAPT_IRR -u ADAPT_N -u ADAPT_N_SPLIT -u SOW_SHIFT -u CO2_PPM -u CO2_OPT -u AUTO_CELL_FILE -u SPINUP_DAYS -u AUTO_PLANT -u CELL_MGMT_FILE \
        -u WEATHER_SUFFIX SIM_Y0=1979 SIM_Y1=2017 $RB scripts/91_export_filex.R . "$cr" "$L" "$EXPD" --db="calibration_db/${cr}_final_run_db.csv" | tail -1 \
      || fail "FileX of $cr failed"
  done
else
  [[ -f "$EXPD/README.txt" && -f "$EXPD/EXPORT_LOG.csv" ]] || fail "the FileX export $EXPD is not finished (no README.txt): wait for slurm/export_filex_all.sh"
  nfail=$(grep -c FAILED "$EXPD/EXPORT_LOG.csv"); [[ "$nfail" -gt 0 ]] && echo "WARNING: $nfail parts of the export FAILED; they are left out (see $EXPD/EXPORT_LOG.csv)"
fi
mkdir -p "$OUT" || fail "cannot create $OUT"; OUT="$(cd "$OUT" && pwd)"

step "1 DSSAT"
DH="$(dirname "$DSSAT_EXE")"; D="$OUT/dssat"; mkdir -p "$D/lib"
if [[ -n "${CONTAINER:-}" ]]; then                          # DSSAT, its data and its runtime libraries come out of the container image
  slurm/container_bin/_in_container bash -c "cp -r /opt/dssat/. '$D/' && cp /opt/dssat/DSSATPRO.L48 '$D/DSSATPRO.template' && sed -i 's#/opt/dssat#@DSSAT_HOME@#g' '$D/DSSATPRO.template' && rm -f '$D/DSSATPRO.L48' && ldd /opt/dssat/dscsm048 | awk '/gfortran|quadmath|libgcc_s/ {print \$3}' | xargs -r -I{} cp -L {} '$D/lib/'" \
    || fail "could not copy DSSAT out of the container"
  echo "  dssat/ from the container: $(du -sh "$D" | cut -f1)"
else
cp "$DSSAT_EXE" "$D/dscsm048"; chmod 755 "$D/dscsm048"
[[ -f "$DH/MODEL.ERR" ]] && cp "$DH/MODEL.ERR" "$D/"
PRO=$(ls "$DH"/DSSATPRO.* 2>/dev/null | head -1); [[ -n "$PRO" ]] || fail "no DSSATPRO file next to $DSSAT_EXE"
sed "s#$DH#@DSSAT_HOME@#g" "$PRO" > "$D/DSSATPRO.template"
for p in $(grep -oE "$DH/[^ ]+" "$PRO" | sed 's#/*$##' | sort -u); do
  rel="${p#$DH/}"; [[ -z "$rel" || -e "$D/$rel" ]] && continue
  if [[ -d "$p" ]]; then mkdir -p "$D/$(dirname "$rel")"; cp -rL "$p" "$D/$rel" && echo "  $rel/  $(du -sh "$D/$rel" | cut -f1)"
  elif [[ -f "$p" ]]; then mkdir -p "$D/$(dirname "$rel")"; cp -L "$p" "$D/$rel" && echo "  $rel"; fi
done
for l in $(ldd "$DSSAT_EXE" 2>/dev/null | awk '/gfortran|quadmath|libgcc_s/ {print $3}'); do cp -L "$l" "$D/lib/" && echo "  lib/$(basename "$l")"; done
echo "dssat/: $(du -sh "$D" | cut -f1)"
fi; grep -c "@DSSAT_HOME@" "$D/DSSATPRO.template" | sed 's/^/  DSSATPRO lines with the install path: /'

step "2 soil"
mkdir -p "$OUT/soil"; cp "inputs/soil/WAF.SOL" "$OUT/soil/WA.SOL" || fail "inputs/soil/WAF.SOL missing"; ls -lh "$OUT/soil/WA.SOL"

step "3 weather"
W5="${W5E5_DIR:-$PKG_ROOT/inputs/weather/W5E5}"; mkdir -p "$OUT/weather/W5E5"
[[ $(ls "$OUT/weather/W5E5" | wc -l) -ge 2359 ]] || find -L "$W5" -maxdepth 1 -name '*.WTH' -exec cp -L {} "$OUT/weather/W5E5/" \;
echo "  W5E5: $(ls "$OUT/weather/W5E5" | wc -l) files, $(du -sh "$OUT/weather/W5E5" | cut -f1)"
if [[ "$MIROC" != none ]]; then IFS=',' read -ra RL <<< "$MIROC"
  for r in "${RL[@]}"; do for sc in historicalssp245:historical hist-nat:hist-nat; do src="$MLINKS/${sc%%:*}/$r"; dst="$OUT/weather/MIROC6_${sc##*:}_$r"
    [[ -d "$src" ]] || { echo "  WARNING: $src not found - skipped"; continue; }
    mkdir -p "$dst"; [[ $(ls "$dst" | wc -l) -ge 2359 ]] || find -L "$src" -maxdepth 1 -name '*6061.WTH' -exec cp -L {} "$dst/" \;
    echo "  $(basename "$dst"): $(ls "$dst" | wc -l) files, $(du -sh "$dst" | cut -f1)"; done; done
fi

step "4 simulations (merge of the FileX)"
$RB scripts/91c_merge_filex_package.R "$EXPD" "$OUT/simulations" || fail "the merge failed for some folders (see above and $OUT/MERGE_LOG.csv)"

step "5 scripts and README"
cp slurm/pkg_run_dssat.sh "$OUT/run_dssat.sh"; cp slurm/pkg_run_all.sh "$OUT/run_all.sh"; chmod 755 "$OUT"/run_*.sh
RD=slurm/pkg_README.txt; [[ "$WS" == 1 ]] && RD=slurm/pkg_README_workshop.txt
sed "s#<PROJECT_DIR>#$PROJECT_DIR#g" "$RD" > "$OUT/README.txt"          # the README names the folders of this cluster
{ echo "folder,crop,filex,grid_cells,provinces,cultivar_file"; tail -n +2 "$OUT/MERGE_LOG.csv" | awk -F, -v OFS=, '{print $1,$2,$4,$6,$3,$7}'; } > "$OUT/CONTENTS.csv"
mkdir -p "$OUT/outputs"
echo "  $(($(wc -l < "$OUT/CONTENTS.csv") - 1)) simulation folders"

if [[ "$TEST" == 1 ]]; then
  step "6 test run (Sorghum, fixed sowing date, standard, W5E5)"
  T="${SCRATCH_DIR:-$WORK_BASE/dssat_scratch}/run_package_test_$(date +%Y%m%d_%H%M%S)"
  bash "$OUT/run_dssat.sh" "$OUT/simulations/A_fixed_sowing_date/standard/w5e5_1979-2017/Sorghum" --out="$T" || fail "the test run failed (see $T/dssat_console.log)"
  $RB scripts/91d_check_run_package.R . "$T" Sorghum database_reports/standard/Sorghum/Sorghum_grid_year_w5e5.csv.gz --result="$OUT/TEST_RESULT.csv"; rc=$?
  [[ $rc -ne 0 ]] && echo "WARNING: the test run differs from the project yields (see $OUT/TEST_RESULT.csv); the package is kept for a look"
  echo "  test output kept in $T (scratch)"
fi

step "7 permissions and zip"
set_group -R "$OUT" 2>/dev/null; chmod -R g+rwX "$OUT"; find "$OUT" -type d -exec chmod g+s {} +
if [[ "$WS" == 1 ]]; then chmod -R o+rX "$OUT"                # every cluster user can read and copy it
  for p in "$(dirname "$OUT")" "$(dirname "$(dirname "$OUT")")"; do [[ -O "$p" ]] && chmod o+x "$p"; done
  echo "  readable by every cluster user; a participant who cannot open it: ls -ld $(dirname "$OUT") $OUT shows which folder blocks"
fi
if [[ "$ZIP" == 1 ]]; then Z="$OUT.zip"; rm -f "$Z.part"
  ( cd "$(dirname "$OUT")" && zip -r -1 -q "$Z.part" "$(basename "$OUT")" -x "$(basename "$OUT")/outputs/*" ) && mv "$Z.part" "$Z" || fail "zip failed"
  set_group "$Z" 2>/dev/null; chmod 664 "$Z"; ls -lh "$Z"
fi
echo "package: $OUT  ($(du -sh "$OUT" | cut -f1))"
step "finished"
