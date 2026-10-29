# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-17 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/input_editor.R
# =============================================================================
# Grid Input Editor helpers: map-driven editing of the per-grid DSSAT input CSVs.
#
# Load the CSV tables a crop folder already holds (produced by generate_inputs),
# let the user pick grids on a map and fill values for chosen fields, then write
# the values back into the SAME CSVs (round-trip preserved). Filling a management
# also auto-toggles the matching simulation-control switch so it takes effect.
#
# Everything is keyed by grid_id. Wide multi-application fields live in app<k>_*
# columns; the editor targets one application slot at a time.

# --- Editable categories -> which CSV table and which columns -----------------
# single = one column per grid; wide = app<k>_<col> columns (per application).
IE_CATEGORIES <- list(
  cultivar = list(table = "grid_main",
    single = "cultivar", wide = character(0)),
  planting = list(table = "planting",
    single = c("plant_year", "plant_doy", "PLME", "PLDS", "PPOP", "PPOE", "PLRS",
               "PLRD", "PLDP", "PLWT", "PAGE", "PENV", "PLPH", "SPRL"),
    wide = character(0)),
  fertilizer = list(table = "fertilizer",
    single = character(0),
    wide = c("FDAP", "FMCD", "FACD", "FDEP", "FAMN", "FAMP", "FAMK")),
  organic = list(table = "organic",
    single = character(0),
    wide = c("RDAP", "RCOD", "RAMT", "RESN", "RESP", "RESK", "RINP", "RDEP")),
  irrigation = list(table = "irrigation",
    single = c("management", "EFIR", "IDEP", "ITHR", "IEPT", "IOFF", "IAME", "IAMT"),
    wide = c("IDAP", "IROP", "IRVAL")),
  tillage = list(table = "tillage",
    single = character(0), wide = c("TDAP", "TIMPL", "TDEP")),
  chemical = list(table = "chemical",
    single = character(0),
    wide = c("CDAP", "CHCOD", "CHAMT", "CHME", "CHDEP", "CHT")),
  initial_conditions = list(table = "initial_conditions",
    single = c("PCR", "ICDAT", "ICRT", "ICND", "ICRN", "ICRE", "ICWD", "ICRES",
               "ICREN", "ICREP", "ICRIP", "ICRID"),
    wide = character(0)),
  automatic_management = list(table = "automatic_management",
    single = c("PFRST", "PLAST", "PH2OL", "PH2OU", "PH2OD", "PSTMX", "PSTMN",
               "IMDEP", "ITHRL", "ITHRU", "IROFF", "IMETH", "IRAMT", "IREFF",
               "NMDEP", "NMTHR", "NAMNT", "NCODE", "NAOFF", "RIPCN", "RTIME",
               "RIDEP", "HFRST", "HLAST", "HPCNP", "HPCNR"),
    wide = character(0)),
  sim_controls = list(table = "simulation_controls",
    single = c("WATER", "NITRO", "SYMBI", "PHOSP", "POTAS", "DISES", "CHEM",
               "TILL", "CO2", "WTHER", "INCON", "LIGHT", "EVAPO", "INFIL",
               "PHOTO", "HYDRO", "NSWIT", "MESOM", "MESEV", "MESOL", "PLANT",
               "IRRIG", "FERTI", "RESID", "HARVS"),
    wide = character(0))
)

# DSSAT code/character fields. Their columns are initialised numeric (-99) in the
# CSVs, so we must know they hold TEXT before writing a code like "FE005".
IE_TEXT_FIELDS <- c("cultivar", "management", "PLME", "PLDS", "FMCD", "FACD",
  "RCOD", "IOFF", "IAME", "IROP", "TIMPL", "CHCOD", "CHME", "CHT", "PCR",
  "IROFF", "IMETH", "NCODE", "NAOFF")

# Filling category X flips these simulation_controls switches to "on" for the
# selected grids, so the management is actually simulated.
IE_AUTOSWITCH <- list(
  fertilizer = c(FERTI = "R", NITRO = "Y"),
  organic    = c(RESID = "R"),
  irrigation = c(IRRIG = "R", WATER = "Y"),
  tillage    = c(TILL = "Y"),
  chemical   = c(CHEM = "Y")
)

# ---- load every input CSV a crop folder has, keyed by table name ------------
ie_load <- function(crop_dir) {
  want <- unique(c("grid_main", vapply(IE_CATEGORIES, function(x) x$table, "")))
  tabs <- list()
  for (nm in want) {
    f <- file.path(crop_dir, paste0(nm, ".csv"))
    # read_input_csv keeps DSSAT code columns as text (a column of "F" would
    # otherwise be read as logical FALSE and saved back as "FALSE")
    if (file.exists(f)) tabs[[nm]] <- read_input_csv(f)
  }
  if (is.null(tabs$grid_main))
    stop("No grid_main.csv in ", crop_dir, " -- generate inputs for this crop first.")
  tabs
}

# ---- lat/lon cell rectangle bounds for the map ------------------------------
# Infer the cell size from the coordinate spacing (default 10 arc-min = 1/6 deg).
ie_cell_bounds <- function(grid_main, res = NULL) {
  gm <- grid_main
  guess <- function(v) { u <- sort(unique(round(v, 6))); d <- diff(u)
    d <- d[d > 1e-6]; if (length(d)) stats::median(d) else 1/6 }
  rlon <- res %||% guess(gm$lon); rlat <- res %||% guess(gm$lat)
  data.frame(grid_id = gm$grid_id,
             lat1 = gm$lat - rlat/2, lat2 = gm$lat + rlat/2,
             lng1 = gm$lon - rlon/2, lng2 = gm$lon + rlon/2,
             lat = gm$lat, lon = gm$lon, stringsAsFactors = FALSE)
}

# ---- field metadata for the form: name, description, is-text, current value --
ie_fields <- function(tabs, category, grid_ids = NULL) {
  cat <- IE_CATEGORIES[[category]]
  tab <- tabs[[cat$table]]
  info <- function(f, wide) {
    col <- if (wide) paste0("app1_", f) else f       # sample col for the type
    is_txt <- f %in% IE_TEXT_FIELDS ||
              (!is.null(tab) && col %in% names(tab) && is.character(tab[[col]]))
    desc <- if (f %in% names(DSSAT_DESC)) DSSAT_DESC[[f]] else ""
    data.frame(field = f, wide = wide, is_text = is_txt, desc = desc,
               stringsAsFactors = FALSE)
  }
  rows <- c(lapply(cat$single, info, wide = FALSE),
            lapply(cat$wide,   info, wide = TRUE))
  if (!length(rows)) return(NULL)
  do.call(rbind, rows)
}

# current value of one field at the first selected grid (for pre-filling a box)
ie_current <- function(tabs, category, field, app, grid_ids) {
  cat <- IE_CATEGORIES[[category]]; tab <- tabs[[cat$table]]
  col <- if (field %in% cat$wide) sprintf("app%d_%s", app, field) else field
  if (is.null(tab) || !col %in% names(tab) || !length(grid_ids)) return(NA)
  tab[[col]][match(grid_ids[1], tab$grid_id)]
}

# ---- apply a set of values to the selected grids ----------------------------
# values: named list field -> value (only the fields the user ticked). `app` is
# the application slot (1..3) for wide fields. Returns list(tabs, changes).
ie_apply <- function(tabs, category, grid_ids, values, app = 1L) {
  cat <- IE_CATEGORIES[[category]]; nm <- cat$table
  tab <- tabs[[nm]]
  if (is.null(tab)) stop("No ", nm, ".csv loaded for this crop.")
  ridx <- which(tab$grid_id %in% grid_ids)
  if (!length(ridx)) stop("None of the selected grids are in ", nm, ".csv.")
  changes <- list()
  for (f in names(values)) {
    col <- if (f %in% cat$wide) sprintf("app%d_%s", app, f) else f
    is_txt <- f %in% IE_TEXT_FIELDS
    if (!col %in% names(tab)) tab[[col]] <- if (is_txt) "-99" else -99
    if (is_txt || is.character(tab[[col]])) {
      if (!is.character(tab[[col]])) tab[[col]] <- as.character(tab[[col]])  # -99 -> "-99"
      tab[[col]][ridx] <- as.character(values[[f]])
    } else {
      tab[[col]][ridx] <- suppressWarnings(as.numeric(values[[f]]))
    }
    changes[[length(changes) + 1L]] <- data.frame(table = nm, column = col,
      value = as.character(values[[f]]), n_grids = length(ridx), stringsAsFactors = FALSE)
  }
  tabs[[nm]] <- tab

  # auto-toggle the matching simulation-control switch(es)
  sw <- IE_AUTOSWITCH[[category]]
  if (!is.null(sw) && !is.null(tabs$simulation_controls)) {
    sc <- tabs$simulation_controls; sidx <- which(sc$grid_id %in% grid_ids)
    for (k in names(sw)) if (k %in% names(sc)) {
      sc[[k]][sidx] <- sw[[k]]
      changes[[length(changes) + 1L]] <- data.frame(table = "simulation_controls",
        column = k, value = paste0(sw[[k]], " (auto)"), n_grids = length(sidx),
        stringsAsFactors = FALSE)
    }
    tabs$simulation_controls <- sc
  }
  list(tabs = tabs, changes = do.call(rbind, changes))
}

# ---- write the (possibly edited) tables back to the crop folder -------------
ie_write <- function(tabs, crop_dir) {
  for (nm in names(tabs))
    utils::write.csv(tabs[[nm]], file.path(crop_dir, paste0(nm, ".csv")),
                     row.names = FALSE)
  invisible(crop_dir)
}

# ---- grids whose centre falls inside a drawn rectangle/polygon --------------
# feature = the GeoJSON feature from leaflet.extras draw (input$map_draw_new_feature)
ie_grids_in_feature <- function(grid_main, feature) {
  coords <- feature$geometry$coordinates[[1]]           # outer ring
  ring <- do.call(rbind, lapply(coords, function(p) c(p[[1]], p[[2]])))
  pts <- cbind(grid_main$lon, grid_main$lat)
  inside <- ie_point_in_poly(pts, ring)
  grid_main$grid_id[inside]
}

# ray-casting point-in-polygon (no sf dependency); poly = matrix[, c(lon,lat)]
ie_point_in_poly <- function(pts, poly) {
  x <- pts[, 1]; y <- pts[, 2]; n <- nrow(poly)
  inside <- logical(length(x))
  j <- n
  for (i in seq_len(n)) {
    xi <- poly[i, 1]; yi <- poly[i, 2]; xj <- poly[j, 1]; yj <- poly[j, 2]
    hit <- ((yi > y) != (yj > y)) &
           (x < (xj - xi) * (y - yi) / ((yj - yi) + 1e-12) + xi)
    inside <- xor(inside, hit)
    j <- i
  }
  inside
}

# ---- optional shapefiles: grid geometry + admin boundaries (needs sf) --------

# Read a shapefile as WGS84 polygons (drops Z/M, assumes 4326 if CRS missing).
ie_read_polys <- function(shp_path) {
  if (!requireNamespace("sf", quietly = TRUE)) stop("Package 'sf' is required for shapefiles.")
  x <- sf::st_read(shp_path, quiet = TRUE)
  x <- sf::st_zm(x, drop = TRUE)
  if (is.na(sf::st_crs(x))) sf::st_crs(x) <- 4326
  sf::st_make_valid(sf::st_transform(x, 4326))
}

# Attribute columns usable as an admin-unit name (non-geometry), best guess first.
ie_admin_name_cols <- function(admin_sf) {
  cols <- setdiff(names(admin_sf), attr(admin_sf, "sf_column"))
  pref <- c("NAME_1", "NAME_2", "NAME_0", "ADMIN", "admin", "NAME", "name",
            "shapeName", "COUNTRY", "Country", "STATE", "REGION")
  c(intersect(pref, cols), setdiff(cols, pref))
}

# Assign each grid centre to the admin polygon it falls inside -> grid_id, admin.
ie_admin_assign <- function(grid_main, admin_sf, namecol) {
  pts <- sf::st_as_sf(grid_main, coords = c("lon", "lat"), crs = 4326)
  ix <- suppressMessages(sf::st_within(pts, admin_sf))
  first <- vapply(ix, function(z) if (length(z)) z[1] else NA_integer_, integer(1))
  nm <- as.character(admin_sf[[namecol]])[first]
  data.frame(grid_id = grid_main$grid_id, admin = nm, stringsAsFactors = FALSE)
}

# Match a grid shapefile's features to the loaded grid_ids (guesses the id col).
ie_grid_id_col <- function(grid_sf) {
  cols <- setdiff(names(grid_sf), attr(grid_sf, "sf_column"))
  cand <- c("grid_id", "GridID", "gridid", "GRIDID", "Grid_id", "ID", "id", "Id")
  intersect(cand, cols)[1]
}

if (!exists("%||%")) `%||%` <- function(a, b) if (is.null(a) || length(a) == 0) b else a
