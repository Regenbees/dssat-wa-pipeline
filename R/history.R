# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/history.R
# =============================================================================
# Persist a validation history: one row per simulation with its parameter
# values and every fit metric per target, so runs can be ranked and audited.

# Append one flat named list/vector as a row to a CSV, writing a header first.
append_history <- function(csv_path, row) {
  dir.create(dirname(csv_path), recursive = TRUE, showWarnings = FALSE)
  df <- as.data.frame(as.list(row), stringsAsFactors = FALSE, check.names = FALSE)
  write_header <- !file.exists(csv_path)
  utils::write.table(df, csv_path, sep = ",", row.names = FALSE,
                     col.names = write_header, append = !write_header,
                     qmethod = "double")
  invisible(csv_path)
}

# Write the best parameter set + its score as JSON (falls back to a flat text
# file if the 'jsonlite' package is unavailable).
write_best <- function(json_path, best) {
  dir.create(dirname(json_path), recursive = TRUE, showWarnings = FALSE)
  if (requireNamespace("jsonlite", quietly = TRUE)) {
    jsonlite::write_json(best, json_path, auto_unbox = TRUE, pretty = TRUE)
  } else {
    writeLines(
      c("{",
        paste0('  "objective_metric": "', best$objective_metric, '",'),
        paste0('  "objective_value": ', best$objective_value, ','),
        paste0('  "iteration": ', best$iteration, ','),
        '  "parameters": {',
        paste0("    \"", names(best$parameters), "\": ",
               unlist(best$parameters), collapse = ",\n"),
        "  }", "}"),
      json_path)
  }
  invisible(json_path)
}
