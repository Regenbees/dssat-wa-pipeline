# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_database/01_build_database.R
# =============================================================================
# 01_build_database.R - the yield database in the agreed table format.
#
# One row per grid cell, harvest year, scenario and gcm, with exactly the columns
#   GridID, Yield, scenario, gcm, crop, year
# Yield is kg/ha (the simulated grain or root yield of the final calibrated model);
# a failed season is written as 0, as simulated (the scenario rasters show it as NA).
#   scenario  w5e5 | historical (= historicalssp245) | hist-nat
#   gcm       w5e5 | miroc6_<realization>, e.g. miroc6_r10i1p1f1
# Output: transfer/database/<Crop>/<Crop>_grid_year_<scenario>.csv  (one file per crop and scenario,
# the same plain-CSV-per-crop layout as the W5E5 run), plus transfer/lookup/grid_lookup.csv.
#
#   Rscript 01_build_database.R [crop1,crop2]      (default: all crops)

suppressMessages(library(data.table))
.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else getwd() })
source(file.path(.sd, "00_config.R"))
args <- commandArgs(trailingOnly = TRUE)
crops <- if (length(args)) strsplit(args[1], ",")[[1]] else CROPS

dir.create(file.path(OUT, "lookup"), recursive = TRUE, showWarnings = FALSE)
lk <- fread(SRC$lookup)
u <- unique(lk[, .(country_shp, region)]); dup_names <- u$region[duplicated(u$region)]
lk[, province_unique := ifelse(region %in% dup_names, paste0(region, " (", country_shp, ")"), region)]
fwrite(lk[, .(GridID, lon, lat, country = country_shp, region, province_unique)], file.path(OUT, "lookup", "grid_lookup.csv"))
log_msg("lookup: %d grid cells", nrow(lk))

# One row per grid cell, gcm and harvest year. A pearl millet season that is long enough to cross
# 31 December (planted late in year Y-1, harvested in Y) can share its harvest year with the season
# planted in year Y. Rule (documented in the README): keep the season planted in the harvest year itself
# (the smaller PDOY + MDAP, i.e. the one that does not cross the year boundary); on a tie keep the higher
# yield. Every removed row is written to database/removed_duplicate_rows.csv.
removed <- list()
finish <- function(dt, crop, scenario) {
  key <- c("GridID", "gcm", "year")
  dt[, .cross := .PDOY + .MDAP]
  setorderv(dt, c(key, ".cross", "Yield"), c(1L, 1L, 1L, 1L, -1L))
  dup <- duplicated(dt, by = key)
  if (any(dup)) {
    kept <- dt[!dup, .(GridID, gcm, year, kept_yield = Yield)]
    r <- merge(dt[dup, .(GridID, gcm, year, removed_yield = Yield, PDOY = .PDOY, MDAP = .MDAP)], kept, by = key)
    r[, `:=`(crop = crop, scenario = scenario)]
    removed[[length(removed) + 1L]] <<- r
    log_msg("%-12s %-10s %d duplicate grid-year rows removed (%d cells)", crop, scenario, sum(dup), uniqueN(r$GridID))
  }
  dt <- dt[!dup]
  dt[, c(".cross", ".PDOY", ".MDAP") := NULL]
  setcolorder(dt, DB_COLUMNS)
  setorder(dt, gcm, GridID, year)
  if (anyDuplicated(dt, by = key) > 0) stop(sprintf("%s %s: duplicates remain", crop, scenario))
  dt
}
write_db <- function(dt, crop, scenario) {
  dir.create(file.path(OUT, "database", crop), recursive = TRUE, showWarnings = FALSE)
  f <- file.path(OUT, "database", crop, sprintf("%s_grid_year_%s.csv", crop, scenario))
  fwrite(dt, f)
  log_msg("%-12s %-10s %9d rows, %2d gcm, %4d grids, years %d-%d -> %s", crop, scenario, nrow(dt), uniqueN(dt$gcm), uniqueN(dt$GridID), min(dt$year), max(dt$year), basename(f))
  data.table(crop = crop, scenario = scenario, rows = nrow(dt), gcms = uniqueN(dt$gcm), grids = uniqueN(dt$GridID), year_min = min(dt$year), year_max = max(dt$year), file = f)
}

summary_rows <- list()
for (crop in crops) {
  # ---- W5E5 final run
  f <- file.path(SRC$w5e5_tables, crop, sprintf("%s_grid_year.csv", crop))
  w <- fread(f, select = c("GridID", "Year", "sim", "PDOY", "MDAP"))
  dt <- data.table(GridID = w$GridID, Yield = round(as.numeric(w$sim), 3), scenario = W5E5_LABEL, gcm = W5E5_LABEL, crop = crop, year = as.integer(w$Year), .PDOY = w$PDOY, .MDAP = w$MDAP)
  summary_rows[[length(summary_rows) + 1L]] <- write_db(finish(dt, crop, W5E5_LABEL), crop, W5E5_LABEL)

  # ---- MIROC scenarios, all realizations
  for (sc in names(SCENARIOS)) {
    reals <- list.dirs(file.path(SRC$tables, sc), recursive = FALSE, full.names = FALSE)
    reals <- reals[order(as.integer(sub("^r([0-9]+)i.*$", "\\1", reals)))]
    parts <- lapply(reals, function(r) {
      g <- file.path(SRC$tables, sc, r, crop, sprintf("%s_simulated_grid_year.csv.gz", crop))
      if (!file.exists(g)) stop("missing table: ", g)
      x <- fread(g, select = c("GridID", "Year", "sim", "PDOY", "MDAP"))
      data.table(GridID = x$GridID, Yield = round(as.numeric(x$sim), 3), scenario = SCENARIOS[[sc]], gcm = paste0(GCM_PREFIX, r), crop = crop, year = as.integer(x$Year), .PDOY = x$PDOY, .MDAP = x$MDAP)
    })
    dt <- rbindlist(parts)
    summary_rows[[length(summary_rows) + 1L]] <- write_db(finish(dt, crop, SCENARIOS[[sc]]), crop, SCENARIOS[[sc]])
    rm(parts, dt); invisible(gc())
  }
}
s <- rbindlist(summary_rows)
sf <- file.path(OUT, "database", "database_summary.csv")
if (file.exists(sf)) { o <- fread(sf); s <- rbind(o[!crop %in% crops], s) }          # keep rows of crops not rebuilt now
setorder(s, crop, scenario); fwrite(s, sf)
rf <- file.path(OUT, "database", "removed_duplicate_rows.csv")
rm_new <- if (length(removed)) rbindlist(removed) else data.table()
if (file.exists(rf)) { o <- fread(rf); if (nrow(o)) rm_new <- rbind(o[!crop %in% crops], rm_new, fill = TRUE) }
if (nrow(rm_new)) fwrite(rm_new, rf) else fwrite(data.table(crop = character(), scenario = character(), gcm = character(), GridID = character(), year = integer()), rf)
log_msg("done: %d files, %d rows in total; %d duplicate rows removed in this run", nrow(s[crop %in% crops]), sum(s[crop %in% crops]$rows), if (length(removed)) sum(vapply(removed, nrow, 0L)) else 0L)
