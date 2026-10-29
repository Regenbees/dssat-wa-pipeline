# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-08-19 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/38_planting_details_literature.R
# =============================================================================
# Set the PLANTING DETAILS from the peer-reviewed West African literature,
# replacing the values inherited from the DSSAT crop templates (which come from
# experiments in Florida, IRRI-Philippines, CIAT-Colombia and ICRISAT-India and
# are NOT West African smallholder practice).
#
# ---------------------------------------------------------------------------
# SOURCES (all peer-reviewed unless flagged)
#
# MAIZE  Adnan, A.A., Diels, J., Jibrin, J.M., Kamara, A.Y., Craufurd, P.,
#        Shaibu, A.S. & Garba, I.I. (2022). Optimum stand density of tropical
#        maize varieties: an on-farm evaluation of grain yield responses in the
#        Nigerian Savanna. Frontiers in Agronomy 4:773012.
#        doi:10.3389/fagro.2022.773012
#        -> 30 farmer fields, N Guinea Savanna (Kano/Kaduna, Nigeria).
#           National recommendation 5.33 pl/m2 (53,333 ha-1); inter-row 75 cm
#           held constant, intra-row 25 cm at the recommended density.
#
# SORGHUM Dembele, J.S.B., Gano, B., Vaksmann, M., Kouressy, M., Dembele, L.L.,
#        Doumbia, M., Teme, N., Diouf, D. & Audebert, A. (2020). Response of
#        eight sorghum varieties to plant density and nitrogen fertilization in
#        the Sudano-Sahelian zone in Mali. African Journal of Agricultural
#        Research 16(10):1401-1410. doi:10.5897/AJAR2020.15025
#        -> Sotuba, Mali. 75 cm rows; hills 50 cm (D1 26,666 ha-1) or 25 cm
#           (D2 53,333 ha-1); thinned to ONE plant per hill. Grain and straw
#           yield increased from D1 to D2 for all eight varieties, so D2
#           (5.33 pl/m2) is used.
#
# MILLET Garba, I.I. et al. (2024). Assessing the effects of plant density and
#        nitrogen on millet yield in Southern Niger using the CERES-millet
#        model. CABI Agriculture and Bioscience. doi:10.1186/s43170-024-00254-x
#        -> Densities tested 1.5, 3, 6, 9, 12 pl/m2 in DSSAT CERES-Millet.
#           Niger's national recommendation is 10,000 pockets ha-1 (1 m x 1 m)
#           at ~3 plants per pocket = 3 pl/m2, which is what is used here;
#           farmers commonly sow even lower (~5,000 pockets ha-1).
#
# RICE   Yussif, I.S., Addai, I.K., Lamptey, S. & Mustapha, M. (2026). Time of
#        transplanting and spacing effects on growth and yield of rice under
#        rainfed conditions in the Northern region of Ghana. Frontiers in
#        Sustainable Food Systems 10:1759035. doi:10.3389/fsufs.2026.1759035
#        -> Guinea Savanna, Ghana. Best yield (7,810 kg/ha) at 20 x 20 cm with
#           21-day-old seedlings; 20x20 or 25x25 recommended. 20 x 20 cm =
#           25 hills m-2. AfricaRice/WARDA lowland handbook (not peer-reviewed):
#           2-3 seedlings per hill at 3-4 cm depth -> PPOP 75, PPOE 25.
#
# CASSAVA Planting density 10,000-12,500 plants ha-1 at 1 m x 1 m is standard in
#        southwestern Nigeria on-farm trials; 25 cm plantable stakes and
#        VERTICAL insertion gave the highest root yield in 4 of 6 IITA trials
#        (vertical 17.40 vs horizontal 16.73 Mg ha-1 fresh roots).
#        -> 1 pl/m2, PLRS 100 cm, SPRL 25 cm, PLME = V.
#
# CAVEAT - SOWING DEPTH is the weakest link. West African depth trials are
# scarce; the available maize work (sandy soils) favours ~5-6 cm over 2 cm or
# 10 cm, and small-seeded millet is sown shallower. Depths below are agronomic
# best practice rather than a West African citation, and cassava's stake depth
# is left at the DSSAT template value.
# ---------------------------------------------------------------------------
#
#   Rscript scripts/38_planting_details_literature.R [--write]

args <- commandArgs(trailingOnly = TRUE)
WRITE <- "--write" %in% args

this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, "..")); repo <- normalizePath(file.path(root, ".."))
source(file.path(root, "R", "pipeline.R")); load_autocal(file.path(root, "R"))

# value = literature-based; NA = keep whatever is already there
# Plant counts are WHOLE NUMBERS: PPOP/PPOE are plants m-2 and a fractional
# plant is not meaningful in the field, so the literature densities are rounded
# (maize 5.33 -> 5, sorghum 5.33 -> 5 pl/m2).
LIT <- list(
  Maize = list(PPOP = 5, PPOE = 5, PLRS = 75, PLDP = 5, PLME = "S", PLDS = "R",
    src = "Adnan et al. 2022, Front. Agron. 4:773012 (Nigeria, 30 farms); 5.33 pl/m2 rounded to 5"),
  Sorghum = list(PPOP = 5, PPOE = 5, PLRS = 75, PLDP = 5, PLPH = 1, PLME = "S", PLDS = "R",
    src = "Dembele et al. 2020, Afr. J. Agric. Res. 16:1401-1410 (Mali); 5.33 pl/m2 rounded to 5"),
  # PearlMillet: REVERTED to DSSAT template values 2026-08-19 (PPOP=PPOE=15,
  # PLDS=R, PLRS=75, PLDP=5 - see script 37's template-derived defaults,
  # which this crop now falls back to by simply not being listed here).
  # The literature-cited density (Garba et al. 2024, CABI Agric. Biosci.,
  # Niger; PPOP=3, PLDS=H, PLRS=100) is real, published field data - but
  # empirically confirmed (single-grid isolation test, SCIZ, "NORTH VARIETY"
  # cultivar) to break CERES-Millet (MLCER048)'s phenology: every one of 41
  # simulated years ran ~250 days and crossed into the next calendar year
  # (vs 0/41 crossings and a normal ~88-day cycle at the template density).
  # This is a real model limitation at this literature-accurate density (or
  # possibly the PLDS=H hills establishment method, not isolated separately)
  # - using it doesn't produce a faithful low-density simulation, it produces
  # pathological runaway growth. Kept out of LIT entirely rather than just
  # setting values equal to the template, so this crop cleanly inherits
  # whatever script 37 derives from the template without a redundant entry.
  # RICE = UPLAND / DRYLAND RAINFED, dry seed DIBBLED INTO HILLS (PLME = S,
  # PLDS = H) - the dominant West African upland practice. Not transplanted, so
  # PAGE/PENV do not apply. Matsumoto et al. (2017) tested African upland
  # varieties at 11-33 hills/m2 and found the optimum at 22 hills/m2
  # (30 x 15 cm), dibbling at 3 cm depth thinned to 5 plants/hill
  # -> PPOP = 22 x 5 = 110 pl/m2, PLRS 30 cm, PLPH 5, PLDP 3 cm.
  # This agrees with the NERICA work (Archives of Agronomy & Soil Science 55(3)):
  # 20x20 or 30x30 cm with ~4 plants per stand, i.e. ~100 pl/m2.
  Rice = list(PPOP = 110, PPOE = 110, PLRS = 30, PLDP = 3, PLPH = 5, PAGE = -99,
    PENV = -99, PLME = "S", PLDS = "H",
    src = paste("UPLAND rainfed, dibbled: Matsumoto et al. 2017, Afr. J. Agric. Res.",
                "12(26):2262-2272, doi:10.5897/AJAR2017.12481 (optimum 22 hills/m2 at",
                "30x15 cm, 5 plants/hill, 3 cm depth); NERICA density work agrees ~100 pl/m2")),
  Cassava = list(PPOP = 1, PPOE = 1, PLRS = 100, SPRL = 25, PLME = "V", PLDS = "R",
    src = "SW Nigeria on-farm trials 10,000-12,500 pl/ha, 1x1 m; IITA stake-orientation trials")
)
TEXT_F <- c("PLME", "PLDS")

rows <- list()
for (crop in names(LIT)) {
  f <- file.path(repo, "project", crop, "planting.csv")
  if (!file.exists(f)) next
  p <- read_input_csv(f)
  lit <- LIT[[crop]]
  before <- vapply(setdiff(names(lit), "src"),
                   function(k) as.character(p[[k]][1]), character(1))
  for (k in setdiff(names(lit), "src")) {
    v <- lit[[k]]
    p[[k]] <- if (k %in% TEXT_F) as.character(v) else as.numeric(v)
  }
  if (WRITE) utils::write.csv(p, f, row.names = FALSE)
  after <- vapply(setdiff(names(lit), "src"),
                  function(k) as.character(lit[[k]]), character(1))
  rows[[crop]] <- data.frame(crop = crop, field = names(before),
                             template = unname(before), literature = unname(after),
                             changed = unname(before) != unname(after),
                             source = lit$src, stringsAsFactors = FALSE)
}
tab <- do.call(rbind, rows); rownames(tab) <- NULL
out <- file.path(repo, "Outputs", "calibration")
dir.create(out, recursive = TRUE, showWarnings = FALSE)
utils::write.csv(tab, file.path(out, "planting_details_literature.csv"), row.names = FALSE)

cat("=== TEMPLATE vs LITERATURE-BASED PLANTING DETAILS ===\n\n")
for (crop in unique(tab$crop)) {
  s <- tab[tab$crop == crop, ]
  cat(sprintf("%s\n  %s\n", crop, s$source[1]))
  for (i in seq_len(nrow(s)))
    cat(sprintf("    %-5s %8s -> %-8s %s\n", s$field[i], s$template[i], s$literature[i],
                if (s$changed[i]) "CHANGED" else ""))
  cat("\n")
}
cat(sprintf("%s\n-> %s\n",
    if (WRITE) "WRITTEN to project/<crop>/planting.csv" else "(dry run; pass --write to apply)",
    file.path(out, "planting_details_literature.csv")))
