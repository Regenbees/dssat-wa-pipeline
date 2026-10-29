# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-19 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/39_run_calibration.R
# =============================================================================
# Run calibration rows from each crop's database and build the VALIDATION
# MATRICES at grid, country and region level.
#
# For each selected run_id it:
#   1. writes that row's genetic coefficients into a private copy of the crop's
#      .CUL as one new cultivar;
#   2. scales every grid's ISIMIP N by fert_factor (-30% / base / +30%);
#   3. sets each grid's sowing date to min(first_doy + sow_offset, last_doy)
#      (PLANT=R, so the date is explicit);
#   4. builds the .SNX chunks, runs them in parallel, reads Summary.OUT;
#   5. matches simulated to observed yield by GridID x Year and computes
#      R2, r, d, MAE, RMSE, nRMSE, NSE, PBIAS at GRID, COUNTRY and REGION level,
#      plus mean phenology (EDAP/ADAP/MDAP/EM2MAT/NDCH).
#
# Writes, per crop:
#   Outputs/calibration/results/<crop>_metrics_grid.csv
#                              /<crop>_metrics_country.csv
#                              /<crop>_metrics_region.csv
#                              /<crop>_calibration_db_filled.csv
#
#   Rscript scripts/39_run_calibration.R [n_runs] [crops] [workers]

suppressMessages({library(parallel)})
# OneDrive can hold a lock on a file we are overwriting ("cannot open the
# connection"), which would abort the whole loop after the DSSAT work is already
# done. Write via a temp file and retry, and never let a failed write kill the run.
safe_write_csv <- function(x, path, tries = 5) {
  for (k in seq_len(tries)) {
    ok <- tryCatch({ tmp <- paste0(path, ".tmp")
      utils::write.csv(x, tmp, row.names = FALSE)
      if (file.exists(path)) try(file.remove(path), silent = TRUE)
      file.rename(tmp, path) }, error = function(e) FALSE)
    if (isTRUE(ok)) return(invisible(path))
    Sys.sleep(2)
  }
  warning("could not write ", path); invisible(NULL)
}
args <- commandArgs(trailingOnly = TRUE)
NRUN <- if (length(args) >= 1) as.integer(args[1]) else 2L
ONLY <- if (length(args) >= 2 && nzchar(args[2])) strsplit(args[2], ",")[[1]] else NULL
W    <- if (length(args) >= 3) as.integer(args[3]) else max(1L, parallel::detectCores() - 4L)

this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, "..")); repo <- normalizePath(file.path(root, ".."))
source(file.path(root, "R", "pipeline.R")); load_autocal(file.path(root, "R"))
registry <- load_crops(file.path(root, "config", "crops.csv"))

CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)
EXE <- "C:/DSSAT48/DSCSM048.EXE"
Y0 <- 1979L; Y1 <- 2019L; CHUNK <- 99L
cal_dir <- file.path(repo, "Outputs", "calibration")
res_dir <- file.path(cal_dir, "results"); dir.create(res_dir, recursive = TRUE, showWarnings = FALSE)
work_root <- file.path(repo, "Outputs", "calib_runs")
wdir <- file.path(repo, "Weather", "W5E5")
sol  <- file.path(repo, "Soil_DSSAT", "WAF.SOL")
ic   <- utils::read.csv(file.path(repo, "Soil_DSSAT", "initial_conditions_layers.csv"),
                        stringsAsFactors = FALSE)
win  <- utils::read.csv(file.path(repo, "sowing_window_combined.csv"), stringsAsFactors = FALSE)

# observed yields, restricted to the simulated period
# DE-DUPLICATED observations (script 40): one record per GridID x Year x Crop by
# source priority. The raw file holds up to 4 conflicting records per grid-year,
# which would weight those grid-years 2-4x in every metric.
ded_f <- file.path(cal_dir, "observations_dedup.csv")
obs <- utils::read.csv(if (file.exists(ded_f)) ded_f else
         file.path(repo, "Obs_data", "Combined_Country_harvst_spam_WA.csv"),
         stringsAsFactors = FALSE)
obs <- obs[obs$Year >= Y0 & obs$Year <= Y1 & is.finite(obs$yield), ]
# grid -> subnational admin-1 ("region") and country, from the shapefile
adm <- utils::read.csv(file.path(cal_dir, "grid_admin_lookup.csv"), stringsAsFactors = FALSE)
OBS_CROP <- c(Maize = "Maize", Rice = "Rice", Cassava = "Cassava",
              PearlMillet = "Millet", Sorghum = "Sorghum")

metrics_of <- function(sim, ob) {
  m <- compute_all_metrics(sim, ob)
  c(n = sum(is.finite(sim) & is.finite(ob)),
    R2 = unname(m["r2"]), r = unname(m["r"]), d = unname(m["d_index"]),
    MAE = unname(m["mae"]), RMSE = unname(m["rmse"]),
    nRMSE = unname(m["nrmse"]), NSE = unname(m["nse"]), PBIAS = unname(m["pbias"]))
}

run_chunk <- function(j) {
  d <- j$dir; dir.create(d, recursive = TRUE, showWarnings = FALSE)
  unlink(list.files(d, full.names = TRUE))
  file.copy(j$snx, d); file.copy(j$cul, d); if (file.exists(j$sol)) file.copy(j$sol, file.path(d, "WA.SOL"))
  ln <- readLines(j$snx, warn = FALSE)
  i <- grep("@L ID_FIELD", ln)[1]; k <- grep("^@L", ln); k <- k[k > i][1]
  ws <- unique(stats::na.omit(vapply(strsplit(trimws(ln[(i + 1):(k - 1)]), "\\s+"),
    function(x) if (length(x) >= 3) x[3] else NA_character_, "")))
  file.copy(file.path(j$wdir, paste0(ws, ".WTH")), d)
  it <- grep("^\\*TREATMENTS", ln)[1]; jt <- grep("^\\*", ln); jt <- jt[jt > it][1]
  ntrt <- sum(grepl("^\\s*[0-9]+\\s", ln[(it + 2):(jt - 1)]))
  bl <- c("$BATCH", "", paste0("@FILEX", strrep(" ", 88), "TRTNO     RP     SQ     OP     CO"))
  for (t in seq_len(ntrt))
    bl <- c(bl, sprintf("%-89s%7d%7d%7d%7d%7d", basename(j$snx), t, 1L, 0L, 0L, 0L))
  writeLines(bl, file.path(d, "DSSBatch.v48"))
  old <- setwd(d); on.exit(setwd(old), add = TRUE)
  system2(j$exe, c("N", "DSSBatch.v48"), stdout = FALSE, stderr = FALSE)
  if (!file.exists("Summary.OUT")) return(NULL)
  unlink(setdiff(list.files(d, full.names = TRUE), file.path(d, "Summary.OUT")), recursive = TRUE)
  d
}

for (crop in CROPS) {
  db_f <- file.path(cal_dir, sprintf("%s_calibration_db.csv", crop))
  if (!file.exists(db_f)) { message("no database for ", crop); next }
  db <- utils::read.csv(db_f, stringsAsFactors = FALSE)
  meta <- remap_dssat_paths(crop_meta(registry, crop), "C:/DSSAT48")
  yc <- db$yield_col[1]
  # coefficient columns sit between cultivar_name and fert_level
  pars <- names(db)[(which(names(db) == "cultivar_name") + 1):(which(names(db) == "fert_level") - 1)]
  wv <- win[win$crop == crop, ]
  ov <- obs[obs$Crop == OBS_CROP[[crop]], c("GridID", "Year", "yield", "country")]

  sel <- utils::head(seq_len(nrow(db)), NRUN)
  message(sprintf("\n=== %s: %d run(s) | yield=%s | coefs: %s ===",
                  crop, length(sel), yc, paste(pars, collapse = ",")))
  grid_all <- list(); ctry_all <- list(); reg_all <- list(); yr_all <- list()

  for (ri in sel) {
    row <- db[ri, ]
    rid <- row$run_id
    rundir <- file.path(work_root, crop, rid)
    dir.create(rundir, recursive = TRUE, showWarnings = FALSE)

    # 1. this row's coefficients -> a private .CUL
    cul <- file.path(rundir, basename(meta$cultivar_file))
    coefs <- vapply(pars, function(p) as.numeric(row[[p]]), numeric(1))
    write_cultivar_to_cul(meta$cultivar_file, coefs, cul, code = "CAL001",
                          name = substr(paste0("CAL ", rid), 1, 16))

    # 2. grid database, with this row's fertiliser and sowing date
    gdb <- assemble_grid_db(file.path(repo, "project", crop), crop, "CAL001", Y0)
    gdb$fert_n <- suppressWarnings(as.numeric(gdb$fert_n)) * row$fert_factor
    i <- match(gdb$grid_id, wv$GridID)
    pdoy <- pmin(wv$first_doy[i] + row$sow_offset, wv$last_doy[i])
    pdoy[!is.finite(pdoy)] <- suppressWarnings(
      as.integer(substr(gdb$plant_date[!is.finite(pdoy)], 5, 7)))
    gdb$plant_date <- sprintf("%04d%03d", Y0, as.integer(pdoy))

    # 3. build the chunks
    snx_dir <- file.path(rundir, "snx"); dir.create(snx_dir, showWarnings = FALSE)
    idx <- split(seq_len(nrow(gdb)), ceiling(seq_len(nrow(gdb)) / CHUNK))
    jobs <- list()
    for (k in seq_along(idx)) {
      f <- file.path(snx_dir, sprintf("GRID%s%02d.SNX", toupper(meta$cr), k))
      build_filex(meta, gdb[idx[[k]], ], f, nyers = Y1 - Y0 + 1L, start_year = Y0,
                  ic_layers = ic)
      jobs[[k]] <- list(snx = f, cul = cul, sol = sol, wdir = wdir, exe = EXE,
                        dir = file.path(rundir, sprintf("c%02d", k)))
    }

    t0 <- Sys.time()
    cl <- makeCluster(min(W, length(jobs)))
    # the workers are fresh R sessions: run_chunk must be exported or every job
    # silently errors into the tryCatch and returns NULL
    clusterExport(cl, "run_chunk", envir = environment())
    outs <- parLapplyLB(cl, jobs, function(j) tryCatch(run_chunk(j), error = function(e) NULL))
    stopCluster(cl)
    mins <- round(as.numeric(difftime(Sys.time(), t0, units = "mins")), 1)

    # 4. collect the simulations
    ds <- unlist(outs)
    s <- if (!length(ds)) NULL else do.call(rbind, lapply(ds, function(p) {
      x <- tryCatch(read_summary(p), error = function(e) NULL); if (is.null(x)) return(NULL)
      tn <- names(x)[startsWith(names(x), "TNAM")][1]
      x <- add_phenology(x)
      data.frame(GridID = trimws(x[[tn]]),
                 Year = suppressWarnings(as.integer(substr(sprintf("%07d",
                          as.integer(x$PDAT)), 1, 4))),
                 sim = suppressWarnings(as.numeric(x[[yc]])),
                 PDOY = x$PDOY, EDAP = x$EDAP, ADAP = x$ADAP, MDAP = x$MDAP,
                 EM2MAT = x$EM2MAT, NDCH = suppressWarnings(as.numeric(x$NDCH)),
                 stringsAsFactors = FALSE) }))
    if (is.null(s)) { message(sprintf("  %s FAILED", rid)); db$status[ri] <- "failed"; next }
    s <- s[is.finite(s$sim) & s$sim >= 0, ]

    # 5. match to observed and score at three levels
    m <- merge(s, ov, by = c("GridID", "Year"))
    i <- match(m$GridID, adm$GridID)
    m$region <- adm$region[i]                 # admin-1 (NAME_1), 167 units
    m$country_shp <- adm$country_shp[i]
    if (!nrow(m)) { message(sprintf("  %s no obs overlap", rid)); db$status[ri] <- "no_obs"; next }

    # INTERANNUAL variability: phenology mean AND sd/cv across the years of each
    # group, plus the year-by-year record so the variability can be plotted.
    yr_all[[rid]] <- data.frame(run_id = rid, crop = crop,
      m[, c("GridID", "Year", "region", "country")], sim = m$sim, obs = m$yield,
      PDOY = m$PDOY, EDAP = m$EDAP, ADAP = m$ADAP, MDAP = m$MDAP,
      EM2MAT = m$EM2MAT, NDCH = m$NDCH, stringsAsFactors = FALSE)

    lvl <- function(by) {
      key <- if (length(by)) do.call(paste, c(m[, by, drop = FALSE], sep = "\r")) else rep("all", nrow(m))
      out <- do.call(rbind, lapply(split(m, key), function(z) {
        v <- metrics_of(z$sim, z$yield)
        PH <- c("PDOY", "EDAP", "ADAP", "MDAP", "EM2MAT", "NDCH")
        ph <- unlist(lapply(PH, function(p) {
          q <- z[[p]][is.finite(z[[p]])]
          mu <- if (length(q)) mean(q) else NA_real_
          sd <- if (length(q) > 1) stats::sd(q) else NA_real_
          setNames(c(round(mu, 1), round(sd, 2),
                     if (is.finite(mu) && mu != 0) round(100 * sd / mu, 1) else NA_real_),
                   paste0(p, c("_mean", "_sd", "_cv"))) }))
        # interannual spread of the yields themselves
        ysd <- c(sim_sd = round(stats::sd(z$sim), 1), obs_sd = round(stats::sd(z$yield), 1),
                 n_years = length(unique(z$Year)))
        data.frame(run_id = rid, crop = crop,
                   z[1, by, drop = FALSE],
                   sim_mean = round(mean(z$sim), 1), obs_mean = round(mean(z$yield), 1),
                   t(ysd), t(round(v, 3)), t(ph), stringsAsFactors = FALSE) }))
      rownames(out) <- NULL; out
    }
    g <- lvl("GridID"); cn <- lvl("country"); rg <- lvl("region")
    grid_all[[rid]] <- g; ctry_all[[rid]] <- cn; reg_all[[rid]] <- rg

    # 6. fill the database row from the REGION-level score
    db$status[ri] <- "ok"; db$run_dir[ri] <- rundir
    db$n_grids[ri] <- length(unique(m$GridID)); db$n_obs[ri] <- nrow(m)
    for (k in c("R2", "r", "d", "MAE", "RMSE", "nRMSE", "NSE", "PBIAS")) db[[k]][ri] <- rg[[k]][1]
    for (k in c("EDAP", "ADAP", "MDAP", "EM2MAT", "NDCH"))
      db[[paste0(k, "_mean")]][ri] <- mean(rg[[paste0(k, "_mean")]], na.rm = TRUE)

    ov_all <- metrics_of(m$sim, m$yield)     # one score over every matched record
    for (k in c("R2", "r", "d", "MAE", "RMSE", "nRMSE", "NSE", "PBIAS"))
      db[[k]][ri] <- round(unname(ov_all[[k]]), 3)
    message(sprintf("  %-10s %4.1f min | %5d obs | %4d grids | %3d regions | R2=%.3f d=%.3f RMSE=%.0f nRMSE=%.0f%% NSE=%.2f PBIAS=%+.0f%%",
      rid, mins, nrow(m), length(unique(m$GridID)), nrow(rg),
      ov_all[["R2"]], ov_all[["d"]], ov_all[["RMSE"]], ov_all[["nRMSE"]],
      ov_all[["NSE"]], ov_all[["PBIAS"]]))

    # RASTER of this run: mean simulated yield per grid over 1979-2019
    gmean <- aggregate(sim ~ GridID, s, mean)
    gi <- match(gmean$GridID, adm$GridID)
    ok <- is.finite(adm$lon[gi])
    if (any(ok)) {
      tif <- file.path(res_dir, sprintf("%s_%s_yield_%s_%d-%d_mean.tif", crop, rid, yc, Y0, Y1))
      write_yield_raster(data.frame(lon = adm$lon[gi][ok], lat = adm$lat[gi][ok],
                                    sim = gmean$sim[ok]), tif,
                         varname = sprintf("%s_%s_%s", crop, rid, yc))
      db$run_dir[ri] <- rundir
    }
  }

  if (length(grid_all)) {
    safe_write_csv(do.call(rbind, grid_all), file.path(res_dir, sprintf("%s_metrics_grid.csv", crop)))
    safe_write_csv(do.call(rbind, ctry_all), file.path(res_dir, sprintf("%s_metrics_country.csv", crop)))
    safe_write_csv(do.call(rbind, reg_all),  file.path(res_dir, sprintf("%s_metrics_region.csv", crop)))
    safe_write_csv(do.call(rbind, yr_all),   file.path(res_dir, sprintf("%s_by_year.csv", crop)))
  }
  safe_write_csv(db, file.path(res_dir, sprintf("%s_calibration_db_filled.csv", crop)))
}
cat("\nResults ->", res_dir, "\n")
