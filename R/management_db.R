# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-17 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/management_db.R
# =============================================================================
# Build the full set of per-grid DSSAT input databases for one crop, with every
# DSSAT column, one row per grid, and multiple applications held in WIDE columns
# (app1_*, app2_*, ...). Defaults mean "not applied": -99 (numeric) / "-99".
#
# Tables produced: planting, initial_conditions, fertilizer, organic, irrigation,
# tillage, chemical, automatic_management (all per-grid, with grid_id) and a
# single-row simulation_controls with the complete OPTIONS/METHODS/OUTPUTS set.

ISIMIP_CROP <- c(Rice = "Rice", Maize = "Maize", Sorghum = "Sorghum",
                 PearlMillet = "Millet", Cassava = "Cassava")

# DSSAT codes are single letters, and read.csv() would silently turn a column of
# "F" (PLANT=force) or "T" into LOGICAL -- which then writes back as "FALSE" and
# corrupts the input. Always read these columns as text.
DSSAT_CODE_COLS <- c(
  "PLANT", "IRRIG", "FERTI", "RESID", "HARVS", "START", "CO2", "WTHER", "INCON",
  "LIGHT", "EVAPO", "INFIL", "PHOTO", "HYDRO", "MESOM", "MESEV", "WATER", "NITRO",
  "SYMBI", "PHOSP", "POTAS", "DISES", "CHEM", "TILL", "FNAME", "OVVEW", "SUMRY",
  "GROUT", "CAOUT", "WAOUT", "NIOUT", "MIOUT", "DIOUT", "VBOSE", "CHOUT", "OPOUT",
  "FMOPT", "PFRST", "PLAST", "SDATE", "PLME", "PLDS", "IROFF", "IMETH", "NCODE",
  "NAOFF", "PCR", "cultivar", "management", "sim_type", "crop", "grid_id")

# read.csv for the per-grid input tables, keeping DSSAT code columns as text.
read_input_csv <- function(path) {
  h <- names(utils::read.csv(path, nrows = 1, check.names = FALSE))
  cc <- c(intersect(DSSAT_CODE_COLS, h),
          grep("^app[0-9]+_(FMCD|FACD|RCOD|IROP|TIMPL|CHCOD|CHME|CHT)$", h, value = TRUE))
  utils::read.csv(path, check.names = FALSE, stringsAsFactors = FALSE,
                  colClasses = stats::setNames(rep("character", length(cc)), cc))
}

N_APP_DEFAULT <- 3L   # number of application slots per management (wide columns)

.sowing_lookup <- function(isimip, crop) {
  ic <- if (crop %in% names(ISIMIP_CROP)) ISIMIP_CROP[[crop]] else crop
  sub <- isimip[isimip$crop == ic, c("GridID", "planting_day")]
  setNames(sub$planting_day, sub$GridID)
}

# add wide application columns app<k>_<field> (all -99) to a base data.frame
.add_app_cols <- function(df, prefix, fields, n_app) {
  for (a in seq_len(n_app)) for (f in fields)
    df[[sprintf("%s%d_%s", prefix, a, f)]] <- -99
  df
}

# The four management tables + planting + IC + sim controls for ONE crop.
crop_management_tables <- function(grid_ids, isimip, crop, n_app = N_APP_DEFAULT,
                                   sim_type = "seasonal", start_year = 2000,
                                   end_year = 2000) {
  base <- data.frame(grid_id = grid_ids, crop = crop, stringsAsFactors = FALSE)
  lk <- .sowing_lookup(isimip, crop)
  doy <- lk[grid_ids]; doy <- ifelse(is.na(doy), -99L, as.integer(doy))
  nyers <- max(1L, as.integer(end_year) - as.integer(start_year) + 1L)

  list(
    # --- PLANTING DETAILS ---
    planting = data.frame(base,
      plant_year = -99L, plant_doy = doy,
      PLME = "S", PLDS = "R", PPOP = -99, PPOE = -99, PLRS = -99, PLRD = 0,
      PLDP = -99, PLWT = -99, PAGE = -99, PENV = -99, PLPH = -99, SPRL = 0,
      stringsAsFactors = FALSE),

    # --- INITIAL CONDITIONS (summary; per-layer water set at run time) ---
    initial_conditions = data.frame(base,
      PCR = -99, ICDAT = -99, ICRT = 100, ICND = 0, ICRN = 1, ICRE = 1,
      ICWD = -99, ICRES = 0, ICREN = 0, ICREP = 0, ICRIP = 100, ICRID = 15,
      stringsAsFactors = FALSE),

    # --- FERTILIZERS (inorganic), wide multi-application ---
    fertilizer = .add_app_cols(base, "app", c("FDAP", "FMCD", "FACD", "FDEP",
                               "FAMN", "FAMP", "FAMK"), n_app),

    # --- ORGANIC / RESIDUE applications, wide ---
    organic = .add_app_cols(base, "app", c("RDAP", "RCOD", "RAMT", "RESN",
                            "RESP", "RESK", "RINP", "RDEP"), n_app),

    # --- IRRIGATION, wide (management + reported schedule) ---
    irrigation = .add_app_cols(cbind(base, management = "rainfed", EFIR = 1,
                               IDEP = 30, ITHR = 50, IEPT = 100, IOFF = -99,
                               IAME = -99, IAMT = 10),
                               "app", c("IDAP", "IROP", "IRVAL"), n_app),

    # --- TILLAGE, wide ---
    tillage = .add_app_cols(base, "app", c("TDAP", "TIMPL", "TDEP"), n_app),

    # --- CHEMICAL applications, wide ---
    chemical = .add_app_cols(base, "app", c("CDAP", "CHCOD", "CHAMT", "CHME",
                             "CHDEP", "CHT"), n_app),

    # --- AUTOMATIC MANAGEMENT (per grid: planting/irrig/N/residue/harvest) ---
    automatic_management = data.frame(base,
      # planting window
      PFRST = -99, PLAST = -99, PH2OL = 40, PH2OU = 100, PH2OD = 30, PSTMX = 40, PSTMN = 10,
      # automatic irrigation
      IMDEP = 30, ITHRL = 50, ITHRU = 100, IROFF = "GS000", IMETH = "IR001", IRAMT = 10, IREFF = 1,
      # automatic nitrogen
      NMDEP = 30, NMTHR = 50, NAMNT = 25, NCODE = "FE001", NAOFF = "GS000",
      # residues
      RIPCN = 100, RTIME = 1, RIDEP = 20,
      # harvest
      HFRST = 0, HLAST = -99, HPCNP = 100, HPCNR = 0,
      stringsAsFactors = FALSE),

    # --- SIMULATION CONTROLS (one row per grid: all OPTIONS/METHODS/OUTPUTS) ---
    simulation_controls = data.frame(
      grid_id = grid_ids, crop = crop,
      sim_type = sim_type, start_year = start_year, end_year = end_year,
      # GENERAL
      NYERS = nyers, NREPS = 1, START = "S",
      SDATE = sprintf("%02d001", as.integer(start_year) %% 100), RSEED = 2150,
      # OPTIONS
      WATER = "Y", NITRO = "N", SYMBI = "N", PHOSP = "N", POTAS = "N",
      DISES = "N", CHEM = "N", TILL = "N", CO2 = "M",
      # METHODS
      WTHER = "M", INCON = "M", LIGHT = "E", EVAPO = "R", INFIL = "S",
      PHOTO = "C", HYDRO = "R", NSWIT = 1, MESOM = "G", MESEV = "R", MESOL = 2,
      # MANAGEMENT
      PLANT = "R", IRRIG = "N", FERTI = "N", RESID = "N", HARVS = "M",
      # OUTPUTS
      FNAME = "N", OVVEW = "Y", SUMRY = "Y", FROPT = 1, GROUT = "Y", CAOUT = "N",
      WAOUT = "Y", NIOUT = "Y", MIOUT = "N", DIOUT = "N", VBOSE = "Y",
      CHOUT = "N", OPOUT = "N", FMOPT = "A",
      stringsAsFactors = FALSE))
}

write_management_tables <- function(tables, out_dir, write_xlsx = FALSE) {
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  for (nm in names(tables))
    utils::write.csv(tables[[nm]], file.path(out_dir, paste0(nm, ".csv")),
                     row.names = FALSE)
  if (write_xlsx && requireNamespace("writexl", quietly = TRUE))
    writexl::write_xlsx(tables, file.path(out_dir, "management.xlsx"))
  invisible(out_dir)
}

build_management_dbs <- function(grid_ids, isimip, crops, out_dir) {
  for (crop in crops)
    write_management_tables(crop_management_tables(grid_ids, isimip, crop),
                            file.path(out_dir, crop))
  invisible(crops)
}
