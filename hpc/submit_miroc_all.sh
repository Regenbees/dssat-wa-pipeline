#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-20 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_miroc_all.sh
# =============================================================================
# MIROC ENSEMBLE, ONE COMMAND (2026-10-11, cleaning step added 2026-10-13): hist-nat and historicalssp245, all realizations, all crops.
#   1. weather job   audit every file + build the renamed symlink tree (fails on any problem)
#   2. cleaning      ONE array (scenario x realization): cleaned copies of every weather file, because the hist-nat files hold
#                    negative rain on 4.9% of days (DSSAT ends the season at the first one -> zero yield) and a few days with
#                    SRAD = 0 or TMIN > TMAX. Same rule for every scenario. See scripts/miroc_weather_clean.sh.
#   3. simulation    ONE array, starts only when step 2 has succeeded:
#                    tasks = scenarios x realizations x crops (default 2 x 50 x 5 = 500), each simulating every
#                    province with its finalized coefficients for 1960-2018, writing one compressed yield table
#   4. rasters       starts when step 3 has ended: per realization and crop a multi-year stack and mean; per
#                    scenario the ensemble mean and spread; the historical minus hist-nat difference; then a check
#
#   bash slurm/submit_miroc_all.sh [--first=50] [--crops=Maize,Rice,Cassava,PearlMillet,Sorghum]
#                                  [--scenarios=hist-nat,historicalssp245] [--max-parallel=30] [--no-rasters] [--dry-run]
#                                  [--out=results_scen_clean] [--clean-mode=conserve|zero] [--clean-window=5]
#                                  [--max-clean-parallel=10] [--no-clean] [--skip-space-check]
#                                  [--skip-prep] [--also-wait=<jobid>]
#   --skip-prep   the links and the cleaned weather already exist (checked: every folder needs its .clean_done marker): submit only the
#                 simulation array and the rasters.   --also-wait=<jobid>   the raster job also waits for that job.
#                                  [--skip-prep] [--also-wait=<jobid>]   (--skip-prep: links and cleaned weather already exist, submit only the
#                                  simulation array and the rasters; --also-wait: the raster job also waits for that job)
#
#   A small first test:   bash slurm/submit_miroc_all.sh --first=1 --crops=Maize --max-parallel=2
#
# Results:  <out>/<scenario>/<realization>/<Crop>/<Crop>_simulated_grid_year.csv.gz   (yield tables; default out = results_scen_clean,
#           deliberately NOT results_scen: the earlier pilot tables there were made from uncleaned weather and would be skipped as done)
#           <out>/rasters/{realizations,ensemble}/...                                  (GeoTIFFs)
#           $CLEAN_OUT/reports/<scenario>_<realization>.csv                            (what the cleaning changed)
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
FIRST=50; CROPS="Maize,Rice,Cassava,PearlMillet,Sorghum"; SCEN="hist-nat,historicalssp245"; PAR=30; DRY=0; RAST=1; OUTD="results_scen_clean"
CLEAN=1; CMODE=conserve; CWIN=5; CPAR=10; SPACE=1; SKIPPREP=0; ALSO=""
MIROC_SRC="${MIROC_SRC:-/p/projects/climakid/containers/dssat/data/Weather_MIROC_WA}"; MIROC_OUT="${MIROC_OUT:-/p/tmp/ponraj/miroc_weather}"
CLEAN_OUT="${CLEAN_OUT:-/p/tmp/ponraj/miroc_weather_clean}"
for a in "$@"; do
  case "$a" in --first=*) FIRST="${a#*=}" ;; --crops=*) CROPS="${a#*=}" ;; --scenarios=*) SCEN="${a#*=}" ;; --max-parallel=*) PAR="${a#*=}" ;;
    --out=*) OUTD="${a#*=}" ;; --clean-mode=*) CMODE="${a#*=}" ;; --clean-window=*) CWIN="${a#*=}" ;; --max-clean-parallel=*) CPAR="${a#*=}" ;;
    --no-clean) CLEAN=0 ;; --skip-space-check) SPACE=0 ;; --dry-run) DRY=1 ;; --no-rasters) RAST=0 ;;
    --skip-prep) SKIPPREP=1 ;; --also-wait=*) ALSO="${a#*=}" ;; *) echo "unknown option $a"; exit 2 ;; esac
done
[[ "$CMODE" == conserve || "$CMODE" == zero ]] || { echo "ERROR: --clean-mode must be conserve or zero"; exit 2; }
REALS=""; for ((i = 1; i <= FIRST; i++)); do REALS+="${REALS:+,}r${i}i1p1f1"; done
IFS=',' read -ra SL <<< "$SCEN"
SIMLINKS="$MIROC_OUT/links"; [[ "$CLEAN" == 1 ]] && SIMLINKS="$CLEAN_OUT/links"
mkdir -p logs slurm/scenario_manifests
echo "=== MIROC ensemble: scenarios $SCEN | realizations r1..r$FIRST | crops $CROPS | up to $PAR tasks in parallel | rasters: $([[ $RAST == 1 ]] && echo yes || echo no) ==="
echo "    weather used by the simulations: $SIMLINKS $([[ $CLEAN == 1 ]] && echo "(cleaned, mode $CMODE, window $CWIN)" || echo "(RAW, NOT cleaned - hist-nat will fail)") | results: $OUTD"
if [[ "$DRY" == 1 ]]; then
  bash slurm/submit_scenarios.sh --links="$SIMLINKS" --assume-links --scenarios="$SCEN" --first="$FIRST" --crops="$CROPS" --max-parallel="$PAR" --out="$OUTD" --dry-run
  echo "(dry run) would first submit the weather-link job for: $REALS, then $([[ $CLEAN == 1 ]] && echo "the cleaning array of $(( ${#SL[@]} * FIRST )) tasks, then ")the simulation array, then the raster job"; exit 0
fi
if [[ "$SKIPPREP" == 1 ]]; then
  # --skip-prep: the links and the cleaned weather already exist (for example from an earlier full run), so neither job is submitted
  # again. Every folder must carry the marker written by miroc_weather_clean.sh when it finished.
  [[ "$CLEAN" == 1 ]] || { echo "ERROR: --skip-prep needs the cleaned weather (do not combine with --no-clean)"; exit 2; }
  miss=0; for s in "${SL[@]}"; do for ((i = 1; i <= FIRST; i++)); do
    [[ -f "$CLEAN_OUT/links/$s/r${i}i1p1f1/.clean_done" ]] || { (( miss++ == 0 )) && echo "ERROR: first unfinished weather folder: $CLEAN_OUT/links/$s/r${i}i1p1f1 (no .clean_done)"; }
  done; done
  (( miss == 0 )) || { echo "ERROR: $miss weather folder(s) are not cleaned; run without --skip-prep"; exit 1; }
  echo "    --skip-prep: all $(( ${#SL[@]} * FIRST )) cleaned weather folders are finished; links and cleaning are not resubmitted"
fi
if [[ "$CLEAN" == 1 && "$SPACE" == 1 && "$SKIPPREP" == 0 ]]; then
  mkdir -p "$CLEAN_OUT"; need_gb=$(( ${#SL[@]} * FIRST * 2 )); avail_gb=$(( $(df -Pk "$CLEAN_OUT" | awk 'NR == 2 {print $4}') / 1024 / 1024 ))
  echo "    cleaned weather needs about $need_gb GB in $CLEAN_OUT; free there: $avail_gb GB"
  (( avail_gb > need_gb + need_gb / 10 )) || { echo "ERROR: not enough free space for the cleaned weather. Free some space, point CLEAN_OUT elsewhere, or use --skip-space-check"; exit 1; }
fi
fill() { sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" "$1"; }
DEP=""
if [[ "$SKIPPREP" == 1 ]]; then
  echo "1/4 weather link job:   skipped (--skip-prep)"; echo "2/4 cleaning array:     skipped (--skip-prep)"
else
fill slurm/job_miroc_links.sbatch > slurm/.job_miroc_links.tmp
export MIROC_SRC MIROC_OUT MIROC_REALS="$REALS"
JL=$(sbatch --parsable --export=ALL slurm/.job_miroc_links.tmp); rm -f slurm/.job_miroc_links.tmp
echo "1/4 weather link job:   $JL   (logs/miroc_links_${JL}.out)"
DEP="$JL"
if [[ "$CLEAN" == 1 ]]; then
  CMAN="$PWD/slurm/scenario_manifests/clean_$(date +%Y%m%d_%H%M%S)_$$.csv"; : > "$CMAN"
  for s in "${SL[@]}"; do for ((i = 1; i <= FIRST; i++)); do echo "$s,r${i}i1p1f1" >> "$CMAN"; done; done
  NC=$(wc -l < "$CMAN")
  fill slurm/job_miroc_clean.sbatch > slurm/.job_miroc_clean.tmp
  export CLEAN_MANIFEST="$CMAN" CLEAN_OUT CLEAN_MODE="$CMODE" CLEAN_WINDOW="$CWIN"
  JC=$(sbatch --parsable --array=1-"$NC"%"$CPAR" --dependency=afterok:"$JL" --export=ALL slurm/.job_miroc_clean.tmp); rm -f slurm/.job_miroc_clean.tmp
  echo "2/4 cleaning array:     $JC   ($NC tasks, up to $CPAR at once; logs/miroc_clean_${JC}_<task>.out; reports in $CLEAN_OUT/reports)"
  DEP="$JC"
fi
fi   # end of the links + cleaning steps (skipped with --skip-prep)
TXT=$(bash slurm/submit_scenarios.sh --links="$SIMLINKS" --assume-links --after="$DEP" --scenarios="$SCEN" --first="$FIRST" --crops="$CROPS" --max-parallel="$PAR" --out="$OUTD" 2>&1)
echo "$TXT" | sed 's/^/    /'
JA=$(echo "$TXT" | awk '/^submitted job/ {print $3}')
[[ -n "$JA" ]] || { echo "ERROR: the simulation array was not submitted"; exit 1; }
echo "3/4 simulation array:   $JA"
if [[ "$RAST" == 1 ]]; then
  fill slurm/job_scenario_rasters.sbatch > slurm/.job_scenario_rasters.tmp
  export SCEN_OUT="$OUTD"
  JR=$(sbatch --parsable --dependency=afterany:"$JA"${ALSO:+:$ALSO} --export=ALL slurm/.job_scenario_rasters.tmp); rm -f slurm/.job_scenario_rasters.tmp
  echo "4/4 raster job:         $JR   (logs/miroc_rasters_${JR}.out; starts when the simulation array has ended)"
fi
echo; echo "watch: squeue -u \$USER"
echo "cleaning summary when step 2 has finished:  cat $CLEAN_OUT/reports/*.csv | awk -F, 'NR==1 || \$1 != \"scenario\"' | column -s, -t | less -S"
