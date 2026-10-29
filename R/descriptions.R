# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-13 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/descriptions.R
# =============================================================================
# DSSAT column/variable descriptions, for the "descriptions" sheet of the
# per-crop Excel workbook. Keyed by the bare variable name (app<k>_ prefixes are
# stripped before lookup).

DSSAT_DESC <- c(
  # identifiers
  grid_id = "Grid cell ID (from the shapefile)",
  cultivar = "Cultivar/variety for this grid (a variety from the crop's list, or a DSSAT cultivar code)",
  crop = "Crop name", field_id = "Field/site ID", weather_id = "Weather station code (<GridID><suffix>)",
  lat = "Latitude (deg)", lon = "Longitude (deg)", soil_id = "Soil profile ID (in SOIL.SOL)",
  elevation = "Elevation (m); filled from a DEM if left -99",
  # planting
  plant_year = "Planting year (-99 = set by simulation year)", plant_doy = "Planting day-of-year",
  PLME = "Planting method: S=seed, T=transplant, V=vegetative/stake, P=pregerm",
  PLDS = "Planting distribution: R=rows, B=broadcast, H=hills",
  PPOP = "Plant population at seeding (plants/m2)", PPOE = "Plant population at emergence (plants/m2)",
  PLRS = "Row spacing (cm)", PLRD = "Row direction (deg from N)", PLDP = "Planting depth (cm)",
  PLWT = "Planting material dry weight (kg/ha)", PAGE = "Transplant age (days)",
  PENV = "Transplant environment temp (C)", PLPH = "Plants per hill", SPRL = "Sprout/stake length (cm)",
  # initial conditions
  PCR = "Previous crop code", ICDAT = "Initial conditions date (YYDOY)", ICRT = "% root wt from prev crop",
  ICND = "Nodule/inoculum", ICRN = "Rhizobia number", ICRE = "Rhizobia effectiveness",
  ICWD = "Water table depth (cm)", ICRES = "Residue wt (kg/ha)", ICREN = "Residue N (%)",
  ICREP = "Residue P (%)", ICRIP = "% residue incorporated", ICRID = "Residue incorporation depth (cm)",
  # fertilizer
  FDAP = "Fertiliser: days after planting", FMCD = "Fertiliser material code (e.g. FE005 urea)",
  FACD = "Fertiliser application method (e.g. AP001 broadcast)", FDEP = "Incorporation depth (cm)",
  FAMN = "N applied (kg/ha)", FAMP = "P applied (kg/ha)", FAMK = "K applied (kg/ha)",
  # organic / residue
  RDAP = "Organic: days after planting", RCOD = "Residue material code (e.g. RE001)",
  RAMT = "Residue amount (kg/ha)", RESN = "Residue N (%)", RESP = "Residue P (%)",
  RESK = "Residue K (%)", RINP = "% incorporated", RDEP = "Incorporation depth (cm)",
  # irrigation
  management = "Water management: rainfed | automatic | reported",
  EFIR = "Irrigation efficiency (0-1)", IDEP = "Mgmt depth (cm)", ITHR = "Threshold (% avail. water)",
  IEPT = "End-point (%)", IOFF = "Growth stage to stop", IAME = "Applic. method code", IAMT = "Amount/appl. (mm)",
  IDAP = "Irrigation: days after planting", IROP = "Irrigation operation code", IRVAL = "Amount (mm)",
  # tillage
  TDAP = "Tillage: days after planting", TIMPL = "Tillage implement code (e.g. TI001)", TDEP = "Tillage depth (cm)",
  # chemical
  CDAP = "Chemical: days after planting", CHCOD = "Chemical code", CHAMT = "Amount (kg/ha)",
  CHME = "Application method", CHDEP = "Depth (cm)", CHT = "Chemical target",
  # automatic management
  PFRST = "Auto-plant: earliest date (YYDOY)", PLAST = "Auto-plant: latest date",
  PH2OL = "Soil water lower for planting (%)", PH2OU = "Soil water upper (%)", PH2OD = "Depth (cm)",
  PSTMX = "Max soil temp for planting (C)", PSTMN = "Min soil temp (C)",
  IMDEP = "Auto-irrig mgmt depth (cm)", ITHRL = "Threshold lower (%)", ITHRU = "Threshold upper (%)",
  IROFF = "Stop stage", IMETH = "Method code", IRAMT = "Amount (mm)", IREFF = "Efficiency",
  NMDEP = "Auto-N depth (cm)", NMTHR = "N stress threshold", NAMNT = "N amount (kg/ha)",
  NCODE = "N material code", NAOFF = "Stop stage",
  RIPCN = "Residue % incorporated", RTIME = "Residue timing", RIDEP = "Residue depth (cm)",
  HFRST = "Auto-harvest earliest", HLAST = "Auto-harvest latest", HPCNP = "% product harvested", HPCNR = "% residue harvested",
  # simulation controls
  sim_type = "Analysis type: seasonal/experimental/sequential/spatial",
  start_year = "First simulation year", end_year = "Last simulation year",
  NYERS = "Number of seasons/years", NREPS = "Replicates", START = "Start option (S=SDATE, P=planting)",
  SDATE = "Simulation start date (YYDOY)", RSEED = "Random seed",
  WATER = "Simulate water balance (Y/N)", NITRO = "Simulate N (Y/N)", SYMBI = "N fixation (Y/N)",
  PHOSP = "Simulate P (Y/N)", POTAS = "Simulate K (Y/N)", DISES = "Pests/disease (Y/N)",
  CHEM = "Chemical applications (Y/N)", TILL = "Tillage (Y/N)", CO2 = "CO2 source: M=measured, D=default",
  WTHER = "Weather method: M=measured, S=simulated", INCON = "Initial cond.: M=measured",
  LIGHT = "Light interception: E", EVAPO = "ET method: R=Ritchie, P=Priestley-Taylor, F=FAO-56, D=dynamic",
  INFIL = "Infiltration: S=SCS, R=Ritchie", PHOTO = "Photosynthesis: C=canopy, R=RUE, L=leaf",
  HYDRO = "Hydrology: R=Ritchie", NSWIT = "N options switch", MESOM = "Org-matter method: G=Godwin, P=Parton",
  MESEV = "Soil evaporation: R=Ritchie, S=Suleiman-Ritchie", MESOL = "Soil layer distribution: 1/2/3",
  PLANT = "Planting: R=reported, A=automatic", IRRIG = "Irrigation: N=none, R=reported, A=automatic",
  FERTI = "Fertiliser: N=none, R=reported, A=automatic", RESID = "Residue: N/R/A",
  HARVS = "Harvest: M=maturity, R=reported, A=automatic",
  FNAME = "Alt output filename (Y/N)", OVVEW = "Overview.OUT (Y/N)", SUMRY = "Summary.OUT (Y/N)",
  FROPT = "Output frequency (days)", GROUT = "Growth output (Y/N)", CAOUT = "Carbon output (Y/N)",
  WAOUT = "Water output (Y/N)", NIOUT = "N output (Y/N)", MIOUT = "Mineral output (Y/N)",
  DIOUT = "Pest/disease output (Y/N)", VBOSE = "Verbose (Y/N)", CHOUT = "Chemical output (Y/N)",
  OPOUT = "Operations output (Y/N)", FMOPT = "Output format: A=ASCII, C=CSV",
  # coefficient range / cultivar table columns
  model = "DSSAT model code (e.g. MZCER048)", param = "Genetic coefficient name",
  min = "Minimum allowable value (from DSSAT .CUL MINIMA)",
  max = "Maximum allowable value (from DSSAT .CUL MAXIMA)",
  step = "Calibration step (finer for more-sensitive coefficients)",
  sensitivity = "Yield sensitivity (high/medium/low) from literature",
  fixed = "TRUE if DSSAT fixes this coefficient (min==max)",
  source = "Where min/max came from", variety_name = "Cultivar name",
  # common genetic coefficients
  P1 = "Thermal time, emergence to end of juvenile phase (degree-days)",
  P2 = "Photoperiod sensitivity (delay per hour above optimum)",
  P2R = "Photoperiod sensitivity coefficient (rice/sorghum)",
  P2O = "Critical/optimum photoperiod (hours)",
  P5 = "Thermal time, silking/anthesis to physiological maturity (degree-days)",
  G1 = "Grain/spikelet number coefficient", G2 = "Potential kernel number / grain weight",
  G3 = "Grain-filling rate / partitioning", G4 = "Grain/tiller coefficient",
  PHINT = "Phyllochron interval (degree-days between leaf tips)",
  THOT = "Heat-tolerance temperature threshold (C)",
  TCLDP = "Cold tolerance, vegetative", TCLDF = "Cold tolerance, reproductive")

# Build a (table, column, description) data.frame for a list of tables.
build_descriptions <- function(tables) {
  rows <- list()
  for (nm in names(tables)) {
    for (col in names(tables[[nm]])) {
      key <- sub("^app[0-9]+_", "", col)          # strip wide-application prefix
      d <- if (key %in% names(DSSAT_DESC)) DSSAT_DESC[[key]] else ""
      if (grepl("^app[0-9]+_", col))
        d <- sub("^([A-Za-z]+):", "\\1 (per application):", paste0(d))
      rows[[length(rows) + 1L]] <- data.frame(table = nm, column = col,
        description = d, stringsAsFactors = FALSE)
    }
  }
  do.call(rbind, rows)
}
