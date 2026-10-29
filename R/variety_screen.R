# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-09 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/variety_screen.R
# =============================================================================
# Variety screening: run every variety of a crop across all grids ("each variety
# everywhere"), then choose the best-fitting variety per country vs observed
# yields. Embarrassingly parallel by variety -- ready to scale out on an HPC.

# crop, meta (registry row), grid_db (rows to simulate), obs_aligned (GridID +
# yield_obs + country + lat/lon), cultivars (coefficient DB), weather_dir (W5E5),
# work_root (scratch), exe (DSCSM path). chunk = max treatments per FileX.
screen_varieties <- function(crop, meta, grid_db, obs_aligned, cultivars,
                             weather_dir, work_root, exe = "C:/DSSAT48/DSCSM048.EXE",
                             chunk = 99, verbose = TRUE) {
  dir.create(work_root, recursive = TRUE, showWarnings = FALSE)
  cul_name <- basename(meta$cultivar_file)
  work_cul <- file.path(work_root, cul_name)
  vmap <- write_varieties_to_cul(meta$cultivar_file, crop, cultivars, work_cul)
  if (verbose) message(sprintf("Screening %d varieties of %s over %d grids",
                               nrow(vmap), crop, nrow(grid_db)))

  sims <- list()
  for (i in seq_len(nrow(vmap))) {
    ing <- vmap$ingeno[i]
    db <- grid_db; db$cultivar <- ing
    wdir <- file.path(work_root, ing)
    dir.create(wdir, showWarnings = FALSE)
    unlink(list.files(wdir, full.names = TRUE))
    info <- build_filex_chunked(meta, db, wdir, chunk = chunk)
    file.copy(work_cul, file.path(wdir, cul_name), overwrite = TRUE)
    for (w in unique(db$weather)) {
      src <- file.path(weather_dir, paste0(w, ".WTH"))
      if (file.exists(src)) file.copy(src, wdir, overwrite = TRUE)
    }
    write_batch_multi(wdir, info, crop)
    old <- setwd(wdir)
    file.remove(list.files(".", pattern = "\\.OUT$"))
    system2(exe, c(meta$run_module, "B", "DSSBatch.v48"), stdout = FALSE, stderr = FALSE)
    setwd(old)
    sy <- tryCatch(sim_yields_by_grid(wdir), error = function(e) NULL)
    if (!is.null(sy)) { sy$variety <- vmap$cultivar[i]; sy$ingeno <- ing; sims[[ing]] <- sy }
    if (verbose) message(sprintf("  [%d/%d] %-14s -> %s", i, nrow(vmap),
                                 vmap$cultivar[i], if (is.null(sy)) "FAILED" else "ok"))
  }
  sim_all <- do.call(rbind, sims)
  if (is.null(sim_all)) stop("No variety produced simulated yields.")

  m <- merge(sim_all, obs_aligned[, c("GridID", "yield_obs", "country")], by = "GridID")
  m <- m[is.finite(m$sim) & is.finite(m$yield_obs), ]

  cv <- do.call(rbind, lapply(
    split(m, list(m$country, m$variety), drop = TRUE), function(dd)
      data.frame(country = dd$country[1], variety = dd$variety[1], n_grid = nrow(dd),
                 sim_mean = round(mean(dd$sim), 1), obs_mean = round(mean(dd$yield_obs), 1),
                 RMSE = round(m_rmse(dd$sim, dd$yield_obs), 1),
                 d = round(m_d_index(dd$sim, dd$yield_obs), 3),
                 R2 = round(m_r2(dd$sim, dd$yield_obs), 3),
                 NSE = round(m_nse(dd$sim, dd$yield_obs), 3),
                 stringsAsFactors = FALSE)))
  rownames(cv) <- NULL
  best <- do.call(rbind, lapply(split(cv, cv$country),
                                function(d) d[which.min(d$RMSE), ]))
  rownames(best) <- NULL

  list(varieties = vmap, sim = sim_all, country_variety = cv,
       best_by_country = best)
}
