#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-14 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/collect_scenario_package.sh
# =============================================================================
# COLLECT EVERYTHING FOR THE LOCAL COMPUTER IN ONE ARRANGED FOLDER (2026-10-14). Run on the CLUSTER after the scenario tables are
# complete and the rasters are regenerated. Copies, never moves; nothing in the package root is modified.
#
#   bash slurm/collect_scenario_package.sh [--results=results_scen_clean] [--out=$WORK_BASE/wa_scenario_package]
#        [--clean-reports=$WORK_BASE/miroc_weather_clean/reports] [--miroc-out=$WORK_BASE/miroc_weather]
#        [--no-realization-stacks] [--no-tables] [--no-w5e5-final] [--with-round1-db] [--no-tar]
#
# Layout of <out>/:
#   README.txt, MANIFEST.csv (every file with size), RASTER_INDEX.csv (every GeoTIFF: product, scenario, realization, crop, unit)
#   1_scenario_rasters/ensemble/<scenario>/   ensemble mean per year (stack), spread per year, long-term mean       [kg/ha]
#   1_scenario_rasters/ensemble/difference/   historical minus hist-nat: per year, long-term (kg/ha) and in percent
#   1_scenario_rasters/realizations/<scenario>/<realization>/   per realization: yield stack, long-term mean, valid years
#   1_scenario_rasters/domain_mean_by_year.csv
#   2_scenario_tables/<scenario>/<realization>/<Crop>_simulated_grid_year.csv.gz   every grid-year yield (harvest year)
#   3_scenario_summaries/   yield ranges, completeness check, weather cleaning reports, weather audit, job accounting
#   4_calibration/          final coefficient sets per province and crop, run databases, literature ranges, round logs
#   5_w5e5_final_run/       the earlier final production run on W5E5 weather: validation, rasters, report (without Summary_OUT)
#   6_inputs/               grid lookup, shapefile, observations, sowing calendar
#   7_code/                 scripts and job files that produced all of this
set -uo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env                                   # WORK_BASE and the other folders of this cluster
RES=results_scen_clean; OUT=$WORK_BASE/wa_scenario_package; CLR=$WORK_BASE/miroc_weather_clean/reports; MO=$WORK_BASE/miroc_weather
STACKS=1; TABLES=1; W5=1; R1DB=0; TAR=1
for a in "$@"; do
  case "$a" in --results=*) RES="${a#*=}" ;; --out=*) OUT="${a#*=}" ;; --clean-reports=*) CLR="${a#*=}" ;; --miroc-out=*) MO="${a#*=}" ;;
    --no-realization-stacks) STACKS=0 ;; --no-tables) TABLES=0 ;; --no-w5e5-final) W5=0 ;; --with-round1-db) R1DB=1 ;; --no-tar) TAR=0 ;;
    *) echo "unknown option $a"; exit 2 ;; esac
done
[[ -d "$RES" ]] || { echo "ERROR: no results folder $RES"; exit 2; }
[[ -e "$OUT" ]] && { echo "ERROR: $OUT already exists; give another --out or move it away"; exit 2; }
mkdir -p "$OUT"/{1_scenario_rasters,2_scenario_tables,3_scenario_summaries,4_calibration,5_w5e5_final_run,6_inputs,7_code}
WARN="$OUT/3_scenario_summaries/package_warnings.txt"; : > "$WARN"
warn() { echo "WARNING: $*" | tee -a "$WARN"; }
tarcopy() {   # <srcdir> <dstdir> [tar --exclude patterns...]  (copy a directory tree, with exclusions)
  local s="$1" d="$2"; shift 2; mkdir -p "$d"; tar -C "$s" "$@" -cf - . | tar -C "$d" -xf -
}
cpf() { [[ -f "$1" ]] && cp "$1" "$2" || { warn "missing $1"; return 1; }; }

echo "=== 0. preconditions"
nt=$(find "$RES" -mindepth 4 -maxdepth 4 -name '*_simulated_grid_year.csv.gz' | wc -l)
(( nt == 500 )) || warn "expected 500 scenario tables, found $nt"
[[ -d "$RES/rasters" ]] || warn "no rasters folder in $RES (run the raster job first)"
nm=$(find "$RES/rasters/realizations" -name '*_yield_mean.tif' 2>/dev/null | wc -l)
(( nm == 500 )) || warn "expected 500 per-realization rasters (100 folders x 5 crops), found $nm - rasters may predate the year fix or the Cassava repair"
nd=$(find "$RES/rasters/ensemble/difference" -name '*_diff_longterm.tif' 2>/dev/null | wc -l)
(( nd == 5 )) || warn "expected 5 difference rasters (one per crop), found $nd"
newest_tab=$(find "$RES" -mindepth 4 -maxdepth 4 -name '*_simulated_grid_year.csv.gz' -printf '%T@\n' 2>/dev/null | sort -n | tail -n 1)
oldest_ras=$(find "$RES/rasters" -name '*.tif' -printf '%T@\n' 2>/dev/null | sort -n | head -n 1)
[[ -n "$newest_tab" && -n "$oldest_ras" ]] && awk -v t="$newest_tab" -v r="$oldest_ras" 'BEGIN{exit !(t > r)}' && warn "some scenario table is NEWER than the oldest raster: regenerate the rasters before packaging"
echo "    $nt tables, $nm per-realization rasters, $nd difference rasters, warnings: $(wc -l < "$WARN")"

echo "=== 1. scenario rasters"
if [[ -d "$RES/rasters" ]]; then
  if (( STACKS )); then tarcopy "$RES/rasters" "$OUT/1_scenario_rasters"
  else tarcopy "$RES/rasters" "$OUT/1_scenario_rasters" --exclude='*_yield_[0-9][0-9][0-9][0-9]-[0-9][0-9][0-9][0-9].tif'; fi
fi
# raster index: one row per GeoTIFF with what it is
( echo "file,product,scenario,realization,crop,unit"
  cd "$OUT/1_scenario_rasters" && find . -name '*.tif' | sed 's|^\./||' | sort | awk -F/ '{
    f=$0; n=split(f, p, "/"); fn=p[n]; split(fn, q, "_"); crop=q[1]; sc=""; re=""; pr="other"; un="kg/ha"
    if (p[1]=="ensemble" && p[2]=="difference") { sc="historicalssp245_minus_hist-nat"
        if (fn ~ /_diff_pct_longterm/) { pr="difference_longterm_percent"; un="percent of hist-nat" } else if (fn ~ /_diff_longterm/) pr="difference_longterm"; else pr="difference_per_year_stack" }
    else if (p[1]=="ensemble") { sc=p[2]
        if (fn ~ /_ens_mean_longterm/) pr="ensemble_mean_longterm"; else if (fn ~ /_ens_mean_/) pr="ensemble_mean_per_year_stack"; else if (fn ~ /_ens_sd_/) pr="ensemble_sd_per_year_stack" }
    else if (p[1]=="realizations") { sc=p[2]; re=p[3]
        if (fn ~ /_yield_mean/) pr="realization_mean_longterm"; else if (fn ~ /_yield_nvalid_years/) { pr="realization_valid_years"; un="years" } else pr="realization_per_year_stack" }
    printf "%s,%s,%s,%s,%s,%s\n", f, pr, sc, re, crop, un }' ) > "$OUT/RASTER_INDEX.csv"
echo "    $(( $(wc -l < "$OUT/RASTER_INDEX.csv") - 1 )) GeoTIFFs indexed"

echo "=== 2. scenario tables"
if (( TABLES )); then tarcopy "$RES" "$OUT/2_scenario_tables" --exclude='rasters*' --exclude='*.csv' --exclude='*.txt' --exclude='*.log'
else echo "    skipped (--no-tables)"; fi

echo "=== 3. summaries"
S="$OUT/3_scenario_summaries"
for f in scenario_yield_range_summary.csv scenario_yield_range_by_realization.csv; do cpf "$RES/$f" "$S/" || true; done
cpf "$RES/rasters/domain_mean_by_year.csv" "$OUT/1_scenario_rasters/" 2>/dev/null || true
if [[ -d "$CLR" ]]; then mkdir -p "$S/weather_cleaning"; cp "$CLR"/*.csv "$S/weather_cleaning/" 2>/dev/null
  awk -F, 'FNR==1 && NR!=1 {next} {print}' "$CLR"/*.csv > "$S/weather_cleaning_all_realizations.csv" 2>/dev/null
else warn "no weather cleaning reports at $CLR"; fi
[[ -f "$MO/weather_audit.csv" ]] && cp "$MO/weather_audit.csv" "$S/" || warn "no weather_audit.csv in $MO"
ls -1 incomplete_tables_backup 2>/dev/null > "$S/tables_replaced_by_repair.txt" || true
( echo "# job accounting (sacct) since 2026-10-11"; sacct -X -S 2026-10-11 -u "$USER" --format=JobID%18,JobName%16,State%12,Elapsed,Start 2>/dev/null | sed -n '1,2p;3,4000p' ) > "$S/job_accounting.txt" 2>/dev/null || true
ls logs/repair_*.log logs/repro_*.log 2>/dev/null | head -50 | xargs -r -I{} cp {} "$S/" 2>/dev/null || true

echo "=== 4. calibration"
C="$OUT/4_calibration"; mkdir -p "$C"
for f in calibration_db/*_finalrun_best_per_region.csv calibration_db/*_final_run_db.csv calibration_db/*_litfinal_best_per_region.csv calibration_db/lit/*_litfinal_best_per_region.csv \
         calibration_db/lit/lit_round_log.csv calibration_db/lit/*_incumbent.csv; do [[ -f "$f" ]] && cp "$f" "$C/"; done
for f in calibration_db/lit/*_evaluated.csv; do [[ -f "$f" ]] && cp "$f" "$C/$(basename "$f")"; done
ls calibration_db/*best_per_region.csv >/dev/null 2>&1 && for f in calibration_db/*best_per_region.csv; do cp -n "$f" "$C/"; done
for f in data/coefficients/*.csv data/coefficients/*.xlsx; do [[ -f "$f" ]] && cp "$f" "$C/"; done
for f in final_package/calibration/best_iteration_parameters_all_crops.csv final_package/calibration/final_parameters.xlsx final_package/best_iteration_parameters_all_crops.csv final_package/final_parameters.xlsx; do [[ -f "$f" ]] && cp -n "$f" "$C/"; done
(( R1DB )) && for f in calibration_db/*_calibration_db.csv; do [[ -f "$f" ]] && cp "$f" "$C/"; done
[[ $(ls "$C" | wc -l) -gt 0 ]] || warn "no calibration tables found under calibration_db/"
echo "    $(ls "$C" | wc -l) files"

echo "=== 5. W5E5 final run"
if (( W5 )) && [[ -d final_package ]]; then tarcopy final_package "$OUT/5_w5e5_final_run" --exclude='Summary_OUT' --exclude='*.tar.gz'
elif (( W5 )); then warn "no final_package/ folder (W5E5 final run package not built on this package root)"; fi

echo "=== 6. inputs"
I="$OUT/6_inputs"; mkdir -p "$I"
[[ -f inputs/lookup/grid_admin_lookup.csv ]] && { mkdir -p "$I/lookup"; cp inputs/lookup/*.csv "$I/lookup/"; } || warn "no inputs/lookup"
for d in shp inputs/shp; do [[ -d "$d" ]] && { tarcopy "$d" "$I/shp"; break; }; done
while IFS= read -r f; do cp -n "$f" "$I/"; done < <(find . -maxdepth 4 \( -name 'observations_dedup*.csv' -o -name '*sowing_window*.csv' -o -name 'sowing*dates*.csv' \) -not -path './results*' -not -path './final_package/*' 2>/dev/null | head -20)
echo "    $(find "$I" -type f | wc -l) files"

echo "=== 7. code"
K="$OUT/7_code"; mkdir -p "$K/scripts" "$K/slurm"
cp scripts/*.R scripts/*.sh "$K/scripts/" 2>/dev/null; cp slurm/*.sbatch slurm/*.sh slurm/config.env "$K/slurm/" 2>/dev/null
[[ -d docs ]] && tarcopy docs "$K/docs"

cat > "$OUT/README.txt" <<EOF
West Africa crop model: scenario ensemble package  (built $(date '+%F %T') on $(hostname))
==========================================================================================
Scenarios   hist-nat (counterfactual, no human forcing, CO2 284.7 ppm)  and  historicalssp245 (factual), MIROC, 50 realizations each
Crops       Maize, Rice, Cassava, PearlMillet, Sorghum; one coefficient set per admin-1 province (4_calibration)
Period      sowing years 1960-2018; Year in every table and raster layer = HARVEST year (Cassava 1961-2019; a few PearlMillet seasons reach 2019)
Grid        0.5 degree, EPSG:4326; yields in kg/ha; yield <= 0 (failed season) is NA in every raster
Weather     MIROC files cleaned before simulation (negative rain removed with the water conserved within +-5 days; days with SRAD <= 0 or
            TMIN > TMAX interpolated); reports in 3_scenario_summaries/weather_cleaning. Originals untouched.

Folders
  1_scenario_rasters   ensemble/<scenario>/ (mean and sd per year, long-term mean), ensemble/difference/ (historical minus hist-nat),
                       realizations/<scenario>/<realization>/ (stack, long-term mean, number of valid years); RASTER_INDEX.csv lists every file
  2_scenario_tables    one compressed grid-year table per scenario, realization and crop (GridID, Year, sim, run_id, region, phenology)
  3_scenario_summaries yield ranges, weather cleaning, audit, job accounting, package_warnings.txt (READ THIS FIRST)
  4_calibration        final coefficients per province and crop and how they were chosen
  5_w5e5_final_run     validation of the final calibration against observations on W5E5 weather
  6_inputs             grid lookup (GridID, lat, lon, admin), shapefile, observations, sowing calendar
  7_code               scripts and job files

Known points
  - Cassava is simulated in hyperarid cells where it cannot grow (near-zero yield); consider a suitability mask for domain statistics.
  - Historical minus hist-nat mixes the CO2 and the climate effect; separating them needs a CO2-swap run.
  - Cassava province Ca_F_004: a few cells lose their last seasons (DSSAT crash on a hyperarid cell); see tables_replaced_by_repair.txt.
EOF

echo "=== 8. manifest"
( echo "bytes,file"; cd "$OUT" && find . -type f -printf '%s,%P\n' | sort -t, -k2 ) > "$OUT/MANIFEST.csv"
echo "    $(( $(wc -l < "$OUT/MANIFEST.csv") - 1 )) files, $(du -sh "$OUT" | cut -f1) in total"
du -sh "$OUT"/*/ 2>/dev/null | sed 's/^/    /'
if (( TAR )); then echo "=== 9. tar.gz"; tar -C "$(dirname "$OUT")" -czf "$OUT.tar.gz" "$(basename "$OUT")" && ls -lh "$OUT.tar.gz" | awk '{print "    "$5"  "$9}'; fi
echo; echo "warnings: $(wc -l < "$WARN") (see $WARN)"; cat "$WARN"
echo "done $(date '+%F %T')"
