# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/config.R
# =============================================================================
# Load and normalise the YAML project configuration.
# Requires the 'yaml' package (see scripts/00_install_deps.R).

load_config <- function(path) {
  if (!requireNamespace("yaml", quietly = TRUE)) {
    stop("The 'yaml' package is required. Run scripts/00_install_deps.R first.")
  }
  d <- yaml::read_yaml(path)

  dssat <- d$dssat
  exp   <- d$experiment
  cal   <- if (is.null(d$calibration)) list() else d$calibration
  out   <- if (is.null(d$output)) list() else d$output

  `%||%` <- function(a, b) if (is.null(a)) b else a

  cfg <- list(
    # DSSAT install / model
    install_dir   = dssat$install_dir,
    executable    = dssat$executable %||% "DSCSM048.EXE",
    module        = dssat$module,                 # e.g. "MZCER048"
    batch_crop    = dssat$batch_crop %||% "DSSAT",

    # experiment inputs
    filex         = exp$filex,
    treatments    = as.integer(exp$treatments %||% 1L),
    weather_files = as.character(exp$weather_files %||% character(0)),
    weather_dir   = exp$weather_dir %||% NULL,
    cultivar_file = exp$cultivar$file,
    var_code      = exp$cultivar$var_code,
    soil_file     = exp$soil$file,                # NULL if soil not calibrated
    soil_id       = exp$soil$soil_id,

    # observations
    observations  = d$observations$path,
    obs_key       = d$observations$key %||% "TRNO",
    sim_key       = d$observations$sim_key %||% "TRNO",

    # objective definition
    targets       = d$targets,                    # list of {sim, obs, weight}
    parameters    = d$parameters,                 # list of {name,target,min,max,step,mode}

    # calibration control
    method        = cal$method %||% "grid",       # grid | lhs | random
    samples       = as.integer(cal$samples %||% 100L),
    objective     = cal$objective %||% "rmse",
    seed          = as.integer(cal$seed %||% 42L),

    # output locations
    work_dir      = out$work_dir %||% "runs",
    history_csv   = out$history_csv %||% "history/validation_history.csv",
    best_json     = out$best_json %||% "history/best_parameters.json"
  )

  cfg$exe_path <- file.path(cfg$install_dir, cfg$executable)
  validate_config(cfg)
  cfg
}

validate_config <- function(cfg) {
  if (!file.exists(cfg$exe_path))
    stop(sprintf("DSSAT executable not found: %s", cfg$exe_path))
  if (!file.exists(cfg$filex))
    stop(sprintf("FileX not found: %s", cfg$filex))
  if (!file.exists(cfg$cultivar_file))
    stop(sprintf("Cultivar file not found: %s", cfg$cultivar_file))
  if (!is.null(cfg$soil_file) && !file.exists(cfg$soil_file))
    stop(sprintf("Soil file not found: %s", cfg$soil_file))
  if (!file.exists(cfg$observations))
    stop(sprintf("Observations file not found: %s", cfg$observations))
  if (!cfg$objective %in% names(METRICS))
    stop(sprintf("Unknown objective '%s'. Choose one of: %s",
                 cfg$objective, paste(names(METRICS), collapse = ", ")))
  invisible(TRUE)
}
