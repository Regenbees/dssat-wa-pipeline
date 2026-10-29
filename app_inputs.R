# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-13 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : app_inputs.R
# =============================================================================
# ============================================================================
# DSSAT gridded-input EDITOR -- map-driven Shiny interface.
# Draw/lasso-select grid cells on a map, fill management inputs (fertilizer,
# irrigation, cultivar, tillage, ...) for the selection, and write them back
# into the per-grid CSVs that feed FileX. Then generate the .CSX files.
#
# Launch:   Rscript run_input_editor.R        (from the dssat-autocal folder)
# ============================================================================
library(shiny)
has_lf     <- requireNamespace("leaflet", quietly = TRUE)
has_lfx    <- requireNamespace("leaflet.extras", quietly = TRUE)
has_browse <- requireNamespace("shinyFiles", quietly = TRUE)
has_dt     <- requireNamespace("DT", quietly = TRUE)
if (has_lf)     library(leaflet)
if (has_browse) library(shinyFiles)

app_root <- getwd()
source(file.path(app_root, "R", "pipeline.R")); load_autocal(file.path(app_root, "R"))
codes <- load_dssat_codes(file.path(app_root, "data", "codes", "dssat_codes.csv"),
                          "C:/DSSAT48")   # human-readable pick-lists -> DSSAT codes

np <- function(...) normalizePath(file.path(app_root, ...), mustWork = FALSE)
# a bundled ./project (shared copy) wins over ../project (dev repo layout)
def_out  <- if (dir.exists(file.path(app_root, "project"))) np("project") else np("..", "project")
roots <- if (has_browse) c(Home = normalizePath("~", mustWork = FALSE),
                           shinyFiles::getVolumes()()) else NULL

path_row <- function(id, label, value) {
  btn <- if (has_browse) shinyDirButton(paste0(id, "_btn"), "Browse",
                                        paste("Choose", label)) else NULL
  tagList(tags$label(label),
          fluidRow(column(9, textInput(id, NULL, value)), column(3, btn)))
}
# browse for a single file (a .shp)
file_row <- function(id, label) {
  btn <- if (has_browse) shinyFilesButton(paste0(id, "_btn"), "Browse",
                          paste("Choose", label), multiple = FALSE) else NULL
  tagList(tags$label(label),
          fluidRow(column(9, textInput(id, NULL, "")), column(3, btn)))
}

# crop sub-folders under a project dir that actually have a grid_main.csv
crops_available <- function(dir) {
  if (!dir.exists(dir)) return(character(0))
  subs <- list.dirs(dir, recursive = FALSE, full.names = TRUE)
  basename(subs[file.exists(file.path(subs, "grid_main.csv"))])
}

ui <- fluidPage(
  titlePanel("DSSAT input editor - select grids on the map, fill inputs"),
  sidebarLayout(
    sidebarPanel(width = 4,
      path_row("out", "Project folder (per-crop input CSVs)", def_out),
      fluidRow(column(7, selectInput("crop", "Crop", choices = crops_available(def_out))),
               column(5, br(), actionButton("load", "Load", class = "btn-primary"))),
      file_row("gridshp", "Grid shapefile (optional, .shp)"),
      file_row("adminshp", "Admin boundary shapefile (optional, .shp)"),
      tags$hr(),
      helpText(tags$b("1."), " Select grids: draw a rectangle/polygon (lasso) on the map, click cells,",
               " or pick an admin unit below."),
      textOutput("selinfo"),
      actionButton("clearsel", "Clear selection"), actionButton("selall", "Select all"),
      uiOutput("adminui"),
      tags$hr(),
      helpText(tags$b("2."), " Choose what to fill, tick the fields you want to set, enter values."),
      selectInput("category", "Input category", choices = names(IE_CATEGORIES)),
      conditionalPanel("['fertilizer','organic','irrigation','tillage','chemical'].indexOf(input.category) > -1",
        selectInput("app", "Application slot", choices = c(1, 2, 3))),
      uiOutput("form"),
      actionButton("apply", "Apply to selected grids", class = "btn-success"),
      tags$hr(),
      helpText(tags$b("3."), " Save the edited input CSVs. The FileX (.CSX) is built",
               " separately from these CSVs by the builder in the main app / scripts."),
      actionButton("save", "Save CSVs", class = "btn-primary"),
      br(), br(), verbatimTextOutput("log")
    ),
    mainPanel(width = 8,
      if (has_lf) leaflet::leafletOutput("map", height = 500) else
        div(style = "color:#b00", "Install the 'leaflet' and 'leaflet.extras' R packages to use the map."),
      tags$h5("Allocation progress"),
      tags$b(textOutput("coverage", inline = TRUE)),
      tableOutput("coveragetab"),
      tags$h5("Changes applied this session"),
      if (has_dt) DT::DTOutput("changes") else tableOutput("changes_plain")
    )
  )
)

server <- function(input, output, session) {
  if (has_browse) {
    shinyDirChoose(input, "out_btn", roots = roots)
    shinyFileChoose(input, "gridshp_btn", roots = roots, filetypes = c("shp"))
    shinyFileChoose(input, "adminshp_btn", roots = roots, filetypes = c("shp"))
  }
  observeEvent(input$out_btn, {
    if (has_browse) { p <- shinyFiles::parseDirPath(roots, input$out_btn)
      if (length(p)) { updateTextInput(session, "out", value = p)
        updateSelectInput(session, "crop", choices = crops_available(p)) } } })
  observeEvent(input$gridshp_btn, {
    if (has_browse) { f <- shinyFiles::parseFilePaths(roots, input$gridshp_btn)
      if (nrow(f)) updateTextInput(session, "gridshp", value = as.character(f$datapath)) } })
  observeEvent(input$adminshp_btn, {
    if (has_browse) { f <- shinyFiles::parseFilePaths(roots, input$adminshp_btn)
      if (nrow(f)) updateTextInput(session, "adminshp", value = as.character(f$datapath)) } })
  observeEvent(input$out, updateSelectInput(session, "crop", choices = crops_available(input$out)))

  tabsv   <- reactiveVal(NULL)     # named list of input CSV tables
  boundsv <- reactiveVal(NULL)     # cell rectangle bounds
  cultv   <- reactiveVal(NULL)     # available cultivar names
  selv    <- reactiveVal(character(0))
  changev <- reactiveVal(NULL)
  dirtyv  <- reactiveVal(FALSE)    # unsaved edits?
  gridsfv <- reactiveVal(NULL)     # optional grid shapefile (sf)
  adminv  <- reactiveVal(NULL)     # optional admin boundary shapefile (sf)
  adminmapv <- reactiveVal(NULL)   # grid_id -> admin unit assignment
  assignedv <- reactiveVal(list()) # category -> grid_ids that have received inputs

  crop_dir <- reactive(file.path(input$out, input$crop))

  observeEvent(input$load, {
    tabs <- tryCatch(ie_load(crop_dir()), error = function(e) {
      showNotification(conditionMessage(e), type = "error"); NULL })
    if (is.null(tabs)) return()
    tabsv(tabs); boundsv(ie_cell_bounds(tabs$grid_main))
    selv(character(0)); changev(NULL); dirtyv(FALSE); assignedv(list())
    cf <- file.path(crop_dir(), "cultivars_initial.csv")   # optional
    ci <- if (file.exists(cf)) suppressWarnings(tryCatch(
            utils::read.csv(cf, stringsAsFactors = FALSE), error = function(e) NULL)) else NULL
    cn <- if (!is.null(ci) && "variety_name" %in% names(ci)) unique(ci$variety_name) else character(0)
    cultv(cn)
    showNotification(sprintf("Loaded %d grids for %s.", nrow(tabs$grid_main), input$crop),
                     type = "message")
  })

  # ---- optional shapefiles --------------------------------------------------
  observeEvent(input$gridshp, {
    p <- input$gridshp
    if (!nzchar(p) || !file.exists(p)) { gridsfv(NULL); return() }
    sfp <- tryCatch(ie_read_polys(p), error = function(e) {
      showNotification(paste("Grid shapefile:", conditionMessage(e)), type = "error"); NULL })
    gridsfv(sfp)
    if (!is.null(sfp)) showNotification(sprintf("Grid shapefile: %d features.", nrow(sfp)),
                                        type = "message")
  })
  observeEvent(input$adminshp, {
    p <- input$adminshp
    if (!nzchar(p) || !file.exists(p)) { adminv(NULL); return() }
    sfp <- tryCatch(ie_read_polys(p), error = function(e) {
      showNotification(paste("Admin shapefile:", conditionMessage(e)), type = "error"); NULL })
    adminv(sfp)
    if (!is.null(sfp)) showNotification(sprintf("Admin boundaries: %d units.", nrow(sfp)),
                                        type = "message")
  })

  # admin controls appear once an admin shapefile loads. STATIC (depends only on
  # adminv) so it is not rebuilt when the assignment recomputes -- that rebuild
  # was resetting the pickers and making selection feel unstable.
  output$adminui <- renderUI({
    a <- adminv(); if (is.null(a)) return(NULL)
    cols <- ie_admin_name_cols(a)
    tagList(tags$hr(),
      helpText(tags$b("Select grids by admin boundary")),
      selectInput("adminnamecol", "Admin name field", choices = cols, selected = cols[1]),
      selectInput("adminunit", "Admin unit", choices = character(0)),
      fluidRow(column(7, actionButton("selar", "Add grids in admin unit")),
               column(5, checkboxInput("adminonly", "Replace", FALSE))),
      helpText(tags$small('"Replace" ticked = start a fresh selection from this unit; ',
               "unticked = ADD this unit to whatever is already selected.")),
      textOutput("admininfo"))
  })

  # (Re)compute grid -> admin whenever the shapefile, grids or name field change,
  # then refresh the unit dropdown IN PLACE (no UI rebuild -> stable selection).
  observe({
    a <- adminv(); gm <- tabsv()$grid_main; nc <- input$adminnamecol
    if (is.null(a) || is.null(gm) || is.null(nc)) { adminmapv(NULL); return() }
    am <- tryCatch(ie_admin_assign(gm, a, nc), error = function(e) NULL)
    adminmapv(am)
    if (!is.null(am)) {
      units <- sort(unique(stats::na.omit(am$admin)))
      isolate(updateSelectInput(session, "adminunit", choices = units,
                                selected = if (input$adminunit %in% units) input$adminunit else units[1]))
    }
  })

  output$admininfo <- renderText({
    am <- adminmapv(); if (is.null(am)) return("Reading boundaries...")
    unit <- input$adminunit
    ng <- if (!is.null(unit)) sum(!is.na(am$admin) & am$admin == unit) else 0L
    sprintf("%d grids in '%s'.  %d of %d grids fall inside admin units (%d outside).",
            ng, unit %||% "", sum(!is.na(am$admin)), nrow(am), sum(is.na(am$admin)))
  })

  observeEvent(input$selar, {
    am <- adminmapv()
    if (is.null(am)) { showNotification("Load an admin shapefile first.", type = "error"); return() }
    g <- am$grid_id[!is.na(am$admin) & am$admin == input$adminunit]
    if (!length(g)) { showNotification(sprintf("No grids fall inside '%s'.", input$adminunit),
                                       type = "warning"); return() }
    new <- if (isTRUE(input$adminonly)) g else union(selv(), g)
    selv(new)
    showNotification(sprintf("Added %d grids in %s. Selected: %d.",
                             length(g), input$adminunit, length(new)), type = "message")
  })

  # ---- map -----------------------------------------------------------------
  # Base map is built ONCE (no data dependency) so it paints immediately; the
  # grid markers are added afterwards via a proxy. SVG markers (the default
  # renderer) draw reliably for a few thousand grids; canvas markers were not
  # painting on load.
  output$map <- leaflet::renderLeaflet({
    m <- leaflet::leaflet() |>
      leaflet::addTiles() |> leaflet::setView(0, 15, 2) |>
      leaflet::addLegend("bottomright", colors = c("#2c7fb8", "#31a354", "#d7191c"),
        labels = c("Not allocated", "Allocated (inputs set)", "Current selection"),
        opacity = 0.9, title = "Grids")
    if (has_lfx) m <- leaflet.extras::addDrawToolbar(m, targetGroup = "draw",
      polylineOptions = FALSE, circleOptions = FALSE, markerOptions = FALSE,
      circleMarkerOptions = FALSE, rectangleOptions = TRUE, polygonOptions = TRUE,
      editOptions = leaflet.extras::editToolbarOptions())
    m
  })

  # persistent GREEN layer for grids that have received inputs (stays visible as
  # you move to other admin units); redrawn whenever the allocation changes
  observe({
    b <- boundsv(); if (is.null(b) || !has_lf) return()
    alloc <- unique(unlist(assignedv()))
    pr <- leaflet::leafletProxy("map") |> leaflet::clearGroup("alloc")
    if (length(alloc)) { ba <- b[b$grid_id %in% alloc, ]
      pr |> leaflet::addCircleMarkers(lng = ba$lon, lat = ba$lat, group = "alloc",
        radius = 4, stroke = FALSE, fillColor = "#31a354", fillOpacity = 0.85) }
  })

  # draw the grid cells as canvas circle markers once a crop is loaded
  observe({
    b <- boundsv(); if (!has_lf || is.null(b)) return()
    if (!is.null(gridsfv())) return()           # grid shapefile drawn as polygons instead
    leaflet::leafletProxy("map") |> leaflet::clearGroup("grids") |>
      leaflet::addCircleMarkers(lng = b$lon, lat = b$lat, layerId = b$grid_id,
        group = "grids", radius = 4, stroke = FALSE, fillColor = "#2c7fb8",
        fillOpacity = 0.6) |>
      leaflet::fitBounds(min(b$lng1), min(b$lat1), max(b$lng2), max(b$lat2))
  })

  # draw rectangle / polygon -> add grids inside to the selection
  observeEvent(input$map_draw_new_feature, {
    gm <- tabsv()$grid_main; if (is.null(gm)) return()
    hit <- tryCatch(ie_grids_in_feature(gm, input$map_draw_new_feature),
                    error = function(e) character(0))
    selv(union(selv(), hit))
  })
  # click a cell -> toggle it;  click an admin polygon -> add its grids
  observeEvent(input$map_shape_click, {
    id <- input$map_shape_click$id; if (is.null(id)) return()
    if (startsWith(as.character(id), "admin::")) {
      am <- adminmapv(); if (is.null(am)) return()
      unit <- sub("^admin::", "", id)
      g <- am$grid_id[!is.na(am$admin) & am$admin == unit]
      selv(union(selv(), g))
      if (length(g)) showNotification(sprintf("Added %d grids in %s.", length(g), unit),
                                      type = "message")
      return()
    }
    cur <- selv(); selv(if (id %in% cur) setdiff(cur, id) else c(cur, id))
  })

  # replace inferred rectangles with true grid polygons when a grid shapefile loads
  observe({
    g <- gridsfv(); gm <- tabsv()$grid_main; if (!has_lf || is.null(gm)) return()
    pr <- leaflet::leafletProxy("map")
    if (is.null(g)) return()
    idc <- ie_grid_id_col(g)
    lid <- if (!is.na(idc)) as.character(g[[idc]]) else paste0("g", seq_len(nrow(g)))
    bb <- sf::st_bbox(g)
    pr |> leaflet::clearGroup("grids") |>
      leaflet::addPolygons(data = g, layerId = lid, group = "grids", weight = 0.5,
        color = "#2c7fb8", fillColor = "#2c7fb8", fillOpacity = 0.15) |>
      leaflet::fitBounds(bb[["xmin"]], bb[["ymin"]], bb[["xmax"]], bb[["ymax"]])
  })

  # draw admin boundaries as a clickable overlay (outline only, so cell clicks pass through)
  observe({
    a <- adminv(); if (!has_lf) return()
    pr <- leaflet::leafletProxy("map") |> leaflet::clearGroup("admin")
    if (is.null(a) || is.null(input$adminnamecol)) return()
    nm <- as.character(a[[input$adminnamecol]])
    pr |> leaflet::addPolygons(data = a, layerId = paste0("admin::", nm), group = "admin",
      label = nm, fill = FALSE, weight = 2, color = "#e6550d", opacity = 0.9)
  })
  observeEvent(input$clearsel, selv(character(0)))
  observeEvent(input$selall, { gm <- tabsv()$grid_main; if (!is.null(gm)) selv(gm$grid_id) })

  # redraw the highlight layer when the selection changes
  observe({
    b <- boundsv(); if (is.null(b) || !has_lf) return()
    sel <- selv(); pr <- leaflet::leafletProxy("map") |> leaflet::clearGroup("sel")
    if (length(sel)) { bs <- b[b$grid_id %in% sel, ]
      pr |> leaflet::addCircleMarkers(lng = bs$lon, lat = bs$lat, group = "sel",
        radius = 5, stroke = TRUE, weight = 1, color = "#d7191c",
        fillColor = "#d7191c", fillOpacity = 0.9) }
  })

  output$selinfo <- renderText({
    n <- length(selv()); tot <- if (is.null(tabsv())) 0 else nrow(tabsv()$grid_main)
    sprintf("Selected: %d / %d grids.%s", n, tot, if (dirtyv()) "  (unsaved edits)" else "")
  })

  # ---- dynamic form for the chosen category --------------------------------
  output$form <- renderUI({
    tabs <- tabsv(); if (is.null(tabs)) return(helpText("Load a crop first."))
    cat <- input$category; fi <- ie_fields(tabs, cat)
    if (is.null(fi)) return(NULL)
    app <- suppressWarnings(as.integer(input$app)); if (is.na(app)) app <- 1L
    sel <- selv()
    rows <- lapply(seq_len(nrow(fi)), function(i) {
      f <- fi$field[i]
      cur <- ie_current(tabs, cat, f, app, sel)
      curtxt <- if (length(cur) && !is.na(cur)) as.character(cur) else ""
      widget <- if (f == "cultivar")
                  selectizeInput(paste0("fld_", f), NULL,
                    choices = unique(c("(keep default -99)" = "-99", cultv(),
                                       if (nzchar(curtxt) && curtxt != "-99") curtxt)),
                    selected = if (nzchar(curtxt)) curtxt else "-99",
                    options = list(create = TRUE,
                      placeholder = "pick a variety or type a DSSAT cultivar code"))
                else if (f %in% names(IE_FIELD_KIND))            # DSSAT pick-list
                  selectInput(paste0("fld_", f), NULL,
                              choices = ie_code_choices(codes, f, curtxt), selected = curtxt)
                else if (fi$is_text[i])
                  textInput(paste0("fld_", f), NULL, value = curtxt)
                else
                  numericInput(paste0("fld_", f), NULL,
                               value = suppressWarnings(as.numeric(curtxt)))
      lab <- if (nzchar(fi$desc[i])) fi$desc[i] else f     # full DSSAT description
      fluidRow(
        column(1, checkboxInput(paste0("set_", f), NULL, value = FALSE)),
        column(5, tags$span(lab, tags$br(),
                            tags$small(style = "color:#888", sprintf("DSSAT: %s", f)))),
        column(6, widget))
    })
    hint <- if (cat == "cultivar")
      helpText(tags$b("Cultivar:"), " pick a variety defined for this crop (from",
               " cultivars_initial.csv, e.g. SAMMAZ-15), or type a DSSAT cultivar",
               " code (INGENO) from the crop's .CUL file. Leave as", tags$b("-99"),
               " to keep the build/calibration default.")
      else helpText("tick the box to set a field; the DSSAT code is shown in grey")
    tagList(hint, rows)
  })

  # ---- apply -> update in-memory tables ------------------------------------
  observeEvent(input$apply, {
    tabs <- tabsv(); sel <- selv()
    if (is.null(tabs)) { showNotification("Load a crop first.", type = "error"); return() }
    if (!length(sel)) { showNotification("Select grids on the map first.", type = "error"); return() }
    cat <- input$category; fi <- ie_fields(tabs, cat)
    app <- suppressWarnings(as.integer(input$app)); if (is.na(app)) app <- 1L
    vals <- list()
    for (f in fi$field) if (isTRUE(input[[paste0("set_", f)]])) vals[[f]] <- input[[paste0("fld_", f)]]
    if (!length(vals)) { showNotification("Tick at least one field to set.", type = "error"); return() }
    res <- tryCatch(ie_apply(tabs, cat, sel, vals, app), error = function(e) {
      showNotification(conditionMessage(e), type = "error"); NULL })
    if (is.null(res)) return()
    tabsv(res$tabs); dirtyv(TRUE)
    ch <- res$changes                                   # annotate codes with meaning
    ch$meaning <- codes$description[match(ch$value, codes$code)]
    ch$meaning[is.na(ch$meaning)] <- ""
    changev(rbind(changev(), ch))
    a <- assignedv(); a[[cat]] <- union(a[[cat]] %||% character(0), sel); assignedv(a)  # track coverage
    showNotification(sprintf("Set %d field(s) on %d grid(s).", length(vals), length(sel)),
                     type = "message")
  })

  render_changes <- function() changev()
  if (has_dt) output$changes <- DT::renderDT(render_changes(),
                options = list(dom = "tp", pageLength = 8))
  else output$changes_plain <- renderTable(render_changes())

  # ---- allocation progress: how many grids have received inputs -------------
  output$coverage <- renderText({
    gm <- tabsv()$grid_main; if (is.null(gm)) return("Load a crop to begin.")
    tot <- nrow(gm); touched <- unique(unlist(assignedv()))
    sprintf("Allocated (>=1 input): %d / %d grids.   Remaining: %d.",
            length(touched), tot, tot - length(touched))
  })
  output$coveragetab <- renderTable({
    a <- assignedv(); gm <- tabsv()$grid_main
    if (is.null(gm) || !length(a)) return(NULL)
    tot <- nrow(gm)
    data.frame(category = names(a),
               grids_assigned = vapply(a, length, 0L),
               remaining = tot - vapply(a, length, 0L),
               row.names = NULL)
  })

  # ---- save + generate FileX ------------------------------------------------
  observeEvent(input$save, {
    tabs <- tabsv(); if (is.null(tabs)) { showNotification("Load a crop first.", type = "error"); return() }
    ie_write(tabs, crop_dir()); dirtyv(FALSE)
    output$log <- renderText(sprintf("Saved %d input CSVs to %s\nBuild the FileX from these with the main app / scripts.",
                                     length(tabs), crop_dir()))
  })
}

if (has_lf) shinyApp(ui, server) else
  shinyApp(ui, function(input, output, session)
    showNotification("Install 'leaflet' + 'leaflet.extras'.", duration = NULL))
