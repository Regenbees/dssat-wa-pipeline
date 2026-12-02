DSSAT WEST AFRICA RUN PACKAGE
=============================
Prepared by Ponraj. Everything needed to run the West Africa DSSAT simulations again: the DSSAT executable, the experiment files
(FileX) of every simulation for all 2,359 grid cells, the cultivar files, the soil file and the weather files.
You can run the simulations as they are, or replace the FileX or the weather files with your own and run again.


1  WHAT IS IN THE FOLDER
------------------------
  README.txt              this file
  run_dssat.sh            runs DSSAT on one folder of FileX (one crop, one simulation)
  run_all.sh              runs many folders, several at the same time
  dssat/                  DSSAT 4.8.5 for Linux (dscsm048), its setup files (DSSATPRO.template, MODEL.ERR), its data folders
                          (genotype .ECO/.SPE and code files) and lib/ with the Fortran libraries it needs
  soil/WA.SOL             soil profiles of all grid cells
  weather/W5E5/           observed weather (W5E5), one file per grid cell, <GridID>7941.WTH, 1979 to 2019
  weather/MIROC6_<scenario>_<realization>/
                          climate-model weather (MIROC6), <GridID>6061.WTH, 1960 to 2020; scenario historical (factual) or
                          hist-nat (counterfactual, natural forcing only)
  simulations/            the FileX, one folder per crop and simulation (see 2)
  CONTENTS.csv            every simulation folder with its crop, number of FileX, grid cells and provinces
  outputs/                made by the run scripts: the DSSAT output of each run, same paths as in simulations/


2  THE SIMULATION FOLDERS
-------------------------
  simulations/<sowing type>/<simulation>/<weather>/<Crop>/

  <sowing type>   A_fixed_sowing_date       one calibrated sowing date per province
                  B_automatic_sowing_date   DSSAT sows when the soil is moist enough, inside a window (best setting per grid cell)
  <simulation>    standard                  calibrated management (the baseline)
                  historicalLowCO2          as standard, CO2 held at 284 ppm (MIROC6 historical weather only)
                  adapt_irr                 supplemental irrigation
                  adapt_fert_L2             nitrogen level L2 (maize 45, sorghum and pearl millet 40, rice and cassava 60 kg N/ha)
                  adapt_both_L2             irrigation and nitrogen L2 together
                  sow_m20, sow_m10, sow_p10, sow_p20   sowing date 20 or 10 days earlier (m) or later (p) than calibrated
                  adapt_sowing              automatic sowing with the highest-yield setting per grid cell
                  1_calibration_window_fao_18_settings/<Crop>/<setting>/
                                            the 18 sowing-window settings tried for the automatic sowing,
                                            d<depth cm>_t<soil water %>_h<half window days>_p<shift days>
  <weather>       w5e5_1979-2017            to run with weather/W5E5
                  miroc6_1960-2018          to run with any weather/MIROC6_... folder (the same FileX serve every realization and
                                            both scenarios; only the weather folder differs)
  <Crop>          Maize, Rice, Sorghum, PearlMillet, Cassava

  Each crop folder holds:
  CAL<cr>001.SNX, CAL<cr>002.SNX ...  the FileX: all grid cells of the crop, 99 cells per file (2,359 cells = 24 files; DSSAT
                                      allows at most 99 treatments in one FileX). One treatment = one grid cell, simulated every year
                                      (39 seasons for W5E5, 59 for MIROC6). <cr> = MZ maize, RI rice, SG sorghum, ML pearl millet,
                                      CS cassava.
  <model>048.CUL                      the cultivar file: one cultivar per province, code <cr><number> (e.g. MZ0001), with the
                                      coefficients calibrated for that province. Every grid cell uses the cultivar of its own province.
  DSSBatch.v48                        the list of all treatments of all FileX; one DSSAT command runs the whole crop
  FILEX_INDEX.csv                     one row per treatment: FileX, TRNO, GridID, weather station, province, cultivar code
  CULTIVARS.csv                       province -> cultivar code


3  COPY THE PACKAGE
-------------------
  On the PIK cluster it is at  <PROJECT_DIR>/DSSAT_WA_run_package  (and as one file, DSSAT_WA_run_package.zip).
  Colleagues of the climakid group can use it there directly, or copy it:
      cp -r <PROJECT_DIR>/DSSAT_WA_run_package  <your scratch folder>/
  To your own computer (run this on your computer, not on the cluster):
      rsync -av --partial <your user>@<cluster login address>:<PROJECT_DIR>/DSSAT_WA_run_package.zip  .
      unzip DSSAT_WA_run_package.zip
  (scp works the same way:  scp <your user>@<cluster login address>:<PROJECT_DIR>/DSSAT_WA_run_package.zip .)
  The scripts and the DSSAT executable are for Linux. On Windows or macOS see 7.


4  RUN
------
  cd DSSAT_WA_run_package

  One crop of one simulation (W5E5 weather):
      bash run_dssat.sh simulations/A_fixed_sowing_date/standard/w5e5_1979-2017/Maize

  The same with MIROC6 weather (give the weather folder):
      bash run_dssat.sh simulations/A_fixed_sowing_date/standard/miroc6_1960-2018/Maize --weather=weather/MIROC6_historical_r1i1p1f1

  Many at once (8 at the same time):
      bash run_all.sh --match=A_fixed_sowing_date/standard/w5e5 -j 8          all five crops of the fixed-date baseline
      bash run_all.sh --match=w5e5 -j 16                                      every W5E5 simulation
      bash run_all.sh --match=miroc6 --weather=weather/MIROC6_hist-nat_r1i1p1f1 -j 16
      bash run_all.sh --match=Maize --list                                    only show which folders would run

  On the PIK cluster, run it as a job, not on the login node, e.g.:
      sbatch --qos=short --time=12:00:00 --cpus-per-task=16 --mem=32G --account=<your account> \
             --wrap="module load gcc/15.2.0; bash run_all.sh --match=w5e5 -j 16"

  Time: about 15 to 40 minutes per crop folder on one core (cassava is the slowest: its season lasts a year).


5  OUTPUT
---------
  outputs/<same path as the simulation folder>/            (MIROC6: one more level, the name of the weather folder)
      Summary.OUT          one row per grid cell and season: TNAM = GridID, PDAT sowing date, HDAT harvest date,
                           HWAM yield (kg/ha dry matter; cassava fresh roots), and the other DSSAT summary variables
      dssat_console.log    what DSSAT printed;  ERROR.OUT / WARNING.OUT  if DSSAT wrote them
  Join Summary.OUT to FILEX_INDEX.csv by FileX name and TRNO (or simply by TNAM = GridID) to know the province of every row.
  The project's own results come from exactly these files: a run of this package gives the same yields.


6  RUN YOUR OWN FILEX OR WEATHER
--------------------------------
  Your own weather, same FileX:
      Put your .WTH files in a folder, named exactly as the FileX expect: <GridID>7941.WTH for the w5e5 FileX,
      <GridID>6061.WTH for the miroc6 FileX (the first 4 letters = the GridID, then the first year YY and the number of years NN),
      covering the simulated years plus 2 years (W5E5 FileX 1979 to 2019, MIROC6 FileX 1960 to 2020). Then:
      bash run_dssat.sh simulations/A_fixed_sowing_date/standard/w5e5_1979-2017/Maize --weather=/path/to/my_weather --out=outputs/my_run
      Weather for other years: the years are set in each FileX (SIMULATION CONTROLS: NYERS, SDATE; PLANTING: PDATE), so change them
      there as well, or name your files to match.

  Your own FileX:
      Copy a crop folder (so the original stays as it is), change or replace the .SNX files, and run the copy:
      cp -r simulations/A_fixed_sowing_date/standard/w5e5_1979-2017/Maize my_maize
      (edit my_maize/*.SNX, e.g. planting date, fertilizer, irrigation, cultivar code; or put your own FileX there)
      rm my_maize/DSSBatch.v48        only if you added or removed FileX or treatments: run_dssat.sh then lists them all again
      bash run_dssat.sh my_maize
      The .CUL in the folder must hold every cultivar code your FileX use, and the soil profiles must be in soil/WA.SOL (or put
      your own .SOL file in the folder). The FileX name must be 8 characters plus .SNX (CALMZ001.SNX), as DSSAT requires.

  Your own cultivar coefficients: edit the .CUL of your copy (fixed-width columns; keep every value in its column).


7  WINDOWS OR macOS
-------------------
  The executable in dssat/ is for Linux. With a DSSAT 4.8 installed on your computer (https://dssat.net):
  make a working folder and copy into it, from one crop folder: all .SNX, the .CUL and DSSBatch.v48; soil/WA.SOL; and the weather
  files the FileX use (all files of weather/W5E5 for a w5e5 folder). Then, in that folder:
      Windows:  C:\DSSAT48\DSCSM048.EXE N DSSBatch.v48
      macOS/Linux with your own build:  /path/to/dscsm048 N DSSBatch.v48      (with that build's DSSATPRO file in the folder)
  On Linux you can also use run_dssat.sh with your own DSSAT:  bash run_dssat.sh <folder> --dssat=/path/to/dscsm048


8  GOOD TO KNOW
---------------
  - The cultivar coefficients are the final calibration (rice: the recalibrated rice).
  - Automatic sowing (B_...): every season starts 50 days before the sowing window opens (on 1 January if the window opens before
    day 51), so the soil water is simulated before sowing. Cassava and irrigated rice cells keep the fixed date.
  - Irrigation and nitrogen are part of each FileX (IRRIGATION, FERTILIZERS sections); CO2 284 ppm is in ENVIRONMENT MODIFICATIONS.
  - If DSSAT stops with a path error, move the package to a shorter path (DSSAT limits the length of its file paths).
