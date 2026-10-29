# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-19 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/pipeline.R
# =============================================================================
# Orchestrates the run -> validate -> (re-parameterise) -> run -> validate loop.

# Source every module in R/ so a driver script only needs this one file.
load_autocal <- function(root = "R") {
  files <- c("fixedwidth.R", "metrics.R", "config.R", "genotype.R", "soil.R",
             "outputs.R", "observations.R", "runner.R", "sampling.R",
             "history.R", "crops.R", "grid_database.R", "filex.R",
             "filex_extract.R", "observations_prep.R", "grid_database_build.R",
             "coefficients.R", "variety_cul.R", "filex_batch.R",
             "validate_scales.R", "variety_screen.R", "management_db.R",
             "run_grid.R", "rasterize_yield.R", "descriptions.R",
             "generate_inputs.R", "calibration_setup.R", "dssat_codes.R", "dssat_soil.R", "cul_read.R", "cul_write.R", "phenology.R",
             "input_editor.R")
  for (f in files) source(file.path(root, f))
  invisible(TRUE)
}

# Copy pristine cultivar/soil masters into the run dir, then apply one
# parameter set. Editing copies (not the DSSAT masters) keeps originals intact.
stage_and_edit <- function(cfg, params) {
  cul_dest <- file.path(cfg$work_dir, basename(cfg$cultivar_file))
  file.copy(cfg$cultivar_file, cul_dest, overwrite = TRUE)

  cul_updates <- list(); eco_updates <- list()
  soil_updates <- list(); soil_modes <- list()

  for (p in cfg$parameters) {
    val <- unname(params[[p$name]])
    if (p$target == "cultivar") {
      cul_updates[[p$name]] <- val
    } else if (p$target == "ecotype") {
      eco_updates[[p$name]] <- val
    } else if (p$target == "soil") {
      soil_updates[[p$name]] <- val
      soil_modes[[p$name]] <- if (!is.null(p$mode)) p$mode else "scalar"
    } else {
      stop(sprintf("Parameter '%s' has unknown target '%s'", p$name, p$target))
    }
  }

  if (length(cul_updates)) edit_genotype(cul_dest, cfg$var_code, cul_updates)
  if (length(eco_updates)) edit_genotype(cul_dest, cfg$var_code, eco_updates)

  if (length(soil_updates)) {
    if (is.null(cfg$soil_file))
      stop("Soil parameters requested but experiment.soil.file is not set.")
    soil_dest <- file.path(cfg$work_dir, "SOIL.SOL")
    file.copy(cfg$soil_file, soil_dest, overwrite = TRUE)
    edit_soil(soil_dest, cfg$soil_id, soil_updates, soil_modes)
  }
  invisible(TRUE)
}

# Compute per-target metrics and the combined (weight-averaged) objective.
evaluate_run <- function(cfg, sim) {
  obs <- get("._obs_cache", envir = .autocal_env)
  per_target <- list()
  obj_terms <- numeric(0); weights <- numeric(0)

  for (t in cfg$targets) {
    w <- if (!is.null(t$weight)) t$weight else 1
    a <- align_target(sim, obs, cfg$sim_key, cfg$obs_key, t$sim, t$obs)
    mt <- compute_all_metrics(a$sim, a$obs)
    for (mn in names(mt))
      per_target[[paste0(t$sim, ".", mn)]] <- unname(mt[[mn]])
    per_target[[paste0(t$sim, ".n")]] <- a$n
    obj_terms <- c(obj_terms, unname(mt[[cfg$objective]]))
    weights <- c(weights, w)
  }
  ok <- is.finite(obj_terms)
  objective <- if (any(ok)) sum(obj_terms[ok] * weights[ok]) / sum(weights[ok]) else NA_real_
  list(objective = objective, per_target = per_target)
}

.autocal_env <- new.env()

# Main entry point. Runs baseline + all sampled parameter sets, logs history,
# and records the best-scoring parameter set.
run_pipeline <- function(cfg, include_baseline = TRUE, verbose = TRUE) {
  stage_static_inputs(cfg)
  assign("._obs_cache", load_observations(cfg$observations), envir = .autocal_env)

  # Fresh history file each pipeline run.
  if (file.exists(cfg$history_csv)) file.remove(cfg$history_csv)

  samples <- generate_samples(cfg)
  if (include_baseline) samples <- c(list(NULL), samples)  # NULL = unedited masters

  best <- list(objective_value = NA_real_)
  total <- length(samples)

  for (i in seq_along(samples)) {
    ps <- samples[[i]]
    is_baseline <- is.null(ps)

    if (is_baseline) {
      file.copy(cfg$cultivar_file,
                file.path(cfg$work_dir, basename(cfg$cultivar_file)), overwrite = TRUE)
      if (!is.null(cfg$soil_file))
        file.copy(cfg$soil_file, file.path(cfg$work_dir, "SOIL.SOL"), overwrite = TRUE)
    } else {
      stage_and_edit(cfg, ps)
    }

    run_dssat(cfg)
    sim <- tryCatch(read_summary(cfg$work_dir),
                    error = function(e) { warning(conditionMessage(e)); NULL })
    if (is.null(sim)) next

    ev <- evaluate_run(cfg, sim)

    param_cols <- if (is_baseline) {
      setNames(vapply(cfg$parameters,
                      function(p) get_genotype_value(
                        file.path(cfg$work_dir, basename(cfg$cultivar_file)),
                        cfg$var_code, p$name),
                      character(1)),
               vapply(cfg$parameters, function(p) p$name, character(1)))
    } else ps

    row <- c(
      iteration = i - as.integer(include_baseline),   # baseline = 0
      label = if (is_baseline) "baseline" else "calib",
      as.list(param_cols),
      objective = ev$objective,
      ev$per_target
    )
    append_history(cfg$history_csv, row)

    if (!is_baseline && is_better(ev$objective, best$objective_value, cfg$objective)) {
      best <- list(objective_metric = cfg$objective,
                   objective_value = ev$objective,
                   iteration = i - as.integer(include_baseline),
                   parameters = as.list(ps))
    }

    if (verbose)
      message(sprintf("[%d/%d] %-8s  %s = %s", i, total,
                      if (is_baseline) "baseline" else "calib",
                      cfg$objective, format(ev$objective, digits = 5)))
  }

  if (is.finite(best$objective_value)) {
    write_best(cfg$best_json, best)
    if (verbose)
      message(sprintf("Best: %s = %s at iteration %d -> %s",
                      cfg$objective, format(best$objective_value, digits = 5),
                      best$iteration, cfg$best_json))
  } else {
    warning("No successful calibration run produced a finite objective.")
  }
  invisible(best)
}
