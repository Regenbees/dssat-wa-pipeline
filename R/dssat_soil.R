# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-17 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/dssat_soil.R
# =============================================================================
# Convert an APSIM `soil_profile` (apsimx; ISRIC SoilGrids-derived) into a DSSAT
# .SOL profile block. DSSAT's soil file is FIXED WIDTH: every field in the two
# tier headers is 6 columns, right-aligned.

# DSSAT soil id for a grid: 10 characters.
dssat_soil_id <- function(grid_id) sprintf("WAF%s000", toupper(grid_id))

# Root growth factor: DSSAT-specific, absent from APSIM. Standard DSSAT decay --
# full rooting to 20 cm, then exponential decline with depth.
.srgf <- function(depth_cm) ifelse(depth_cm <= 20, 1.0, round(exp(-0.02 * (depth_cm - 20)), 3))

# sp : an apsimx soil_profile ; grid_id : the grid code
# Returns list(lines, n_layers, sat_adjusted)
apsim_to_dssat_profile <- function(sp, grid_id) {
  s <- sp$soil
  md <- sp$metadata
  sw <- sp$soilwat

  slb <- cumsum(s$Thickness) / 10                 # mm -> cm, bottom of layer
  slll <- s$LL15; sdul <- s$DUL
  # --- SSAT: DSSAT requires SSAT > SDUL. SoilGrids sometimes returns a gap far
  # below the 3-dp write precision (and zero air-filled porosity is unphysical),
  # so fall back to porosity where the gap is too small.
  ssat <- s$SAT
  por <- pmin(1 - s$BD / 2.65, 0.65)              # physical porosity, capped
  bad <- (ssat - sdul) < 0.01
  ssat[bad] <- pmax(pmin(por[bad], 0.65), sdul[bad] + 0.02)
  n_adj <- sum(bad)

  sscs <- s$KS / 240                              # mm/day -> cm/h
  scec <- s$CEC / 10                              # mmol(c)/kg -> cmol/kg
  srgf <- .srgf(slb)

  salb <- if (is.numeric(sw$Salb) && is.finite(sw$Salb)) sw$Salb else 0.13
  slro <- if (is.numeric(sw$CN2Bare) && is.finite(sw$CN2Bare)) sw$CN2Bare else 73
  texture <- sub("^SoilType *= *", "", md$SoilType %||% "-99")
  lat <- md$Latitude %||% -99; lon <- md$Longitude %||% -99

  id <- dssat_soil_id(grid_id)
  lines <- c(
    sprintf("*%-10s  %-11s %-5s %5.0f %s", id, "SoilGrids", "-99", max(slb),
            sprintf("%s (grid %s)", texture, toupper(grid_id))),
    "@SITE        COUNTRY          LAT     LONG SCS FAMILY",
    sprintf(" %-11s %-11s %8.3f %8.3f %s", "WestAfrica", "WestAfrica", lat, lon, texture),
    "@ SCOM  SALB  SLU1  SLDR  SLRO  SLNF  SLPF  SMHB  SMPX  SMKE",
    # SCOM colour -99; SLU1 evap limit and SLDR drainage are not in the APSIM
    # object -> DSSAT defaults; SLNF/SLPF neutral (1.00).
    sprintf("%6s%6.2f%6.1f%6.2f%6.1f%6.2f%6.2f%6s%6s%6s",
            "-99", salb, 6.0, 0.60, slro, 1.00, 1.00, "IB001", "IB001", "IB001"),
    "@  SLB  SLMH  SLLL  SDUL  SSAT  SRGF  SSKS  SBDM  SLOC  SLCL  SLSI  SLCF  SLNI  SLHW  SLHB  SCEC  SADC",
    vapply(seq_along(slb), function(i)
      sprintf("%6.0f%6s%6.3f%6.3f%6.3f%6.3f%6.2f%6.2f%6.2f%6.1f%6.1f%6s%6s%6.2f%6s%6.1f%6s",
              slb[i], "-99", slll[i], sdul[i], ssat[i], srgf[i], sscs[i], s$BD[i],
              s$Carbon[i], s$ParticleSizeClay[i], s$ParticleSizeSilt[i], "-99", "-99",
              s$PH[i], "-99", scec[i], "-99"), character(1)),
    "")
  list(lines = lines, n_layers = length(slb), sat_adjusted = n_adj,
       # Per-grid INITIAL CONDITIONS layers. These MUST match the soil: cloning
       # the template's (sandy, SH2O 0.086, layers to 180 cm) onto a clay-loam
       # SoilGrids profile leaves the soil drier than its own lower limit, DSSAT
       # warns "Initial soil water content < LL", and automatic planting never
       # triggers -- PDAT 9999999, zero yield everywhere.
       ic = data.frame(grid_id = toupper(grid_id), ICBL = slb,
              SH2O = round(pmin(pmax(.init_sw(sp, sdul), slll + 0.01), sdul), 3),
              SNH4 = round(s$NH4N, 2), SNO3 = round(s$NO3N, 2),
              stringsAsFactors = FALSE))
}

# APSIM's own initial water where usable, else field capacity (DUL).
.init_sw <- function(sp, sdul) {
  v <- sp$initialwater$InitialValues
  if (is.numeric(v) && length(v) == length(sdul) && all(is.finite(v))) v else sdul
}

if (!exists("%||%")) `%||%` <- function(a, b) if (is.null(a) || length(a) == 0) b else a
