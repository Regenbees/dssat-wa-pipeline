# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/filex_extract.R
# =============================================================================
# Extract inputs from an existing DSSAT FileX into grid-database columns.
#
# This is the inverse of R/filex.R: it reads treatment 1 of a template
# experiment and returns the values (cultivar, soil, weather, planting,
# management) in the same schema the builder consumes -- so a FileX can be
# round-tripped (FileX -> database -> FileX) as a correctness check before real
# per-grid data is populated.

# Find the data row of a sub-block whose first-column level equals `level`.
.level_row <- function(sb, level) {
  for (r in sb$rows) {
    lv <- suppressWarnings(as.integer(get_line_value(r, sb$header,
                                                     header_names(sb$header)[1])))
    if (!is.na(lv) && lv == level) return(r)
  }
  NULL
}

.trt_level <- function(trt, key)
  as.integer(get_line_value(trt$rows[1], trt$header, resolve_col(trt$header, key)))

# Returns a one-row data.frame with the grid-database columns (no grid_id).
extract_filex <- function(path) {
  sec <- read_filex_sections(path)
  trt <- sub_blocks(get_section(sec, "\\*TREATMENTS"))[[1]]
  cu <- .trt_level(trt, "CU"); fl <- .trt_level(trt, "FL")
  mp <- .trt_level(trt, "MP"); sm <- .trt_level(trt, "SM")

  cul  <- sub_blocks(get_section(sec, "\\*CULTIVARS"))[[1]]
  crow <- .level_row(cul, cu)
  cultivar <- get_line_text(crow, cul$header, resolve_col(cul$header, "INGENO"))
  cname    <- get_line_text(crow, cul$header, resolve_col(cul$header, "CNAME"))

  flds <- sub_blocks(get_section(sec, "\\*FIELDS"))
  f1 <- .level_row(flds[[1]], fl); f2 <- .level_row(flds[[2]], fl)
  weather <- get_line_text(f1, flds[[1]]$header, resolve_col(flds[[1]]$header, "WSTA"))
  soil_id <- get_line_text(f1, flds[[1]]$header, resolve_col(flds[[1]]$header, "ID_SOIL"))
  lon <- as.numeric(get_line_value(f2, flds[[2]]$header, resolve_col(flds[[2]]$header, "XCRD")))
  lat <- as.numeric(get_line_value(f2, flds[[2]]$header, resolve_col(flds[[2]]$header, "YCRD")))
  elev <- as.numeric(get_line_value(f2, flds[[2]]$header, resolve_col(flds[[2]]$header, "ELEV")))

  pl <- sub_blocks(get_section(sec, "PLANTING"))[[1]]
  prow <- .level_row(pl, mp)
  plant_date  <- get_line_value(prow, pl$header, resolve_col(pl$header, "PDATE"))
  plant_pop   <- get_line_value(prow, pl$header, resolve_col(pl$header, "PPOP"))
  row_spacing <- get_line_value(prow, pl$header, resolve_col(pl$header, "PLRS"))
  plant_depth <- get_line_value(prow, pl$header, resolve_col(pl$header, "PLDP"))

  # management from the SIMULATION CONTROLS level referenced by the treatment
  irrigation <- "rainfed"; nitrogen <- "none"
  sim <- get_section(sec, "SIMULATION CONTROLS")
  if (!is.null(sim)) for (sb in sub_blocks(sim)) {
    key <- toupper(strsplit(trimws(sub("^@", "", sb$header)), "\\s+")[[1]][2])
    if (identical(key, "MANAGEMENT")) {
      r <- .level_row(sb, sm)
      if (!is.null(r)) {
        iv <- toupper(get_line_text(r, sb$header, resolve_col(sb$header, "IRRIG")))
        fv <- toupper(get_line_text(r, sb$header, resolve_col(sb$header, "FERTI")))
        irrigation <- if (iv %in% c("A", "R")) "automatic" else "rainfed"
        nitrogen   <- if (fv %in% c("A", "R")) "automatic" else "none"
      }
    }
  }

  data.frame(
    cultivar = cultivar, cultivar_name = cname, soil_id = soil_id,
    weather = weather, plant_date = plant_date, irrigation = irrigation,
    nitrogen = nitrogen, plant_pop = plant_pop, row_spacing = row_spacing,
    plant_depth = plant_depth, lat = lat, lon = lon, elev = elev,
    stringsAsFactors = FALSE)
}
