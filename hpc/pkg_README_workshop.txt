DSSAT WEST AFRICA: WORKSHOP SAMPLE
==================================
Prepared by Ponraj. One ready-to-run DSSAT setup for West Africa: 2,359 grid cells, five crops, observed weather (W5E5) 1979 to 2017,
calibrated cultivars per province, fixed sowing dates. Run it as it is, then change the FileX or the weather and run again.


WHAT IS IN THE FOLDER
---------------------
  run_dssat.sh            runs DSSAT on one crop folder
  run_all.sh              runs several crop folders at the same time
  dssat/                  DSSAT 4.8.5 for Linux and its setup files (nothing to change here)
  soil/WA.SOL             soil profiles of all grid cells
  weather/W5E5/           one weather file per grid cell, <GridID>7941.WTH, 1979 to 2019
  simulations/A_fixed_sowing_date/standard/w5e5_1979-2017/<Crop>/      Crop = Maize, Rice, Sorghum, PearlMillet, Cassava
      CAL<cr>001.SNX ... CAL<cr>024.SNX   the FileX (experiment files): 99 grid cells each, one treatment = one grid cell,
                                          simulated for 39 seasons. <cr> = MZ maize, RI rice, SG sorghum, ML pearl millet, CS cassava
      <model>048.CUL                      cultivar file: one cultivar per province (MZ0001, MZ0002 ...), every grid cell uses the
                                          cultivar of its own province
      DSSBatch.v48                        list of all treatments, so one DSSAT command runs the whole crop
      FILEX_INDEX.csv                     which grid cell, province and cultivar each treatment (FileX + TRNO) is
      CULTIVARS.csv                       province -> cultivar code
  TEST_RESULT.csv         check made when the folder was built: these files reproduce the project's yields


STEP 1  COPY THE FOLDER TO YOUR OWN SPACE
-----------------------------------------
      cp -r <this folder> /p/tmp/$USER/DSSAT_WA_workshop
      cd /p/tmp/$USER/DSSAT_WA_workshop


STEP 2  RUN ONE CROP
--------------------
  Not on the login node: ask for one core first, then run (about 15 to 40 minutes; cassava is the slowest).
      srun --qos=short --time=02:00:00 --cpus-per-task=1 --mem=4G --account=<your account> --pty bash
      bash run_dssat.sh simulations/A_fixed_sowing_date/standard/w5e5_1979-2017/Maize

  All five crops at once, as a batch job:
      sbatch --qos=short --time=03:00:00 --cpus-per-task=5 --mem=8G --account=<your account> --wrap="bash run_all.sh -j 5"


STEP 3  LOOK AT THE RESULT
--------------------------
  outputs/A_fixed_sowing_date/standard/w5e5_1979-2017/Maize/
      Summary.OUT          one row per grid cell and season: TNAM = GridID, PDAT sowing date, HDAT harvest date,
                           HWAM yield in kg/ha (cassava: fresh roots), and the other DSSAT summary variables
      dssat_console.log    what DSSAT printed (ERROR.OUT / WARNING.OUT if DSSAT wrote them)
  Quick look:  head -5 outputs/A_fixed_sowing_date/standard/w5e5_1979-2017/Maize/Summary.OUT


STEP 4  CHANGE THE FILEX AND RUN AGAIN
--------------------------------------
  Work on a copy, so the original stays as it is:
      cp -r simulations/A_fixed_sowing_date/standard/w5e5_1979-2017/Maize my_maize
  Edit my_maize/*.SNX with any text editor (keep the fixed-width columns), for example:
      *PLANTING DETAILS          PDATE  sowing date (YYDDD), PPOP plant population
      *FERTILIZERS (INORGANIC)   FAMN   nitrogen in kg N/ha, FDATE days after planting
      *IRRIGATION ...            irrigation events
      *SIMULATION CONTROLS       NYERS  number of seasons, SDATE start date
      *CULTIVARS                 INGENO cultivar code (must exist in the .CUL of the folder)
  Or put your own FileX in the folder (name: 8 characters + .SNX, e.g. MYTEST01.SNX).
  If you added or removed FileX or treatments, delete my_maize/DSSBatch.v48: run_dssat.sh then lists every treatment again.
      bash run_dssat.sh my_maize                      output in my_maize/output/


STEP 5  USE OTHER WEATHER
-------------------------
  Put your weather files in one folder, named as the FileX expect: <GridID>7941.WTH (4 letters GridID, then 79 = first year,
  41 = number of years), covering 1979 to 2019. Then:
      bash run_dssat.sh simulations/A_fixed_sowing_date/standard/w5e5_1979-2017/Maize --weather=/path/to/my_weather --out=outputs/maize_my_weather
  Files with other names or years: change WSTA in *FIELDS and the years in *SIMULATION CONTROLS and *PLANTING DETAILS of the FileX to
  match (in a copy, as in step 4).


HELP
----
  bash run_dssat.sh --help        all options (--weather, --out, --force to run again into the same output folder)
  "missing weather file"          the FileX names a station (WSTA) that is not in the weather folder
  no Summary.OUT                  read dssat_console.log and ERROR.OUT in the output folder
