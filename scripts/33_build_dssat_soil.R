# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-17 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/33_build_dssat_soil.R
# =============================================================================
# Convert the per-grid APSIM soil profiles (soil/<GridID>.rds, apsimx
# `soil_profile` objects derived from ISRIC SoilGrids 250m) into ONE DSSAT soil
# file: WAF.SOL, with one profile per grid, and point grid_main.csv at them.
#
# Soil ID: WAF<GridID>000  (10 chars, DSSAT's fixed width), e.g. WAFAAAC000.
#
# APSIM -> DSSAT mapping (units matter):
#   Thickness (mm)  -> SLB  cumulative depth (cm)      = cumsum(Thickness)/10
#   LL15            -> SLLL (cm3/cm3)                  same units
#   DUL             -> SDUL (cm3/cm3)                  same units
#   SAT             -> SSAT (cm3/cm3)                  same units (see fix below)
#   KS (mm/day)     -> SSKS (cm/h)                     = KS/240
#   BD (g/cm3)      -> SBDM                            same units
#   Carbon (%)      -> SLOC                            same units
#   ParticleSizeClay-> SLCL (%) ; ParticleSizeSilt -> SLSI (%)
#   PH              -> SLHW
#   CEC (mmol(c)/kg)-> SCEC (cmol/kg)                  = CEC/10
#   Salb            -> SALB ; CN2Bare -> SLRO
#   SRGF: DSSAT-specific root growth factor, not in APSIM -> 1.0 to 20 cm then
#         exp(-0.02*(depth-20)), the standard DSSAT decay.
#
# TWO DATA FIXES (both verified necessary):
#  1. SSAT > SDUL is required by DSSAT, but 4.3% of SoilGrids layers have a gap
#     < 0.001 (AAAC: 1e-04 in every layer) which would collapse to SSAT == SDUL
#     when written at 3 dp -- and zero air-filled porosity breaks the water
#     balance. Where the gap is < 0.01 we fall back to physical porosity
#     (1 - BD/2.65, capped), floored at SDUL + 0.02.
#  2. 40 of 2359 grids have no .rds -> they take the soil of their NEAREST grid.
#
#   Rscript scripts/33_build_dssat_soil.R [out_sol]

args <- commandArgs(trailingOnly = TRUE)
this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, "..")); repo <- normalizePath(file.path(root, ".."))
source(file.path(root, "R", "management_db.R"))
source(file.path(root, "R", "dssat_soil.R"))

soil_dir <- file.path(repo, "soil")
out_sol  <- if (length(args) >= 1) args[1] else file.path(repo, "Soil_DSSAT", "WAF.SOL")
dir.create(dirname(out_sol), recursive = TRUE, showWarnings = FALSE)

gm <- read_input_csv(file.path(repo, "project", "Maize", "grid_main.csv"))
have <- toupper(sub("[.]rds$", "", basename(list.files(soil_dir, pattern = "[.]rds$"))))
message(sprintf("grids: %d | with soil profile: %d | missing: %d",
                nrow(gm), sum(gm$grid_id %in% have), sum(!gm$grid_id %in% have)))

# ---- 1. build a DSSAT profile for every grid that has an .rds ---------------
prof <- list(); ics <- list(); adj <- 0L; lay <- 0L
for (g in gm$grid_id[gm$grid_id %in% have]) {
  sp <- readRDS(file.path(soil_dir, paste0(g, ".rds")))
  r <- apsim_to_dssat_profile(sp, g)
  prof[[g]] <- r$lines; ics[[g]] <- r$ic
  adj <- adj + r$sat_adjusted; lay <- lay + r$n_layers
}
message(sprintf("built %d profiles (%d layers); SSAT raised on %d layers (%.1f%%)",
                length(prof), lay, adj, 100 * adj / max(1, lay)))

# ---- 2. grids with no profile take their nearest neighbour's soil -----------
miss <- gm$grid_id[!gm$grid_id %in% have]
soil_of <- setNames(paste0("WAF", gm$grid_id, "000"), gm$grid_id)
if (length(miss)) {
  hv <- gm[gm$grid_id %in% have, ]
  for (g in miss) {
    i <- which(gm$grid_id == g)
    d <- (hv$lon - gm$lon[i])^2 + (hv$lat - gm$lat[i])^2
    soil_of[[g]] <- paste0("WAF", hv$grid_id[which.min(d)], "000")
  }
  message(sprintf("%d grids without a profile -> nearest grid's soil (e.g. %s -> %s)",
                  length(miss), miss[1], soil_of[[miss[1]]]))
}

# ---- 3. write WAF.SOL -------------------------------------------------------
hdr <- c("*SOILS: West Africa 0.5-deg grid, from ISRIC SoilGrids 250m via APSIM soil_profile (apsimx)",
         sprintf("!  generated %s by scripts/33_build_dssat_soil.R -- one profile per grid",
                 format(Sys.Date())), "")
writeLines(c(hdr, unlist(prof, use.names = FALSE)), out_sol)
message("wrote ", out_sol, "  (", length(prof), " profiles, ",
        round(file.info(out_sol)$size / 1e6, 1), " MB)")

# ---- 3b. per-grid INITIAL CONDITIONS layers (must match each soil) ---------
icl <- do.call(rbind, ics)
# grids that borrowed a neighbour's soil borrow its IC layers too
if (length(miss)) {
  extra <- lapply(miss, function(g) {
    src <- sub("^WAF", "", sub("000$", "", soil_of[[g]]))
    d <- icl[icl$grid_id == src, ]; if (!nrow(d)) return(NULL); d$grid_id <- g; d })
  icl <- rbind(icl, do.call(rbind, extra))
}
ic_f <- file.path(dirname(out_sol), "initial_conditions_layers.csv")
utils::write.csv(icl, ic_f, row.names = FALSE)
message(sprintf("wrote %s (%d grids x layers = %d rows)", ic_f,
                length(unique(icl$grid_id)), nrow(icl)))

# ---- 4. point every crop's grid_main at its soil ----------------------------
for (crop in c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")) {
  f <- file.path(repo, "project", crop, "grid_main.csv")
  if (!file.exists(f)) next
  x <- read_input_csv(f)
  x$soil_id <- unname(soil_of[x$grid_id])
  utils::write.csv(x, f, row.names = FALSE)
  message(sprintf("  %-12s grid_main soil_id -> WAF... (%d grids)", crop, nrow(x)))
}
cat("\nDone. Stage WAF.SOL into the run directory (or copy to C:/DSSAT48/Soil/).\n")
