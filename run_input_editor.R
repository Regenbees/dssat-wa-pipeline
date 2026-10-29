# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-13 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : run_input_editor.R
# =============================================================================
# Launch the map-driven DSSAT input editor. Run from the dssat-autocal folder:
#   Rscript run_input_editor.R
for (p in c("shiny", "leaflet", "leaflet.extras", "shinyFiles", "DT"))
  if (!requireNamespace(p, quietly = TRUE))
    message("Optional package not installed (map/browse needs it): ", p)
shiny::runApp("app_inputs.R", launch.browser = TRUE)
