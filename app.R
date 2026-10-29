# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-09 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : app.R
# =============================================================================
# ============================================================================
# DSSAT gridded-input builder -- Shiny interface (Steps 1-3).
# Launch:   Rscript run_app.R      (from the dssat-autocal folder)
# ============================================================================
library(shiny)
has_browse <- requireNamespace("shinyFiles", quietly = TRUE)
if (has_browse) library(shinyFiles)
has_dt <- requireNamespace("DT", quietly = TRUE)

app_root <- getwd()
source(file.path(app_root, "R", "pipeline.R")); load_autocal(file.path(app_root, "R"))
source(file.path(app_root, "R", "generate_inputs.R"))

registry <- load_crops(file.path(app_root, "config", "crops.csv"))
ranges_default <- tryCatch(utils::read.csv(
  file.path(app_root, "data/coefficients/coefficient_ranges_default.csv"),
  stringsAsFactors = FALSE), error = function(e) NULL)
cultivars_long <- tryCatch(utils::read.csv(
  file.path(app_root, "data/coefficients/cultivars.csv"),
  stringsAsFactors = FALSE), error = function(e) NULL)

np <- function(...) normalizePath(file.path(app_root, ...), mustWork = FALSE)
def_shp    <- np("..", "shp", "westafrica_grid.shp")
def_wth    <- np("..", "Weather", "W5E5")
def_isimip <- np("..", "ISIMIP_Sowing", "ISIMIP_Sowing_Dates.csv")
def_out    <- np("..", "project")
def_obs    <- np("..", "Obs_data", "Combined_Country_harvst_spam_WA.csv")
out_root   <- np("..", "Outputs")
roots <- if (has_browse) c(Home = normalizePath("~", mustWork = FALSE),
                           shinyFiles::getVolumes()()) else NULL

# a text input with an optional Browse button beside it
path_row <- function(id, label, value, dir = TRUE) {
  btn <- if (!has_browse) NULL else if (dir)
    shinyDirButton(paste0(id, "_btn"), "Browse", paste("Choose", label))
  else shinyFilesButton(paste0(id, "_btn"), "Browse", paste("Choose", label), multiple = FALSE)
  tagList(tags$label(label),
          fluidRow(column(9, textInput(id, NULL, value)),
                   column(3, btn)))
}

ui <- fluidPage(
  titlePanel("DSSAT gridded simulation - input builder"),
  sidebarLayout(
    sidebarPanel(width = 5,
      h4("Step 1 - Locations"),
      path_row("shp",    "Grid shapefile (.shp/.dbf)", def_shp, dir = FALSE),
      path_row("dssat",  "DSSAT install folder", "C:/DSSAT48"),
      path_row("weather","Weather files folder", def_wth),
      actionButton("load", "Load", class = "btn-info"),
      br(), br(), verbatimTextOutput("info"),
      hr(),
      h4("Step 2 - Crop(s)"),
      checkboxGroupInput("crops", NULL, choices = registry$crop, selected = "Maize"),
      hr(),
      h4("Step 3 - Simulation"),
      selectInput("sim_type", "Simulation type:",
                  c("Seasonal", "Experimental", "Sequential", "Spatial"), "Seasonal"),
      fluidRow(column(6, numericInput("y0", "Start year:", 1979, 1900, 2100)),
               column(6, numericInput("y1", "End year:",   2019, 1900, 2100))),
      path_row("out", "Output folder", def_out),
      actionButton("gen", "Generate input databases", class = "btn-primary"),
      hr(),
      fluidRow(column(7, h4("Step 4 - Calibrate & Simulate")),
               column(5, actionButton("info", "How this works",
                                      icon = icon("circle-info")))),
      path_row("obs", "Observations CSV", def_obs, dir = FALSE),
      tags$b("A. Calibrate  (all grids)"),
      actionButton("screen", "1. Screen existing cultivars"),
      helpText("Runs every existing cultivar over all grids (RMSE, d, R2, NSE).",
               "Select a cultivar row to calibrate around it."),
      numericInput("ncomb", "Number of combinations to try:", 20, 2, 100000),
      fluidRow(column(6, actionButton("preview", "2. Preview combinations")),
               column(6, actionButton("calib", "3. Run calibration", class = "btn-warning"))),
      tags$details(tags$summary("Advanced: choose which coefficients"),
        helpText("Default = the sensitive coefficients."),
        actionButton("caloptions", "Show / choose coefficients")),
      br(),
      tags$b("B. Simulate  (all grids)"),
      fluidRow(column(6, actionButton("build", "Build FileX")),
               column(6, actionButton("runm", "Run model", class = "btn-success")))
    ),
    mainPanel(width = 7,
      plotOutput("map", height = "280px"),
      tags$hr(), h5("Generated input files"), tableOutput("files"),
      tags$hr(),
      h4("Existing cultivars, screened over all grids (indices PER COUNTRY)"),
      verbatimTextOutput("cultivars_msg"),
      if (has_dt) DT::DTOutput("screentab") else tableOutput("screentab_plain"),
      tags$hr(),
      h4("Candidate combinations (optional - select row(s) to test specific ones)"),
      if (has_dt) DT::DTOutput("combotab") else tableOutput("combotab_plain"),
      tags$hr(),
      h4("Calibration results"),
      verbatimTextOutput("simlog"),
      h5("Step 1 - recommended cultivars per country (RMSE / d / R2 / NSE)"),
      tableOutput("step1"),
      h5("Step 2 - every cultivar x every country"), tableOutput("step2"),
      h5("Step 3 - calibrated combinations (within the best cultivar's range)"),
      tableOutput("step3"),
      tags$hr(), h5("Advanced: coefficients being calibrated"),
      if (has_dt) DT::DTOutput("coeftab") else tableOutput("coeftab_plain")
    )
  )
)

server <- function(input, output, session) {
  gridv <- reactiveVal(NULL)
  calv  <- reactiveVal(NULL)   # calibratable-coefficients table for the current crop
  combosv <- reactiveVal(NULL) # previewed candidate combinations (list + table)
  screenv <- reactiveVal(NULL) # per-cultivar screening indices (for selecting one)

  # existing cultivars available for the first selected crop
  output$cultivars_msg <- renderText({
    crop <- input$crops[1]
    vs <- unique(cultivars_long$cultivar[cultivars_long$crop == crop])
    if (length(vs) == 0)
      sprintf("No listed cultivars for %s - calibration will use the coefficient ranges.", crop)
    else sprintf("%d existing cultivars for %s: %s\nClick '1. Screen existing cultivars' to test them.",
                 length(vs), crop, paste(vs, collapse = ", "))
  })

  # wire the Browse buttons to the text inputs
  if (has_browse) {
    shinyFileChoose(input, "shp_btn", roots = roots, filetypes = c("shp", "dbf"))
    shinyFileChoose(input, "obs_btn", roots = roots, filetypes = c("csv"))
    for (nm in c("dssat", "weather", "out"))
      shinyDirChoose(input, paste0(nm, "_btn"), roots = roots)
    observeEvent(input$shp_btn, {
      p <- shinyFiles::parseFilePaths(roots, input$shp_btn)
      if (nrow(p)) updateTextInput(session, "shp", value = as.character(p$datapath[1]))
    })
    observeEvent(input$obs_btn, {
      p <- shinyFiles::parseFilePaths(roots, input$obs_btn)
      if (nrow(p)) updateTextInput(session, "obs", value = as.character(p$datapath[1]))
    })
    for (nm in c("dssat", "weather", "out")) local({
      n <- nm
      observeEvent(input[[paste0(n, "_btn")]], {
        d <- shinyFiles::parseDirPath(roots, input[[paste0(n, "_btn")]])
        if (length(d)) updateTextInput(session, n, value = as.character(d))
      })
    })
  }

  observeEvent(input$load, {
    msgs <- character(0)
    exe <- file.path(input$dssat, "DSCSM048.EXE")
    msgs <- c(msgs, if (file.exists(exe)) paste("DSSAT OK:", exe)
                    else paste("WARNING: DSCSM048.EXE not found in", input$dssat))
    nwth <- tryCatch(length(list.files(input$weather, pattern = "\\.WTH$",
                                       ignore.case = TRUE)), error = function(e) 0L)
    msgs <- c(msgs, sprintf("Weather folder: %d .WTH files", nwth))
    tryCatch({
      g <- read_grid(input$shp); gridv(g)
      msgs <- c(msgs, sprintf("%d grids loaded. Lon [%.2f, %.2f]  Lat [%.2f, %.2f]",
        nrow(g), min(g$lon, na.rm = TRUE), max(g$lon, na.rm = TRUE),
        min(g$lat, na.rm = TRUE), max(g$lat, na.rm = TRUE)))
      output$map <- renderPlot({
        par(mar = c(4, 4, 2, 1))
        plot(g$lon, g$lat, pch = 15, cex = 0.4, col = "forestgreen", asp = 1,
             xlab = "Longitude", ylab = "Latitude",
             main = sprintf("%d grid cells", nrow(g)))
      })
    }, error = function(e) msgs <<- c(msgs, paste("ERROR:", conditionMessage(e))))
    output$info <- renderText(paste(msgs, collapse = "\n"))
  })

  observeEvent(input$gen, {
    g <- gridv()
    if (is.null(g)) { showNotification("Load a shapefile first (Step 1).", type = "error"); return() }
    if (length(input$crops) == 0) { showNotification("Pick at least one crop.", type = "error"); return() }
    isimip_df <- tryCatch(utils::read.csv(def_isimip, stringsAsFactors = FALSE),
                          error = function(e) NULL)
    tabs <- list()
    withProgress(message = "Generating input databases", value = 0, {
      crops <- input$crops; n <- length(crops)
      for (i in seq_along(crops)) {
        crop <- crops[i]
        incProgress(1 / n, detail = sprintf("%s (%d/%d)", crop, i, n))
        meta <- crop_meta(registry, crop)
        od <- file.path(input$out, crop)
        tabs[[crop]] <- tryCatch(
          generate_crop_inputs(crop, meta, g$grid_id, g, od,
            opts = list(sim_type = tolower(input$sim_type),
                        start_year = input$y0, end_year = input$y1,
                        weather_dir = input$weather, isimip_df = isimip_df,
                        ranges_default = ranges_default, cultivars_long = cultivars_long,
                        dssat_dir = input$dssat,
                        dem_path = file.path(app_root, "data", "dem", "elevation.tif"))),
          error = function(e)
            data.frame(crop = crop, file = "FAILED", location = "",
                       description = conditionMessage(e), stringsAsFactors = FALSE))
      }
    })
    ftab <- do.call(rbind, tabs)
    showNotification(sprintf("Generated %d files for %d crop(s).",
                             nrow(ftab), length(input$crops)), type = "message")
    output$files <- renderTable(ftab)
  })

  # helper: grid database for a crop with its default cultivar (ALL grids)
  gdb_default <- function(crop) {
    meta <- remap_dssat_paths(crop_meta(registry, crop), input$dssat)
    tv <- tryCatch(extract_filex(meta$template), error = function(e) list(cultivar = "IB0001"))
    list(meta = meta,
         gdb = assemble_grid_db(file.path(input$out, crop), crop,
                                tv$cultivar %||% "IB0001", input$y0))
  }

  observeEvent(input$info, {
    showModal(modalDialog(title = "How this works", easyClose = TRUE, size = "l",
      HTML(paste(
        "<b>Step 1 - Load:</b> set the grid shapefile, DSSAT install folder and weather folder, then click Load.<br>",
        "<b>Step 2 - Crops:</b> tick the crop(s).<br>",
        "<b>Step 3 - Generate:</b> creates one input folder per crop (edit the CSVs / Excel there).<br><br>",
        "<b>Step 4A - Calibrate (all grids) - do this first:</b><br>",
        "&nbsp;&nbsp;<b>1. Screen existing cultivars</b> - runs every existing cultivar over all grids and",
        " reports <b>RMSE, d, R2, NSE PER COUNTRY</b> (country x variety).<br>",
        "&nbsp;&nbsp;<b>2. Preview combinations</b> (optional) - preview/select specific combinations to test.<br>",
        "&nbsp;&nbsp;<b>3. Run calibration</b> runs the 3 steps over all grids:<br>",
        "&nbsp;&nbsp;&nbsp;&nbsp;<b>Step 1</b> - cultivars recommended for each country, scored per country.<br>",
        "&nbsp;&nbsp;&nbsp;&nbsp;<b>Step 2</b> - every cultivar in every country (full country x variety matrix).<br>",
        "&nbsp;&nbsp;&nbsp;&nbsp;<b>Step 3</b> - takes the coefficient range of the BEST cultivars (never",
        " exceeding their high/low) and runs combinations within it -> ranked set (RMSE/d/R2/NSE).<br>",
        "&nbsp;&nbsp;(Cassava / no-country crops skip Step 1.)<br><br>",
        "<b>Step 4B - Simulate (all grids):</b><br>",
        "&nbsp;&nbsp;<b>Build FileX</b> then <b>Run model</b> - simulate and write the yield map (GeoTIFF).<br><br>",
        "<i>Advanced:</i> by default the sensitive coefficients are calibrated; use",
        " 'Show / choose coefficients' to change that.<br>",
        "<i>Big runs:</i> for all crops x thousands of grids x many combinations, use the",
        " command-line scripts / HPC - the app is for setting up and testing."))))
  })

  observeEvent(input$build, {
    if (is.null(gridv())) { showNotification("Load a shapefile (Step 1).", type = "error"); return() }
    logs <- character(0)
    withProgress(message = "Building FileX", value = 0, {
      for (crop in input$crops) {
        incProgress(1 / length(input$crops), detail = crop)
        gm <- gdb_default(crop); od <- file.path(out_root, "filex", crop)
        info <- tryCatch(build_filex_chunked(gm$meta, gm$gdb, od,
                   nyers = max(1L, input$y1 - input$y0 + 1L), start_year = input$y0),
                   error = function(e) { logs <<- c(logs, paste("FAIL", crop, conditionMessage(e))); NULL })
        if (!is.null(info))
          logs <- c(logs, sprintf("Built %-10s %d FileX (%d grids) -> %s",
                                  crop, length(info), nrow(gm$gdb), od))
      }
    })
    output$simlog <- renderText(paste(logs, collapse = "\n"))
  })

  observeEvent(input$runm, {
    if (is.null(gridv())) { showNotification("Load first.", type = "error"); return() }
    logs <- character(0)
    withProgress(message = "Running model", value = 0, {
      for (crop in input$crops) {
        incProgress(1 / length(input$crops), detail = crop)
        gm <- gdb_default(crop); wd <- file.path(out_root, "runs", crop)
        res <- tryCatch(run_grid(gm$meta, gm$gdb, input$weather, wd),
                 error = function(e) { logs <<- c(logs, paste("FAIL", crop, conditionMessage(e))); NULL })
        if (!is.null(res)) {
          tif <- file.path(out_root, "rasters", paste0(crop, "_yield.tif"))
          tryCatch(write_yield_raster(data.frame(lon = res$lon, lat = res$lat, sim = res$sim),
                   tif, varname = paste0(crop, "_yield")), error = function(e) NULL)
          ok <- res[is.finite(res$sim), ]
          logs <- c(logs, sprintf("Ran %-10s %d/%d grids, yield %.0f-%.0f kg/ha -> %s",
                                  crop, nrow(ok), nrow(res),
                                  suppressWarnings(min(ok$sim)), suppressWarnings(max(ok$sim)), tif))
        }
      }
    })
    output$simlog <- renderText(paste(logs, collapse = "\n"))
  })

  # Step 1: run every existing cultivar over all grids and show per-cultivar
  # agreement indices (RMSE, d, R2, NSE); select a row to calibrate around it.
  observeEvent(input$screen, {
    if (is.null(gridv())) { showNotification("Load a shapefile first.", type = "error"); return() }
    crop <- input$crops[1]
    meta <- remap_dssat_paths(crop_meta(registry, crop), input$dssat)
    od <- tryCatch(prepare_observations(input$obs, crop, agg = "mean"), error = function(e) NULL)
    if (is.null(od)) { showNotification("Cannot read observations CSV.", type = "error"); return() }
    obs <- data.frame(GridID = od$GridID, yield_obs = od$yield_obs, country = od$country,
                      stringsAsFactors = FALSE)
    gdb <- gdb_default(crop)$gdb
    obsA <- data.frame(GridID = gdb$grid_id,
      yield_obs = obs$yield_obs[match(gdb$grid_id, obs$GridID)],
      country = obs$country[match(gdb$grid_id, obs$GridID)], stringsAsFactors = FALSE)
    sc <- NULL
    withProgress(message = sprintf("Screening existing cultivars of %s over ALL grids", crop),
                 value = 0.3, {
      sc <- tryCatch(screen_varieties(crop, meta, gdb, obsA, cultivars_long, input$weather,
              file.path(out_root, "calibration", crop, "screen")),
              error = function(e) { showNotification(paste("Screen error:",
                conditionMessage(e)), type = "error"); NULL })
    })
    if (is.null(sc) || is.null(sc$country_variety)) return()
    cv <- sc$country_variety[order(sc$country_variety$country, sc$country_variety$RMSE), ]
    screenv(cv)
    showNotification("Screening done (indices per country x variety). Run calibration for the 3 steps.",
                     type = "message")
    if (has_dt) output$screentab <- DT::renderDT(cv, selection = "single",
                                                 options = list(pageLength = 12))
    else output$screentab_plain <- renderTable(cv)
  })

  # Show the calibratable coefficients (with the cultivar-derived range) for the
  # first selected crop, as a selectable table.
  observeEvent(input$caloptions, {
    crop <- input$crops[1]
    cal <- tryCatch(calibratable_coefficients(file.path(input$out, crop), "cultivars"),
                    error = function(e) { showNotification(paste("Generate inputs first:",
                      conditionMessage(e)), type = "error"); NULL })
    if (is.null(cal)) return()
    calv(cal)
    total <- prod(cal$n_values)
    showNotification(sprintf("%s: %d coefficients; full grid = %s combos (LHS uses the number you set).",
                             crop, nrow(cal), format(total, big.mark = ",")), type = "message")
    if (has_dt) output$coeftab <- DT::renderDT(cal, selection = "multiple",
                                               options = list(dom = "t", pageLength = 20))
    else output$coeftab_plain <- renderTable(cal)
  })

  # Generate and show the candidate combinations (using the selected coefficients
  # and the number of combos), for the user to pick rows to run.
  observeEvent(input$preview, {
    crop <- input$crops[1]
    sel <- if (has_dt) input$coeftab_rows_selected else NULL
    params <- if (!is.null(calv()) && length(sel)) calv()$param[sel] else NULL
    # centre combinations on the cultivar selected in the screening table (if any)
    base <- NULL
    selc <- if (has_dt) input$screentab_rows_selected else NULL
    if (!is.null(screenv()) && length(selc)) {
      cname <- screenv()$variety[selc]
      cw <- tryCatch(cultivars_wide(cultivars_long, crop), error = function(e) NULL)
      if (!is.null(cw)) { row <- cw[cw$variety_name == cname, , drop = FALSE]
        if (nrow(row)) base <- as.list(row[1, setdiff(names(row), c("crop", "variety_name"))]) }
    }
    pv <- tryCatch(preview_combos(file.path(input$out, crop), method = "lhs",
                     n = input$ncomb, params = params, base = base),
                   error = function(e) { showNotification(paste("Preview failed:",
                     conditionMessage(e)), type = "error"); NULL })
    if (is.null(pv)) return()
    combosv(pv)
    showNotification(sprintf("%d combinations of {%s}%s. Select rows, then Run calibration.",
                     nrow(pv$table), paste(pv$params, collapse = ", "),
                     if (!is.null(base)) " around the selected cultivar" else ""),
                     type = "message")
    if (has_dt) output$combotab <- DT::renderDT(pv$table, selection = "multiple",
                                                options = list(pageLength = 10))
    else output$combotab_plain <- renderTable(pv$table)
  })

  observeEvent(input$calib, {
    if (is.null(gridv())) { showNotification("Load first.", type = "error"); return() }
    crop <- input$crops[1]
    meta <- remap_dssat_paths(crop_meta(registry, crop), input$dssat)
    od <- tryCatch(prepare_observations(input$obs, crop, agg = "mean"), error = function(e) NULL)
    if (is.null(od)) { showNotification("Cannot read observations CSV.", type = "error"); return() }
    obs <- data.frame(GridID = od$GridID, yield_obs = od$yield_obs, country = od$country,
                      stringsAsFactors = FALSE)
    out <- file.path(out_root, "calibration", crop)
    # optional: specific combinations selected in the preview table feed Step 3
    combos_sel <- NULL
    if (!is.null(combosv())) {
      sc <- if (has_dt) input$combotab_rows_selected else NULL
      if (length(sc)) combos_sel <- combosv()$combos[sc]
    }
    res <- NULL
    withProgress(message = sprintf("3-step calibration of %s over ALL grids", crop),
                 value = 0.2, {
      res <- tryCatch(three_step_calibration(crop, meta, file.path(input$out, crop),
                input$weather, obs, cultivars_long, out,
                opts = list(combos = combos_sel, n = input$ncomb, year = input$y0)),
                error = function(e) { showNotification(paste("Calibration error:",
                  conditionMessage(e)), type = "error"); NULL })
    })
    if (!is.null(res)) {
      output$step1 <- renderTable(res$step1)
      output$step2 <- renderTable(utils::head(res$step2, 40))
      output$step3 <- renderTable(utils::head(res$step3, 15))
      output$simlog <- renderText(sprintf(
        "3-step calibration done for %s. Best cultivars -> range: %s.\nReports: %s/recommendations.xlsx (step1 / step2 / step3 sheets).",
        crop, paste(res$best_cultivars, collapse = ", "), out))
    }
  })
}

shinyApp(ui, server)
