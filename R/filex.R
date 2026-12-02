# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-26 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/filex.R
# =============================================================================
# Build a DSSAT experiment file (FileX) for one crop from the grid database.
#
# Strategy: a known-good template FileX for the crop supplies correct
# fixed-format layout; per-grid values (cultivar, soil, weather, planting date,
# management) are injected by cloning the template's prototype rows and editing
# individual columns with the fixed-width helpers. Each grid cell becomes one
# TREATMENT with its own CULTIVARS / FIELDS / INITIAL CONDITIONS / PLANTING
# levels; irrigation & nitrogen management map to SIMULATION CONTROLS levels.

# ---- template parsing --------------------------------------------------------

# Split a FileX into ordered "*" sections (each = header line + its body lines).
read_filex_sections <- function(path) {
  lines <- readLines(path, warn = FALSE)
  starts <- which(grepl("^\\*", lines))
  lapply(seq_along(starts), function(k) {
    s <- starts[k]
    e <- if (k < length(starts)) starts[k + 1] - 1L else length(lines)
    block <- lines[s:e]
    while (length(block) && !nzchar(trimws(block[length(block)])))
      block <- block[-length(block)]
    block
  })
}

get_section <- function(sections, pattern) {
  for (b in sections) if (grepl(pattern, b[1], ignore.case = TRUE)) return(b)
  NULL
}

# Split a section into @-headed sub-blocks: list of list(header, rows).
sub_blocks <- function(block) {
  res <- list(); i <- 1L; n <- length(block)
  while (i <= n) {
    if (startsWith(trimws(block[i]), "@")) {
      hdr <- block[i]; rows <- character(0); j <- i + 1L
      while (j <= n) {
        s <- trimws(block[j])
        if (!nzchar(s) || startsWith(s, "@") || startsWith(s, "*") || startsWith(s, "!")) break
        rows <- c(rows, block[j]); j <- j + 1L
      }
      res[[length(res) + 1L]] <- list(header = hdr, rows = rows)
      i <- j
    } else i <- i + 1L
  }
  res
}

# ---- column-edit convenience (resolve dotted header tokens) -------------------

.setv <- function(line, hdr, key, val)
  set_line_value(line, hdr, resolve_col(hdr, key), val)
.sett <- function(line, hdr, key, val, justify = "left")
  set_line_text(line, hdr, resolve_col(hdr, key), val, justify)

# TRUE if a database value should override the template (present and not the
# DSSAT missing code -99). Empty / NA / -99 mean "keep the template default".
.provided <- function(x) {
  if (length(x) == 0L || is.na(x)) return(FALSE)
  num <- suppressWarnings(as.numeric(x))
  if (is.na(num)) return(nzchar(trimws(as.character(x))))
  num != -99
}

# ---- FileX builder -----------------------------------------------------------

# meta : one row of the crop registry (crop, cr, ext, run_module, template, ...)
# rows : data.frame of grid database rows for THIS crop
# nyers: number of consecutive seasons to simulate (>1 => multi-year seasonal
#        run; SIMULATION CONTROLS gets NYERS=nyers, START=S, SDATE=<start_year>001).
# start_year: first simulation year (defaults to the year in rows$plant_date).
# Returns the path written.
# harvest_dap: for crops harvested on a REPORTED date (no maturity, e.g. cassava)
#   each grid gets HDATE = its planting date + harvest_dap days. Cassava needs a
#   full ~12-month cycle: DSSAT's own experiment runs 362 days, and a short cycle
#   yields nothing.
# ic_layers: optional data.frame(grid_id, ICBL, SH2O, SNH4, SNO3) giving each
#   grid its OWN initial-conditions layers. Required when the grids use per-grid
#   soils: cloning the template's layers onto a different soil can leave the
#   profile below its own lower limit ("Initial soil water content < LL"), and
#   then automatic planting never fires (PDAT 9999999, zero yield).
# summary_only: switch the daily outputs off (see the OUTPUTS block) -- 3x
#   faster and ~1000x less disk for gridded runs that only need Summary.OUT.
build_filex <- function(meta, rows, out_path, nyers = 1L, start_year = NULL,
                        harvest_dap = 360L, ic_layers = NULL,
                        summary_only = TRUE) {
  sections <- read_filex_sections(meta$template)

  general <- get_section(sections, "^\\*GENERAL")
  if (is.null(general)) general <- c("*GENERAL", "@PEOPLE", "-99", "@SITE", "-99")

  trt  <- sub_blocks(get_section(sections, "\\*TREATMENTS"))[[1]]
  cul  <- sub_blocks(get_section(sections, "\\*CULTIVARS"))[[1]]
  flds <- sub_blocks(get_section(sections, "\\*FIELDS"))
  ic   <- sub_blocks(get_section(sections, "INITIAL CONDITIONS"))
  pl   <- sub_blocks(get_section(sections, "PLANTING"))[[1]]
  sim_block <- get_section(sections, "SIMULATION CONTROLS")
  harvest_sec <- get_section(sections, "\\*HARVEST")

  # Preserve the template's harvest strategy: crops without grain maturity
  # (e.g. cassava) use reported harvest (HARVS=R) and a HARVEST DETAILS section,
  # rather than harvest-at-maturity (HARVS=M).
  tmpl_harvs <- "M"
  for (sb in sub_blocks(sim_block)) {
    k <- toupper(strsplit(trimws(sub("^@", "", sb$header)), "\\s+")[[1]][2])
    if (identical(k, "MANAGEMENT") && length(sb$rows)) {
      tmpl_harvs <- toupper(get_line_text(sb$rows[1], sb$header, resolve_col(sb$header, "HARVS")))
      break
    }
  }
  use_harvest <- !is.null(harvest_sec) && tmpl_harvs %in% c("R", "D", "W", "Y")
  mh_level <- if (use_harvest) 1L else 0L

  n <- nrow(rows)
  hascol <- function(cn) cn %in% names(rows)
  # One SIMULATION CONTROLS level per grid: each grid carries its own automatic
  # planting window (PFRST/PLAST), so levels cannot be shared between grids.
  sm_of <- seq_len(n)
  # One FERTILIZERS level per grid that receives N (0 = none for that grid)
  fert_n <- if (hascol("fert_n")) suppressWarnings(as.numeric(rows$fert_n)) else rep(NA_real_, n)
  has_fert <- is.finite(fert_n) & fert_n > 0
  mf_of <- ifelse(has_fert, seq_len(n), 0L)

  # IRRIGATION (2026-10-20). Per-grid column `irrigation`: "rainfed" (default), "automatic" (DSSAT automatic irrigation, option A) or
  # "supplemental": a FIXED SET OF EVENTS given in column `irr_events` as "DAP:mm;DAP:mm;..." (days after planting : water depth in mm;
  # an event may carry its own operation code, "DAP:value:CODE", used for the paddy flood: IR010 puddling, IR008 percolation, IR009 bund, IR011 flood depth),
  # operation code in `irr_irop` (default IR001 furrow, mm; IR003 = flood, mm). Supplemental grids use IRRIG = D (days after planting) and
  # one IRRIGATION level per distinct event set, referenced by the treatment's MI. Nothing changes for grids without these columns.
  irr_mode <- if (hascol("irrigation")) tolower(as.character(rows$irrigation)) else rep("rainfed", n)
  irr_ev   <- if (hascol("irr_events")) as.character(rows$irr_events) else rep(NA_character_, n)
  irr_irop <- if (hascol("irr_irop")) ifelse(is.na(rows$irr_irop) | !nzchar(as.character(rows$irr_irop)), "IR001", as.character(rows$irr_irop)) else rep("IR001", n)
  irr_supp <- irr_mode %in% c("supplemental", "supp") & !is.na(irr_ev) & nzchar(irr_ev)
  irr_key  <- ifelse(irr_supp, paste(irr_irop, irr_ev, sep = "|"), NA_character_)
  irr_levels <- unique(irr_key[!is.na(irr_key)])
  mi_of <- ifelse(is.na(irr_key), 0L, match(irr_key, irr_levels))

  # FIXED CO2 (2026-10-26, CO2 sensitivity at a value other than DSSAT's built-in 380): environment CO2_PPM=<ppm>, e.g. 284,
  # writes an ENVIRONMENT MODIFICATIONS level that REPLACES the CO2 of every day from the first simulated day (ECO2 "R <ppm>")
  # and points every treatment to it (ME = 1). Unset = no section and ME = 0, exactly as before.
  co2_ppm <- suppressWarnings(as.numeric(Sys.getenv("CO2_PPM", "")))
  co2_fix <- is.finite(co2_ppm)
  if (co2_fix && (co2_ppm < 1 || co2_ppm > 9999)) stop("CO2_PPM must be between 1 and 9999 ppm, got: ", co2_ppm)
  me_level <- if (co2_fix) 1L else 0L

  trt_rows <- character(0); cul_rows <- character(0)
  fld1_rows <- character(0); fld2_rows <- character(0)
  icmain_rows <- character(0); iclayer_rows <- character(0)
  pl_rows <- character(0)

  for (i in seq_len(n)) {
    r <- rows[i, ]
    pdate <- to_dssat_date(r$plant_date)

    # CULTIVARS
    cr <- .setv(cul$rows[1], cul$header, "C", i)
    cr <- .sett(cr, cul$header, "CR", meta$cr)
    cr <- .sett(cr, cul$header, "INGENO", r$cultivar)
    if (!is.na(r$cultivar_name) && nzchar(as.character(r$cultivar_name)))
      cr <- .sett(cr, cul$header, "CNAME", r$cultivar_name)
    cul_rows <- c(cul_rows, cr)

    # FIELDS (line 1: station + soil; line 2: coordinates)
    f1 <- .setv(flds[[1]]$rows[1], flds[[1]]$header, "L", i)
    f1 <- .sett(f1, flds[[1]]$header, "ID_FIELD", sprintf("%-8s", substr(gsub("[^A-Za-z0-9]", "", r$grid_id), 1, 8)))
    f1 <- .sett(f1, flds[[1]]$header, "WSTA", r$weather)
    f1 <- .sett(f1, flds[[1]]$header, "ID_SOIL", r$soil_id)
    fld1_rows <- c(fld1_rows, f1)

    f2 <- .setv(flds[[2]]$rows[1], flds[[2]]$header, "L", i)
    if (.provided(r$lon))  f2 <- .setv(f2, flds[[2]]$header, "XCRD", as.numeric(r$lon))
    if (.provided(r$lat))  f2 <- .setv(f2, flds[[2]]$header, "YCRD", as.numeric(r$lat))
    if (.provided(r$elev)) f2 <- .setv(f2, flds[[2]]$header, "ELEV", as.numeric(r$elev))
    fld2_rows <- c(fld2_rows, f2)

    # INITIAL CONDITIONS (one level per grid; date tied to planting)
    icm <- .setv(ic[[1]]$rows[1], ic[[1]]$header, "C", i)
    # SIMULATION START per grid (2026-11-04): column sdate (YYYYDDD) = first simulated day of every season, also the date of
    # the initial conditions; set by apply_spinup in hpc_common.R (SPINUP_DAYS before the sowing window). Without it as before.
    has_sd <- hascol("sdate") && .provided(r$sdate)
    icm <- .sett(icm, ic[[1]]$header, "ICDAT", if (has_sd) to_dssat_date(r$sdate) else pdate, justify = "right")
    icmain_rows <- c(icmain_rows, icm)
    gl <- if (!is.null(ic_layers)) ic_layers[ic_layers$grid_id == r$grid_id, ] else NULL
    if (!is.null(gl) && nrow(gl)) {
      # this grid's own layers, matched to its soil
      for (k in seq_len(nrow(gl))) {
        lr <- .setv(ic[[2]]$rows[1], ic[[2]]$header, "C", i)
        lr <- .setv(lr, ic[[2]]$header, "ICBL", as.numeric(gl$ICBL[k]))
        lr <- .setv(lr, ic[[2]]$header, "SH2O", as.numeric(gl$SH2O[k]))
        lr <- .setv(lr, ic[[2]]$header, "SNH4", as.numeric(gl$SNH4[k]))
        lr <- .setv(lr, ic[[2]]$header, "SNO3", as.numeric(gl$SNO3[k]))
        iclayer_rows <- c(iclayer_rows, lr)
      }
    } else {
      for (lyr in ic[[2]]$rows)
        iclayer_rows <- c(iclayer_rows, .setv(lyr, ic[[2]]$header, "C", i))
    }

    # PLANTING DETAILS
    p <- .setv(pl$rows[1], pl$header, "P", i)
    p <- .sett(p, pl$header, "PDATE", pdate, justify = "right")
    if (.provided(r$plant_pop)) {
      p <- .setv(p, pl$header, "PPOP", as.numeric(r$plant_pop))
      p <- .setv(p, pl$header, "PPOE", as.numeric(r$plant_pop))
    }
    if (.provided(r$row_spacing)) p <- .setv(p, pl$header, "PLRS", as.numeric(r$row_spacing))
    if (.provided(r$plant_depth)) p <- .setv(p, pl$header, "PLDP", as.numeric(r$plant_depth))
    # establishment method (single-letter codes, right-aligned like other codes)
    if (hascol("plme") && .provided(r$plme))
      p <- .sett(p, pl$header, "PLME", as.character(r$plme), justify = "right")
    if (hascol("plds") && .provided(r$plds))
      p <- .sett(p, pl$header, "PLDS", as.character(r$plds), justify = "right")
    if (hascol("plph") && .provided(r$plph)) p <- .setv(p, pl$header, "PLPH", as.numeric(r$plph))
    if (hascol("page") && .provided(r$page)) p <- .setv(p, pl$header, "PAGE", as.numeric(r$page))
    pl_rows <- c(pl_rows, p)

    # TREATMENTS row
    t <- .setv(trt$rows[1], trt$header, "N", i)
    t <- .setv(t, trt$header, "R", 1); t <- .setv(t, trt$header, "O", 0)
    t <- .setv(t, trt$header, "C", 0)
    t <- .sett(t, trt$header, "TNAME", as.character(r$grid_id))
    for (kv in list(c("CU", i), c("FL", i), c("SA", 0), c("IC", i), c("MP", i),
                    c("MI", mi_of[i]), c("MF", mf_of[i]), c("MR", 0), c("MC", 0), c("MT", 0),
                    c("ME", me_level), c("MH", mh_level), c("SM", sm_of[i])))
      t <- .setv(t, trt$header, kv[1], as.integer(kv[2]))
    if (use_harvest) t <- .setv(t, trt$header, "MH", i)   # per-grid harvest level
    trt_rows <- c(trt_rows, t)
  }

  # HARVEST DETAILS: crops with no maturity (cassava) are harvested on a REPORTED
  # date -- give every grid its own HDATE = planting + harvest_dap, instead of
  # cloning the template's single fixed date (which left only ~245 days and
  # produced no yield at all).
  hv_rows <- character(0); hv_hdr <- NULL
  if (use_harvest) {
    hsb <- sub_blocks(harvest_sec)[[1]]
    hv_hdr <- hsb$header
    for (i in seq_len(n)) {
      pd <- as.character(rows$plant_date[i])
      y <- as.integer(substr(pd, 1, 4)); doy <- as.integer(substr(pd, 5, 7))
      hd <- as.Date(doy - 1, origin = paste0(y, "-01-01")) + harvest_dap
      hr <- .setv(hsb$rows[1], hv_hdr, "H", i)
      hr <- .sett(hr, hv_hdr, "HDATE",
                  sprintf("%02d%03d", as.integer(format(hd, "%Y")) %% 100,
                          as.integer(format(hd, "%j"))), justify = "right")
      hv_rows <- c(hv_rows, hr)
    }
  }

  # FERTILIZERS (INORGANIC): one level per fertilised grid. FAMN is ELEMENTAL N;
  # the material (urea etc.) is FMCD -- DSSAT converts internally. With FERTI=D
  # the date column holds DAYS AFTER PLANTING, so it repeats every season.
  fert_rows <- character(0); fert_hdr <- NULL
  if (any(has_fert)) {
    fsec <- get_section(sections, "\\*FERTILIZERS")
    fsb <- if (!is.null(fsec)) sub_blocks(fsec)[[1]] else NULL
    fert_hdr <- if (!is.null(fsb)) fsb$header else
      "@F FDATE  FMCD  FACD  FDEP  FAMN  FAMP  FAMK  FAMC  FAMO  FOCD FERNAME"
    proto <- if (!is.null(fsb) && length(fsb$rows)) fsb$rows[1] else
      " 1     0 FE005 AP002    10    50   -99   -99   -99   -99   -99 -99"
    for (i in which(has_fert)) {
      r <- rows[i, ]
      fr <- .setv(proto, fert_hdr, "F", i)
      fr <- .setv(fr, fert_hdr, "FDATE", if (hascol("fert_dap") && .provided(r$fert_dap))
                    as.numeric(r$fert_dap) else 0)
      # 5-char DSSAT codes sit RIGHT-aligned to their 4-char label's right edge
      # (FMCD label = cols 11-14, but "FE005" occupies 10-14) -> justify right.
      if (hascol("fert_mcd") && .provided(r$fert_mcd))
        fr <- .sett(fr, fert_hdr, "FMCD", as.character(r$fert_mcd), justify = "right")
      if (hascol("fert_acd") && .provided(r$fert_acd))
        fr <- .sett(fr, fert_hdr, "FACD", as.character(r$fert_acd), justify = "right")
      if (hascol("fert_dep") && .provided(r$fert_dep)) fr <- .setv(fr, fert_hdr, "FDEP", as.numeric(r$fert_dep))
      # split application (2026-10-20): columns fert_dap2 (days after planting of the second event) and fert_frac1 (share of the
      # total N given at the first event) turn the level into two events; without them one event, exactly as before.
      split2 <- hascol("fert_dap2") && .provided(r$fert_dap2) && hascol("fert_frac1") && .provided(r$fert_frac1)
      # split amounts rounded to 0.1 kg (2026-10-25): 40/3 = 13.333... overflowed the 6-character FAMN column and DSSAT stopped
      # (sorghum and pearl millet at L2); the second event takes the rest, so the total stays exact (13.3 + 26.7 = 40)
      n1 <- if (split2) round(fert_n[i] * as.numeric(r$fert_frac1), 1) else fert_n[i]
      fr <- .setv(fr, fert_hdr, "FAMN", n1)
      fr <- .sett(fr, fert_hdr, "FERNAME", as.character(r$grid_id))
      fert_rows <- c(fert_rows, fr)
      if (split2) {
        fr2 <- .setv(fr, fert_hdr, "FDATE", as.numeric(r$fert_dap2))
        fr2 <- .setv(fr2, fert_hdr, "FAMN", round(fert_n[i] - n1, 1))
        fert_rows <- c(fert_rows, fr2)
      }
    }
  }

  # IRRIGATION AND WATER MANAGEMENT: one level per distinct supplemental event set
  irr_lines <- character(0)
  if (length(irr_levels)) {
    irr_lines <- c("*IRRIGATION AND WATER MANAGEMENT", "@I  EFIR  IDEP  ITHR  IEPT  IOFF  IAME  IAMT IRNAME")
    for (k in seq_along(irr_levels))
      irr_lines <- c(irr_lines, sprintf("%2d %5s %5s %5s %5s %5s %5s %5s %s", k, "1", "-99", "-99", "-99", "-99", "-99", "10", "SUPP"))
    irr_lines <- c(irr_lines, "@I IDATE  IROP IRVAL")
    for (k in seq_along(irr_levels)) {
      parts <- strsplit(irr_levels[k], "|", fixed = TRUE)[[1]]; irop <- parts[1]
      for (ev in strsplit(parts[2], ";", fixed = TRUE)[[1]]) {
        ep <- strsplit(ev, ":", fixed = TRUE)[[1]]; dm <- as.numeric(ep[1:2])           # event = DAP:value or DAP:value:CODE (own operation code, e.g. the paddy flood set)
        irr_lines <- c(irr_lines, sprintf("%2d %5d %5s %5d", k, as.integer(round(dm[1])), if (length(ep) >= 3) ep[3] else irop, as.integer(round(dm[2]))))
      }
    }
    irr_lines <- c(irr_lines, "")
  }

  # ENVIRONMENT MODIFICATIONS (fixed CO2, see co2_fix above). ODATE = the first simulated day: <start year>001 for a multi-year
  # run (same as SDATE), otherwise the earliest planting date of the file; DSSAT applies the modification to every later day.
  env_lines <- character(0)
  if (co2_fix) {
    odate <- if (nyers > 1L) {
      sy <- if (!is.null(start_year)) start_year else as.integer(substr(gsub("[^0-9]", "", rows$plant_date[1]), 1, 4))
      sprintf("%02d001", sy %% 100)
    } else to_dssat_date(as.character(min(as.numeric(gsub("[^0-9]", "", as.character(rows$plant_date))))))
    env_lines <- c("*ENVIRONMENT MODIFICATIONS",
                   "@E ODATE EDAY  ERAD  EMAX  EMIN  ERAIN ECO2  EDEW  EWIND ENVNAME",
                   sprintf(" 1 %5s A   0 A   0 A   0 A   0 A 0.0 R%4d A   0 A   0 CO2FIX", odate, as.integer(round(co2_ppm))), "")
  }

  # SIMULATION CONTROLS: one level block per GRID (carries its planting window)
  sim_lines <- "*SIMULATION CONTROLS"
  for (m in seq_len(n)) {
    r <- rows[m, ]
    irrig_auto <- tolower(as.character(r$irrigation)) %in% c("automatic", "auto", "irrigated")
    nitro_on <- if (hascol("nitro_opt") && .provided(r$nitro_opt))
                  toupper(as.character(r$nitro_opt)) == "Y" else has_fert[m]
    plant_opt <- if (hascol("plant_opt") && .provided(r$plant_opt))
                   toupper(as.character(r$plant_opt)) else "R"
    ferti_opt <- if (hascol("ferti_opt") && .provided(r$ferti_opt))
                   toupper(as.character(r$ferti_opt)) else if (has_fert[m]) "D" else "N"
    sdate <- to_dssat_date(r$plant_date)

    for (sb in sub_blocks(sim_block)) {
      key <- toupper(strsplit(trimws(sub("^@", "", sb$header)), "\\s+")[[1]][2])
      # header comment lines like "@  AUTOMATIC MANAGEMENT" have no data rows
      if (length(sb$rows) == 0L) { sim_lines <- c(sim_lines, "", sb$header); next }
      row <- sb$rows[1]
      row <- .setv(row, sb$header, "N", m)
      if (identical(key, "GENERAL")) {
        if (nyers > 1L) {
          sy <- if (!is.null(start_year)) start_year else
                  as.integer(substr(gsub("[^0-9]", "", rows$plant_date[1]), 1, 4))
          row <- .setv(row, sb$header, "NYERS", nyers)
          row <- .sett(row, sb$header, "START", "S", justify = "right")
          sdv <- if (hascol("sdate") && .provided(r$sdate)) to_dssat_date(r$sdate) else sprintf("%02d001", sy %% 100)
          row <- .sett(row, sb$header, "SDATE", sdv, justify = "right")
        } else {
          row <- .setv(row, sb$header, "NYERS", 1L)
          row <- .sett(row, sb$header, "START", "P", justify = "right")
          row <- .sett(row, sb$header, "SDATE", sdate, justify = "right")
        }
      } else if (identical(key, "OPTIONS")) {
        # WATER_OPT=N (environment, default Y): DSSAT's water-balance switch OFF = no water stress at all (a test of the yield without water limitation)
        water_opt <- toupper(Sys.getenv("WATER_OPT", "Y")); if (!water_opt %in% c("Y", "N")) stop("WATER_OPT must be Y or N, got: ", water_opt)
        row <- .sett(row, sb$header, "WATER", water_opt, justify = "right")
        row <- .sett(row, sb$header, "NITRO", if (nitro_on) "Y" else "N", justify = "right")
        # TILL=N: no tillage events simulated (the template's default Y assumes
        # a *TILLAGE section this project's grids do not carry).
        row <- .sett(row, sb$header, "TILL", "N", justify = "right")
        # CO2=W: read CO2 from the weather file itself rather than the
        # template's default M (fixed Mauna Loa/Keeling-curve record) - codes
        # confirmed against DSSAT's own SIMULATION.CDE (Simulation/Options/CO2).
        # CO2_OPT (2026-10-20, CO2 sensitivity): environment setting, default "W" = unchanged behaviour. "D" = DSSAT's own
        # default value, a constant 380 ppm in every year and every grid (SIMULATION.CDE: "D  Use default value (380 vpm)");
        # "M" = Mauna Loa record. Used to rerun W5E5, historical and hist-nat at one constant CO2.
        co2_opt <- toupper(Sys.getenv("CO2_OPT", "W"))
        if (!co2_opt %in% c("W", "D", "M")) stop("CO2_OPT must be W, D or M, got: ", co2_opt)
        row <- .sett(row, sb$header, "CO2", co2_opt, justify = "right")
      } else if (identical(key, "MANAGEMENT")) {
        row <- .sett(row, sb$header, "PLANT", plant_opt, justify = "right")
        row <- .sett(row, sb$header, "IRRIG", if (irr_supp[m]) "D" else if (irrig_auto) "A" else "N", justify = "right")
        row <- .sett(row, sb$header, "FERTI", ferti_opt, justify = "right")
        # HARVS kept from the template (M for cereals, R for cassava et al.)
      } else if (identical(key, "PLANTING")) {
        # AUTOMATIC MANAGEMENT planting window for THIS grid (sowing +/- N days).
        # Re-year the window to the simulation's start year: the CSV stores it as
        # YYDDD for whatever start year it was written with, and a window whose
        # year precedes SDATE never fires (PDAT 9999999, zero yield).
        sy0 <- if (!is.null(start_year)) start_year else
                 as.integer(substr(gsub("[^0-9]", "", rows$plant_date[m]), 1, 4))
        reyear <- function(v) {
          d <- as.integer(substr(sprintf("%05d", as.integer(v)), 3, 5))
          yy <- as.integer(substr(sprintf("%05d", as.integer(v)), 1, 2))
          off <- (yy - as.integer(substr(sprintf("%05d", as.integer(r$pfrst)), 1, 2)))
          sprintf("%02d%03d", (sy0 + off) %% 100, d)          # keep any year-roll
        }
        if (hascol("pfrst") && .provided(r$pfrst))
          row <- .sett(row, sb$header, "PFRST", reyear(r$pfrst), justify = "right")
        if (hascol("plast") && .provided(r$plast))
          row <- .sett(row, sb$header, "PLAST", reyear(r$plast), justify = "right")
        for (k in c("PH2OL", "PH2OU", "PH2OD", "PSTMX", "PSTMN")) {
          v <- if (hascol(tolower(k))) r[[tolower(k)]] else NULL
          if (!is.null(v) && .provided(v)) row <- .setv(row, sb$header, k, as.numeric(v))
        }
      } else if (identical(key, "OUTPUTS")) {
        # Gridded runs only need the seasonal summary. The crop templates ship
        # with the daily outputs on (GROUT/WAOUT/NIOUT... and VBOSE=A), which
        # wrote 2.7 GB of N2O/SoilWater/ET records per 99-grid chunk and took 3x
        # longer: 195s -> 65s per chunk, 2.7 GB -> 2.9 MB, same Summary.OUT.
        row <- .sett(row, sb$header, "SUMRY", "Y", justify = "right")
        if (isTRUE(summary_only)) {
          for (k in c("OVVEW", "GROUT", "CAOUT", "WAOUT", "NIOUT", "MIOUT",
                      "DIOUT", "CHOUT", "OPOUT"))
            row <- .sett(row, sb$header, k, "N", justify = "right")
          row <- .sett(row, sb$header, "VBOSE", "0", justify = "right")
          row <- .sett(row, sb$header, "FMOPT", "A", justify = "right")
        }
      }
      sim_lines <- c(sim_lines, sb$header, row)
    }
    sim_lines <- c(sim_lines, "")
  }

  # ---- assemble --------------------------------------------------------------
  base <- toupper(substr(gsub("[^A-Za-z0-9]", "", tools::file_path_sans_ext(basename(out_path))), 1, 8))
  # A seasonal-analysis file (.SNX) carries "SN" in EXP.DETAILS, not the crop
  # code -- DSSAT takes the crop from the CULTIVARS CR field instead.
  ext <- toupper(tools::file_ext(out_path))
  exp_cr <- if (identical(ext, "SNX")) "SN" else meta$cr
  out <- c(
    sprintf("*EXP.DETAILS: %-8s%s AUTO-GENERATED GRID EXPERIMENT", base, exp_cr),
    "", general, "",
    "*TREATMENTS                        -------------FACTOR LEVELS------------",
    trt$header, trt_rows, "",
    "*CULTIVARS", cul$header, cul_rows, "",
    "*FIELDS",
    flds[[1]]$header, fld1_rows,
    flds[[2]]$header, fld2_rows, "",
    "*INITIAL CONDITIONS",
    ic[[1]]$header, icmain_rows,
    ic[[2]]$header, iclayer_rows, "",
    "*PLANTING DETAILS", pl$header, pl_rows, "",
    if (length(irr_lines)) irr_lines else character(0),
    if (length(fert_rows)) c("*FERTILIZERS (INORGANIC)", fert_hdr, fert_rows, "") else character(0),
    if (length(hv_rows)) c("*HARVEST DETAILS", hv_hdr, hv_rows, "") else character(0),
    env_lines,
    sim_lines
  )
  dir.create(dirname(out_path), recursive = TRUE, showWarnings = FALSE)
  writeLines(out, out_path)
  invisible(out_path)
}
