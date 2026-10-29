POST-PROCESSING SCRIPTS (R)
===========================
These scripts build the transfer database and rasters from the scenario package. Nothing else from the
modelling code is part of the transfer folder.

Needs R with the packages data.table, R.utils and terra. Run in this order; each one can be restarted.

  00_config.R           paths and labels (edit PKG only if the package is moved)
  01_build_database.R   the 6-column yield database, one CSV per crop and scenario  -> transfer/database, transfer/lookup
  02_build_rasters.R    single-year, stack and mean GeoTIFFs per scenario and gcm      -> transfer/rasters
  03_check_transfer.R   checks (columns, duplicates, equality with the sources, raster values), writes CHECKS.txt and MANIFEST.csv

Command line (from this folder):
  Rscript 01_build_database.R
  Rscript 02_build_rasters.R
  Rscript 03_check_transfer.R
Optional first argument of 01 and 02: comma-separated crops, e.g. Rscript 01_build_database.R Maize,Rice
