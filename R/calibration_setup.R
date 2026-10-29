# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-19 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/calibration_setup.R
# =============================================================================
# Calibration setup: from a crop's coefficient_ranges + grid databases, generate
# coefficient COMBINATIONS and, for EACH combination, a separate FileX folder
# (all combinations share the one cultivar file and the grid/weather/soil data --
# no database is duplicated). Ready to run one folder per combination (e.g. as an
# HPC job array).

# Coefficient combinations within [min,max]. `params` is a data.frame with
# columns param, min, max, step. Returns a list of named coefficient vectors.
combo_samples <- function(params, method = "lhs", n = 100, seed = 42) {
  set.seed(seed); nm <- params$param
  if (method == "grid") {
    grids <- lapply(seq_len(nrow(params)), function(i) {
      if (is.na(params$step[i]) || params$step[i] <= 0) c(params$min[i], params$max[i])
      else seq(params$min[i], params$max[i], by = params$step[i]) })
    names(grids) <- nm
    combos <- expand.grid(grids, KEEP.OUT.ATTRS = FALSE)
    return(lapply(seq_len(nrow(combos)), function(i) {
      v <- as.numeric(combos[i, ]); names(v) <- nm; v }))
  }
  cols <- lapply(seq_len(nrow(params)), function(i) {
    if (method == "lhs") (sample(0:(n - 1)) + stats::runif(n)) / n *
        (params$max[i] - params$min[i]) + params$min[i]
    else stats::runif(n, params$min[i], params$max[i]) })
  lapply(seq_len(n), function(i) {
    v <- vapply(cols, function(c) c[i], numeric(1)); names(v) <- nm; v })
}

# Build the grid database (for build_filex) from a crop folder + a cultivar code.
assemble_grid_db <- function(crop_dir, crop, ingeno, year) {
  rd <- function(f) tryCatch(read_input_csv(file.path(crop_dir, f)), error = function(e) NULL)
  gm <- read_input_csv(file.path(crop_dir, "grid_main.csv"))
  pl <- rd("planting.csv"); ir <- rd("irrigation.csv")
  am <- rd("automatic_management.csv")     # per-grid automatic planting window
  fe <- rd("fertilizer.csv")               # per-grid fertiliser (app1 = basal)
  sc <- rd("simulation_controls.csv")      # per-grid PLANT / FERTI / NITRO options
  doy <- if (!is.null(pl)) pl$plant_doy[match(gm$grid_id, pl$grid_id)] else rep(152, nrow(gm))
  doy[is.na(doy) | doy <= 0] <- 152
  gp <- function(tab, col) if (!is.null(tab) && col %in% names(tab))
    tab[[col]][match(gm$grid_id, tab$grid_id)] else rep(NA, nrow(gm))
  # honour a per-grid cultivar written by the input editor, else the default ingeno
  cult <- if (!is.null(gm$cultivar))
    ifelse(is.na(gm$cultivar) | gm$cultivar %in% c("", "-99"), ingeno, gm$cultivar) else
    rep(ingeno, nrow(gm))
  pop <- gp(pl, "PPOE"); rs <- gp(pl, "PLRS"); dp <- gp(pl, "PLDP"); irm <- gp(ir, "management")
  nas <- function(x, d = -99) ifelse(is.na(x), d, x)
  data.frame(grid_id = gm$grid_id, crop = crop, cultivar = cult, cultivar_name = cult,
             soil_id = gm$soil_id, weather = gm$weather_id,
             plant_date = sprintf("%04d%03d", as.integer(year), as.integer(doy)),
             irrigation = ifelse(is.na(irm), "rainfed", irm), nitrogen = "none",
             plant_pop = nas(pop), row_spacing = nas(rs), plant_depth = nas(dp),
             # establishment method: PLME (S dry seed / T transplant / P pregerm /
             # V stake) and PLDS (R rows / H hills / B broadcast), plus the
             # transplant-only fields. build_filex writes these, so a run can vary
             # the SOWING METHOD, not just the date.
             plme = nas(gp(pl, "PLME"), "-99"), plds = nas(gp(pl, "PLDS"), "-99"),
             plph = nas(gp(pl, "PLPH")), page = nas(gp(pl, "PAGE")),
             lat = gm$lat, lon = gm$lon, elev = gm$elevation,
             # automatic planting window (sowing +/- N days) + its conditions
             pfrst = nas(gp(am, "PFRST")), plast = nas(gp(am, "PLAST")),
             ph2ol = nas(gp(am, "PH2OL")), ph2ou = nas(gp(am, "PH2OU")),
             ph2od = nas(gp(am, "PH2OD")), pstmx = nas(gp(am, "PSTMX")),
             pstmn = nas(gp(am, "PSTMN")),
             # basal fertiliser (app1): FAMN is ELEMENTAL N, material = FMCD
             fert_dap = nas(gp(fe, "app1_FDAP")), fert_n = nas(gp(fe, "app1_FAMN")),
             fert_mcd = nas(gp(fe, "app1_FMCD")), fert_acd = nas(gp(fe, "app1_FACD")),
             fert_dep = nas(gp(fe, "app1_FDEP")),
             # per-grid simulation options
             plant_opt = nas(gp(sc, "PLANT")), ferti_opt = nas(gp(sc, "FERTI")),
             nitro_opt = nas(gp(sc, "NITRO")),
             stringsAsFactors = FALSE)
}

# The calibratable coefficients for a crop folder: the sensitive coefficients with
# finite bounds, with min/max set to the span BETWEEN the available cultivars
# (clipped to the DSSAT min/max) when range_from = "cultivars". Adds n_values =
# how many step-values each coefficient offers (for the "combos possible" report).
calibratable_coefficients <- function(crop_dir, range_from = "cultivars") {
  ranges <- utils::read.csv(file.path(crop_dir, "coefficient_ranges.csv"),
                            stringsAsFactors = FALSE)
  cal <- ranges[(!ranges$fixed) & is.finite(ranges$min) & is.finite(ranges$max) &
                ranges$max > ranges$min, ]
  if ("sensitivity" %in% names(cal) && any(cal$sensitivity %in% c("high", "medium")))
    cal <- cal[cal$sensitivity %in% c("high", "medium"), ]
  cw_path <- file.path(crop_dir, "cultivars_initial.csv")
  if (range_from == "cultivars" && file.exists(cw_path)) {
    cw <- utils::read.csv(cw_path, stringsAsFactors = FALSE)
    for (i in seq_len(nrow(cal))) {
      p <- cal$param[i]
      if (p %in% names(cw)) {
        vv <- suppressWarnings(as.numeric(cw[[p]])); vv <- vv[is.finite(vv)]
        if (length(vv) >= 2 && diff(range(vv)) > 0) {
          cal$min[i] <- max(cal$min[i], min(vv))
          cal$max[i] <- min(cal$max[i], max(vv))
          cal$step[i] <- signif((cal$max[i] - cal$min[i]) / 20, 3)
        }
      }
    }
  }
  cal$n_values <- ifelse(cal$step > 0, floor((cal$max - cal$min) / cal$step) + 1L, 2L)
  cal[, c("crop", "param", "min", "max", "step", "n_values",
          intersect("sensitivity", names(cal)))]
}

# Preview the candidate combinations WITHOUT building anything: returns the list
# of combinations and a table (combo_id + one column per coefficient) so the user
# can pick which rows to run.
preview_combos <- function(crop_dir, method = "lhs", n = 20L, params = NULL,
                           range_from = "cultivars", base = NULL, span_steps = 3,
                           seed = 42L) {
  cal <- calibratable_coefficients(crop_dir, range_from)
  if (!is.null(params)) cal <- cal[cal$param %in% params, ]
  if (nrow(cal) == 0) stop("No calibratable coefficients selected.")
  # if a base cultivar is given, centre the search on it (base +/- span*step,
  # clipped to the allowable range).
  if (!is.null(base)) for (i in seq_len(nrow(cal))) {
    b <- suppressWarnings(as.numeric(base[[cal$param[i]]]))
    if (is.finite(b)) {
      cal$min[i] <- max(cal$min[i], b - span_steps * cal$step[i])
      cal$max[i] <- min(cal$max[i], b + span_steps * cal$step[i])
    }
  }
  combos <- combo_samples(cal, method, n, seed)
  tab <- data.frame(combo_id = seq_along(combos),
                    do.call(rbind, lapply(combos, function(v)
                      as.data.frame(as.list(round(v, 3))))),
                    check.names = FALSE)
  list(combos = combos, table = tab, params = cal$param)
}

# Build + run + rank a specific set of combinations (e.g. the ones the user
# selected) over ALL grids in crop_dir. obs: data.frame GridID, yield_obs.
calibrate_selected <- function(crop, meta, crop_dir, weather_dir, obs, combos,
                               out_dir, year = 2000L,
                               exe = "C:/DSSAT48/DSCSM048.EXE") {
  setup_calibration(crop, meta, crop_dir, out_dir,
                    opts = list(combos = combos, year = year))
  run_calibration(out_dir, meta, weather_dir,
                  data.frame(GridID = obs$GridID, yield_obs = obs$yield_obs), exe = exe)
}

# Main entry. crop_dir = project/<crop> (with grid_main.csv, coefficient_ranges.csv).
# opts: method (lhs|grid|random), n, year, seed, chunk, max_grids, params (subset
#       of coefficients to calibrate), range_from ("cultivars"|"dssat")
setup_calibration <- function(crop, meta, crop_dir, out_dir, opts = list()) {
  method <- opts$method %||% "lhs"; n <- opts$n %||% 100L
  year <- opts$year %||% 2000L; chunk <- opts$chunk %||% 99L
  cal <- calibratable_coefficients(crop_dir, opts$range_from %||% "cultivars")
  if (!is.null(opts$params)) cal <- cal[cal$param %in% opts$params, ]
  if (nrow(cal) == 0) stop("No calibratable coefficients selected.")
  range_from <- opts$range_from %||% "cultivars"

  # use an explicit set of combinations if given (e.g. rows the user selected),
  # otherwise draw `n` of them.
  combos <- if (!is.null(opts$combos)) opts$combos else
    combo_samples(cal, method, n, opts$seed %||% 42L)
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

  # one shared cultivar file holding every combination as a cultivar
  long <- do.call(rbind, lapply(seq_along(combos), function(k)
    data.frame(crop = crop, cultivar = sprintf("CAL%04d", k), country = "CAL",
               param = names(combos[[k]]), value = unname(combos[[k]]),
               stringsAsFactors = FALSE)))
  cul_name <- basename(meta$cultivar_file)
  vmap <- write_varieties_to_cul(meta$cultivar_file, crop, long,
                                 file.path(out_dir, cul_name), prefix = "CX")

  # one FileX folder per combination (shares the cultivar file + grid data)
  rows <- list()
  for (k in seq_along(combos)) {
    ingeno <- vmap$ingeno[k]
    gdb <- assemble_grid_db(crop_dir, crop, ingeno, year)
    if (!is.null(opts$max_grids) && nrow(gdb) > opts$max_grids)
      gdb <- gdb[seq_len(opts$max_grids), ]
    combo_dir <- file.path(out_dir, sprintf("combo_%04d", k))
    info <- build_filex_chunked(meta, gdb, combo_dir, chunk = chunk)
    write_batch_multi(combo_dir, info, crop)
    rows[[k]] <- data.frame(combo_id = k, ingeno = ingeno,
                            folder = normalizePath(combo_dir, mustWork = FALSE),
                            as.list(combos[[k]]), stringsAsFactors = FALSE)
  }
  tab <- do.call(rbind, rows)
  utils::write.csv(tab, file.path(out_dir, "combinations.csv"), row.names = FALSE)
  if (requireNamespace("writexl", quietly = TRUE))
    writexl::write_xlsx(list(combinations = tab), file.path(out_dir, "combinations.xlsx"))

  cat(sprintf("Calibration set up: %d combinations of {%s} (range from %s) -> %s\n",
              length(combos), paste(cal$param, collapse = ", "), range_from, out_dir))
  invisible(list(combinations = tab, cultivar_file = file.path(out_dir, cul_name),
                 params = cal$param))
}

# Run every combination folder and rank them against observed yields.
# out_dir  : the calibration folder produced by setup_calibration().
# obs      : data.frame with GridID + yield_obs (observed).
# Returns the ranking; writes recommendations.csv (best combination first).
run_calibration <- function(out_dir, meta, weather_dir, obs,
                            exe = "C:/DSSAT48/DSCSM048.EXE", verbose = TRUE) {
  tab <- utils::read.csv(file.path(out_dir, "combinations.csv"), stringsAsFactors = FALSE)
  cul <- file.path(out_dir, basename(meta$cultivar_file))

  rmse <- d <- r2 <- nse <- rep(NA_real_, nrow(tab))
  for (i in seq_len(nrow(tab))) {
    cdir <- tab$folder[i]
    file.copy(cul, cdir, overwrite = TRUE)                       # shared cultivar file
    fx <- list.files(cdir, pattern = paste0("\\.", meta$ext, "$"), full.names = TRUE)
    codes <- unique(unlist(lapply(fx, filex_weather_codes)))
    for (w in codes) { s <- file.path(weather_dir, paste0(w, ".WTH"))
      if (file.exists(s)) file.copy(s, cdir, overwrite = TRUE) }
    old <- setwd(cdir); file.remove(list.files(".", pattern = "\\.OUT$"))
    system2(exe, c(meta$run_module, "B", "DSSBatch.v48"), stdout = FALSE, stderr = FALSE)
    sy <- tryCatch(sim_yields_by_grid("."), error = function(e) NULL)
    setwd(old)
    if (!is.null(sy)) {
      m <- merge(sy, obs, by.x = "GridID", by.y = "GridID")
      if (nrow(m)) {
        mm <- compute_all_metrics(m$sim, m$yield_obs)
        rmse[i] <- mm[["rmse"]]; d[i] <- mm[["d_index"]]
        r2[i] <- mm[["r2"]]; nse[i] <- mm[["nse"]]
      }
    }
    if (verbose) message(sprintf("  combo %d/%d  RMSE=%s d=%s", i, nrow(tab),
                                 format(rmse[i], digits = 5), format(d[i], digits = 3)))
  }
  tab$RMSE <- round(rmse, 1); tab$d <- round(d, 3)
  tab$R2 <- round(r2, 3); tab$NSE <- round(nse, 3)
  tab <- tab[order(tab$RMSE, na.last = TRUE), ]
  utils::write.csv(tab, file.path(out_dir, "recommendations.csv"), row.names = FALSE)
  if (requireNamespace("writexl", quietly = TRUE))
    writexl::write_xlsx(list(recommendations = tab), file.path(out_dir, "recommendations.xlsx"))
  tab
}

# Three-step calibration (all indices PER COUNTRY):
#   Step 1  Recommended cultivars per country: the cultivars listed for each
#           country (Variety_data 'Country' column), scored PER COUNTRY
#           (RMSE, d, R2, NSE).
#   Step 2  Every cultivar in every country: the full country x variety matrix of
#           agreement indices.
#   Step 3  Take the coefficient range spanned by the BEST cultivars from steps
#           1-2 (per-country best), draw combinations WITHIN that range (never
#           exceeding their high/low), run and rank.
# Crops without country info (e.g. Cassava) skip Step 1 and use Steps 2-3.
# Writes recommendations.xlsx with a sheet per step. obs: GridID, yield_obs, country.
three_step_calibration <- function(crop, meta, crop_dir, weather_dir, obs,
                                   cultivars_long, out_dir, opts = list()) {
  year <- opts$year %||% 2000L
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  gdb <- assemble_grid_db(crop_dir, crop, "TEMP", year)
  if (!is.null(opts$max_grids) && nrow(gdb) > opts$max_grids)
    gdb <- gdb[seq_len(opts$max_grids), ]
  obsA <- data.frame(GridID = gdb$grid_id,
    yield_obs = obs$yield_obs[match(gdb$grid_id, obs$GridID)],
    country = if ("country" %in% names(obs)) obs$country[match(gdb$grid_id, obs$GridID)] else NA,
    stringsAsFactors = FALSE)

  cc <- cultivars_long[cultivars_long$crop == crop, ]
  step1 <- data.frame(); step2 <- data.frame(); best_names <- character(0)
  if (nrow(cc) > 0) {
    sc <- tryCatch(screen_varieties(crop, meta, gdb, obsA, cultivars_long, weather_dir,
                     file.path(out_dir, "screen"), chunk = opts$chunk %||% 99L),
                   error = function(e) { message("screening skipped: ", conditionMessage(e)); NULL })
    if (!is.null(sc)) {
      cv <- sc$country_variety                                   # country x variety x indices
      origin <- unique(cc[, c("cultivar", "country")])
      cv$origin <- origin$country[match(cv$variety, origin$cultivar)]
      # Step 1: recommended (cultivar's own country), all such pairings, per country
      step1 <- cv[!is.na(cv$origin) & cv$country == cv$origin, ]
      step1 <- step1[order(step1$country, step1$RMSE), ]
      # Step 2: the full country x variety matrix
      step2 <- cv[order(cv$country, cv$RMSE), ]
      # best cultivar per country -> the pool whose coefficient span defines step 3
      best <- do.call(rbind, lapply(split(cv, cv$country),
                                    function(d) d[which.min(d$RMSE), ]))
      best_names <- unique(best$variety)
    }
  }

  # Step 3: range from the BEST cultivars (clipped to DSSAT bounds); combos within.
  cal <- calibratable_coefficients(crop_dir, "cultivars")
  if (length(best_names) > 0) {
    cw <- cultivars_wide(cultivars_long, crop)
    sub <- cw[cw$variety_name %in% best_names, , drop = FALSE]
    for (i in seq_len(nrow(cal))) {
      p <- cal$param[i]
      if (p %in% names(sub)) {
        vv <- suppressWarnings(as.numeric(sub[[p]])); vv <- vv[is.finite(vv)]
        if (length(vv) >= 2 && diff(range(vv)) > 0) {           # only if they span a range
          cal$min[i] <- max(cal$min[i], min(vv))
          cal$max[i] <- min(cal$max[i], max(vv))
          cal$step[i] <- signif((cal$max[i] - cal$min[i]) / 20, 3)
        }
      }
    }
  }
  combos <- if (!is.null(opts$combos)) opts$combos else
    combo_samples(cal, opts$method %||% "lhs", opts$n %||% 20L, opts$seed %||% 42L)
  cal_out <- file.path(out_dir, "step3_combinations")
  setup_calibration(crop, meta, crop_dir, cal_out,
    opts = list(combos = combos, year = year, max_grids = opts$max_grids))
  step3 <- run_calibration(cal_out, meta, weather_dir,
                           data.frame(GridID = obs$GridID, yield_obs = obs$yield_obs))

  utils::write.csv(step1, file.path(out_dir, "step1_recommended_by_country.csv"), row.names = FALSE)
  utils::write.csv(step2, file.path(out_dir, "step2_country_x_variety.csv"), row.names = FALSE)
  utils::write.csv(step3, file.path(out_dir, "step3_calibrated.csv"), row.names = FALSE)
  if (requireNamespace("writexl", quietly = TRUE))
    writexl::write_xlsx(list(step1_recommended_by_country = step1,
                             step2_country_x_variety = step2,
                             step3_calibrated = step3), file.path(out_dir, "recommendations.xlsx"))
  invisible(list(step1 = step1, step2 = step2, step3 = step3, best_cultivars = best_names))
}

# Full chained calibration: (1) screen every available cultivar over all grids and
# pick the best per country, (2) build coefficient combinations within the
# cultivar range, (3) run and rank them. Writes recommendations.xlsx (2 sheets).
# obs: data.frame with GridID, yield_obs (+ country for the per-country screening).
run_full_calibration <- function(crop, meta, crop_dir, weather_dir, obs,
                                 cultivars_long, out_dir, opts = list()) {
  year <- opts$year %||% 2000L
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  gdb <- assemble_grid_db(crop_dir, crop, "TEMP", year)
  if (!is.null(opts$max_grids) && nrow(gdb) > opts$max_grids)
    gdb <- gdb[seq_len(opts$max_grids), ]

  # 1. SCREEN: each available cultivar applied to every grid -> best per country
  obsA <- data.frame(GridID = gdb$grid_id,
    yield_obs = obs$yield_obs[match(gdb$grid_id, obs$GridID)],
    country = if ("country" %in% names(obs)) obs$country[match(gdb$grid_id, obs$GridID)] else NA,
    stringsAsFactors = FALSE)
  screen <- tryCatch(
    screen_varieties(crop, meta, gdb, obsA, cultivars_long, weather_dir,
                     file.path(out_dir, "screen"), chunk = opts$chunk %||% 99L),
    error = function(e) { message("screening skipped: ", conditionMessage(e)); NULL })

  # 2 + 3. CALIBRATE within the cultivar range, run and rank
  setup_calibration(crop, meta, crop_dir, file.path(out_dir, "calibration"),
    opts = list(method = opts$method %||% "lhs", n = opts$n %||% 50L, year = year,
                range_from = "cultivars", params = opts$params,
                max_grids = opts$max_grids))
  rank <- run_calibration(file.path(out_dir, "calibration"), meta, weather_dir,
                          data.frame(GridID = obs$GridID, yield_obs = obs$yield_obs))

  # recommendations workbook
  best_var <- if (!is.null(screen)) screen$best_by_country else data.frame()
  if (requireNamespace("writexl", quietly = TRUE))
    writexl::write_xlsx(list(best_variety_by_country = best_var,
                             calibrated_combinations = rank),
                        file.path(out_dir, "recommendations.xlsx"))
  invisible(list(best_variety_by_country = best_var, calibrated = rank))
}
