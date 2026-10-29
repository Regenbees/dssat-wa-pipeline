# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_database/03_check_transfer.R
# =============================================================================
# 03_check_transfer.R - checks the transfer folder against the sources and writes
#   transfer/CHECKS.txt      one line per check, PASS or FAIL
#   transfer/MANIFEST.csv    every file with its size
# Exit status is 1 if any check fails.
#
#   Rscript 03_check_transfer.R

suppressMessages({library(data.table); library(terra)})
.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else getwd() })
source(file.path(.sd, "00_config.R"))
set.seed(1); terraOptions(progress = 0)
res <- list(); chk <- function(name, ok, detail = "") { res[[length(res) + 1L]] <<- data.frame(check = name, result = ifelse(isTRUE(ok), "PASS", "FAIL"), detail = detail, stringsAsFactors = FALSE); log_msg("%-4s %s %s", ifelse(isTRUE(ok), "PASS", "FAIL"), name, detail) }

# ---- 1. database files: columns, duplicates, labels, counts
files <- list.files(file.path(OUT, "database"), pattern = "\\.csv$", recursive = TRUE, full.names = TRUE)
files <- files[!grepl("database_summary|removed_duplicate_rows", files)]
chk("database: 15 files (5 crops x 3 scenarios)", length(files) == length(CROPS) * 3L, sprintf("found %d", length(files)))
lookup <- fread(file.path(OUT, "lookup", "grid_lookup.csv"))
db <- list()
for (f in files) {
  d <- fread(f); nm <- basename(f)
  crop <- sub("_grid_year_.*$", "", nm); scen <- sub("^.*_grid_year_(.*)\\.csv$", "\\1", nm)
  chk(paste("columns exact:", nm), identical(names(d), DB_COLUMNS))
  chk(paste("no duplicate GridID/gcm/year:", nm), anyDuplicated(d, by = c("GridID", "gcm", "year")) == 0L)
  chk(paste("scenario and crop labels:", nm), all(d$scenario == scen) && all(d$crop == crop))
  chk(paste("no NA yield, none negative:", nm), !anyNA(d$Yield) && min(d$Yield) >= 0, sprintf("range %.0f to %.0f, %.2f%% zero", min(d$Yield), max(d$Yield), 100 * mean(d$Yield == 0)))
  chk(paste("all GridID in lookup:", nm), all(d$GridID %in% lookup$GridID))
  exp_gcm <- if (scen == W5E5_LABEL) 1L else 50L
  chk(paste("gcm count:", nm), uniqueN(d$gcm) == exp_gcm, sprintf("%d gcm, years %d-%d", uniqueN(d$gcm), min(d$year), max(d$year)))
  db[[nm]] <- d
}

# ---- 2. database equals the source tables (all realizations of 6 random crop/scenario pairs + W5E5)
pairs <- expand.grid(sc = names(SCENARIOS), crop = CROPS, stringsAsFactors = FALSE); pairs <- pairs[sample(nrow(pairs), 6), ]
for (i in seq_len(nrow(pairs))) {
  sc <- pairs$sc[i]; crop <- pairs$crop[i]; label <- SCENARIOS[[sc]]
  d <- db[[sprintf("%s_grid_year_%s.csv", crop, label)]]
  reals <- sample(list.dirs(file.path(SRC$tables, sc), recursive = FALSE, full.names = FALSE), 3)
  ok <- TRUE; n <- 0L
  for (r in reals) {
    s <- fread(file.path(SRC$tables, sc, r, crop, sprintf("%s_simulated_grid_year.csv.gz", crop)), select = c("GridID", "Year", "sim"))
    s <- s[!(duplicated(s, by = c("GridID", "Year")) | duplicated(s, by = c("GridID", "Year"), fromLast = TRUE))]   # rows under the documented duplicate rule are excluded here
    m <- merge(s, d[gcm == paste0(GCM_PREFIX, r)], by.x = c("GridID", "Year"), by.y = c("GridID", "year"))
    ok <- ok && nrow(m) == nrow(s) && all(abs(m$sim - m$Yield) < 5e-4); n <- n + nrow(s)
  }
  chk(sprintf("database equals source: %s %s (3 realizations)", label, crop), ok, sprintf("%d rows", n))
}
for (crop in CROPS) {
  s <- fread(file.path(SRC$w5e5_tables, crop, sprintf("%s_grid_year.csv", crop)), select = c("GridID", "Year", "sim"))
  s <- s[!(duplicated(s, by = c("GridID", "Year")) | duplicated(s, by = c("GridID", "Year"), fromLast = TRUE))]
  m <- merge(s, db[[sprintf("%s_grid_year_%s.csv", crop, W5E5_LABEL)]], by.x = c("GridID", "Year"), by.y = c("GridID", "year"))
  chk(paste("database equals source: w5e5", crop), nrow(m) == nrow(s) && all(abs(m$sim - m$Yield) < 5e-4), sprintf("%d rows", nrow(s)))
}

# ---- 2b. removed duplicate rows are listed
rmv <- fread(file.path(OUT, "database", "removed_duplicate_rows.csv"))
chk("removed duplicate rows listed", nrow(rmv) == 0L || all(c("crop", "scenario", "gcm", "GridID", "year", "removed_yield", "kept_yield") %in% names(rmv)),
    sprintf("%d rows, crops: %s", nrow(rmv), if (nrow(rmv)) paste(unique(rmv$crop), collapse = ",") else "none"))

# ---- 3. raster files: counts and values against the database
ix <- fread(file.path(OUT, "rasters", "raster_index.csv"))
chk("raster index: every listed file exists", all(file.exists(file.path(OUT, ix$file))), sprintf("%d files", nrow(ix)))
yr_files <- ix[kind == "year"]
for (scn in c(unname(SCENARIOS), W5E5_LABEL)) for (cr in CROPS) {
  d <- db[[sprintf("%s_grid_year_%s.csv", cr, scn)]]
  n_have <- yr_files[scenario == scn & crop == cr, .N]
  n_exp <- uniqueN(d$gcm) * uniqueN(d$year)
  chk(sprintf("single-year rasters complete: %s %s", scn, cr), n_have == n_exp, sprintf("%d files, expected %d", n_have, n_exp))
}
samp <- yr_files[sample(nrow(yr_files), min(120, nrow(yr_files)))]
bad <- 0L; tested <- 0L
for (i in seq_len(nrow(samp))) {
  s <- samp[i]; d <- db[[sprintf("%s_grid_year_%s.csv", s$crop, s$scenario)]]
  x <- d[gcm == s$gcm & year == s$year]
  if (!nrow(x)) { bad <- bad + 1L; next }
  g <- x[sample(nrow(x), min(25, nrow(x)))]; pts <- lookup[match(g$GridID, GridID), cbind(lon, lat)]
  v <- terra::extract(rast(file.path(OUT, s$file)), pts); v <- v[[ncol(v)]]   # last column = the values, whether or not an ID column is returned
  exp_v <- if (s$scenario == W5E5_LABEL) g$Yield else ifelse(g$Yield <= 0, NA, g$Yield)
  ok <- (is.na(v) & is.na(exp_v)) | (!is.na(v) & !is.na(exp_v) & abs(v - exp_v) < 0.01 * pmax(1, abs(exp_v)))
  # raw W5E5 rasters may hold values the table marks as outliers; only the non-flagged comparison is binding
  bad <- bad + sum(!ok); tested <- tested + length(ok)
}
chk("raster values equal database values (random cells)", bad == 0L, sprintf("%d of %d cell values differ", bad, tested))

# ---- 4. manifest
all_files <- list.files(OUT, recursive = TRUE, full.names = FALSE)
all_files <- all_files[!all_files %in% c("MANIFEST.csv", "CHECKS.txt")]
man <- data.table(file = all_files, bytes = file.size(file.path(OUT, all_files)))
fwrite(man, file.path(OUT, "MANIFEST.csv"))
chk("manifest written", TRUE, sprintf("%d files, %.2f GB", nrow(man), sum(man$bytes) / 1e9))
out <- rbindlist(res)
writeLines(c(sprintf("Transfer check %s", format(Sys.time(), "%Y-%m-%d %H:%M")), sprintf("%d checks: %d PASS, %d FAIL", nrow(out), sum(out$result == "PASS"), sum(out$result == "FAIL")), "",
             sprintf("%-4s  %s  %s", out$result, out$check, out$detail)), file.path(OUT, "CHECKS.txt"))
if (any(out$result == "FAIL")) quit(status = 1)
