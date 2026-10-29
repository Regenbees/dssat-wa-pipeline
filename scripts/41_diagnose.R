# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-19 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/41_diagnose.R
# =============================================================================
# Targeted diagnostics for the two crops whose baseline is badly biased.
#
#   RICE     PBIAS -81% (severe UNDER-prediction). Vary ONLY the establishment
#            method - dry seed vs transplanted vs pregerminated, drilled vs
#            broadcast, and the density within the 75-250 pl/m2 the literature
#            allows. Genetics, fertiliser and sowing date are held fixed, so any
#            difference is attributable to how the crop is established.
#
#   CASSAVA  PBIAS +242% (30 vs 7.5 t/ha fresh). The baseline used the DSSAT
#            "DFAULT" cultivar, so this tests the OTHER real cultivars in
#            CSYCA048.CUL - i.e. whether the genetic parameters explain it, or
#            whether the bias is structural (harvest date / fresh-weight).
#
# Runs on a stratified SUBSET of grids (default 300): a diagnostic only has to
# expose a large systematic effect, and the full 2359-grid run costs ~19 min for
# cassava alone.
#
#   Rscript scripts/41_diagnose.R <Rice|Cassava> [n_grids] [workers]

suppressMessages({library(parallel)})
args <- commandArgs(trailingOnly = TRUE)
CROP <- if (length(args) >= 1) args[1] else "Rice"
NGRID <- if (length(args) >= 2) as.integer(args[2]) else 300L
W <- if (length(args) >= 3) as.integer(args[3]) else max(1L, parallel::detectCores() - 4L)

this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, "..")); repo <- normalizePath(file.path(root, ".."))
source(file.path(root, "R", "pipeline.R")); load_autocal(file.path(root, "R"))
registry <- load_crops(file.path(root, "config", "crops.csv"))

EXE <- "C:/DSSAT48/DSCSM048.EXE"; Y0 <- 1979L; Y1 <- 2019L; CHUNK <- 99L
cal <- file.path(repo, "Outputs", "calibration")
out_dir <- file.path(cal, "diagnostics"); dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
work <- file.path(repo, "Outputs", "diag_runs", CROP)
ic  <- utils::read.csv(file.path(repo, "Soil_DSSAT", "initial_conditions_layers.csv"), stringsAsFactors = FALSE)
adm <- utils::read.csv(file.path(cal, "grid_admin_lookup.csv"), stringsAsFactors = FALSE)
obs <- utils::read.csv(file.path(cal, "observations_dedup.csv"), stringsAsFactors = FALSE)
obs <- obs[obs$Year >= Y0 & obs$Year <= Y1 & is.finite(obs$yield), ]
OBS_CROP <- c(Rice = "Rice", Cassava = "Cassava")
meta <- remap_dssat_paths(crop_meta(registry, CROP), "C:/DSSAT48")
yc <- if (CROP == "Cassava") "HWAHF" else "HWAM"

# ---- the variants ------------------------------------------------------------
if (CROP == "Rice") {
  # establishment only; every other input identical
  VAR <- list(
    list(id = "A_dryseed_rows",   PLME = "S", PLDS = "R", PPOP = 100, PPOE = 80, PLDP = 3,
         note = "dry direct-seeded, drilled 20 cm rows (current baseline)"),
    list(id = "B_dryseed_bcast",  PLME = "S", PLDS = "B", PPOP = 100, PPOE = 80, PLDP = 3,
         note = "dry direct-seeded, broadcast"),
    list(id = "C_transplanted",   PLME = "T", PLDS = "H", PPOP = 75,  PPOE = 25, PLDP = 4,
         PLPH = 3, PAGE = 21, note = "transplanted, 25 hills/m2 x 3 seedlings, 21 d"),
    list(id = "D_pregerm_bcast",  PLME = "P", PLDS = "B", PPOP = 100, PPOE = 80, PLDP = 2,
         note = "pregerminated seed broadcast (wet seeding)"),
    list(id = "E_dryseed_low",    PLME = "S", PLDS = "R", PPOP = 75,  PPOE = 60, PLDP = 3,
         note = "dry seed, low end of the 75-250 pl/m2 range"),
    list(id = "F_dryseed_high",   PLME = "S", PLDS = "R", PPOP = 250, PPOE = 200, PLDP = 3,
         note = "dry seed, high end of the 75-250 pl/m2 range"))
  CULT <- "990001"
} else {
  cu <- read_cul(meta$cultivar_file)$cultivars
  VAR <- lapply(seq_len(nrow(cu)), function(i)
    list(id = sprintf("%s_%s", cu$cultivar_code[i], gsub("[^A-Za-z0-9]", "", substr(cu$cultivar_name[i], 1, 10))),
         cultivar = cu$cultivar_code[i], note = cu$cultivar_name[i]))
  CULT <- NULL
}

# ---- a stratified grid subset ------------------------------------------------
gdb0 <- assemble_grid_db(file.path(repo, "project", CROP), CROP,
                         if (is.null(CULT)) "DFAULT" else CULT, Y0)
ov <- obs[obs$Crop == OBS_CROP[[CROP]], c("GridID", "Year", "yield", "country")]
has_obs <- gdb0$grid_id %in% ov$GridID
gsub_ids <- gdb0$grid_id[has_obs]
set.seed(42)
reg <- adm$region[match(gsub_ids, adm$GridID)]
pick <- unlist(lapply(split(gsub_ids, reg), function(z)
  sample(z, max(1L, round(NGRID * length(z) / length(gsub_ids))))))
pick <- utils::head(unique(pick), NGRID)
gdb0 <- gdb0[gdb0$grid_id %in% pick, ]
message(sprintf("%s diagnostics: %d variants x %d grids x %d yrs",
                CROP, length(VAR), nrow(gdb0), Y1 - Y0 + 1L))

run_chunk <- function(j) {
  d <- j$dir; dir.create(d, recursive = TRUE, showWarnings = FALSE)
  unlink(list.files(d, full.names = TRUE))
  file.copy(j$snx, d); if (!is.null(j$cul)) file.copy(j$cul, d)
  if (file.exists(j$sol)) file.copy(j$sol, file.path(d, "WA.SOL"))
  ln <- readLines(j$snx, warn = FALSE)
  i <- grep("@L ID_FIELD", ln)[1]; k <- grep("^@L", ln); k <- k[k > i][1]
  ws <- unique(stats::na.omit(vapply(strsplit(trimws(ln[(i + 1):(k - 1)]), "\\s+"),
    function(x) if (length(x) >= 3) x[3] else NA_character_, "")))
  file.copy(file.path(j$wdir, paste0(ws, ".WTH")), d)
  it <- grep("^\\*TREATMENTS", ln)[1]; jt <- grep("^\\*", ln); jt <- jt[jt > it][1]
  ntrt <- sum(grepl("^\\s*[0-9]+\\s", ln[(it + 2):(jt - 1)]))
  bl <- c("$BATCH", "", paste0("@FILEX", strrep(" ", 88), "TRTNO     RP     SQ     OP     CO"))
  for (t in seq_len(ntrt)) bl <- c(bl, sprintf("%-89s%7d%7d%7d%7d%7d", basename(j$snx), t, 1L, 0L, 0L, 0L))
  writeLines(bl, file.path(d, "DSSBatch.v48"))
  old <- setwd(d); on.exit(setwd(old), add = TRUE)
  system2(j$exe, c("N", "DSSBatch.v48"), stdout = FALSE, stderr = FALSE)
  if (!file.exists("Summary.OUT")) return(NULL)
  d
}

res <- list()
for (v in VAR) {
  gdb <- gdb0
  for (k in c("PLME", "PLDS", "PPOP", "PPOE", "PLDP", "PLPH", "PAGE")) {
    if (is.null(v[[k]])) next
    tgt <- c(PLME = "plme", PLDS = "plds", PPOP = "plant_pop", PPOE = "plant_pop",
             PLDP = "plant_depth", PLPH = "plph", PAGE = "page")[[k]]
    if (k == "PPOP") next                    # PPOE drives plant_pop in the grid db
    gdb[[tgt]] <- v[[k]]
  }
  if (!is.null(v$cultivar)) { gdb$cultivar <- v$cultivar; gdb$cultivar_name <- v$cultivar }
  rd <- file.path(work, v$id); dir.create(rd, recursive = TRUE, showWarnings = FALSE)
  idx <- split(seq_len(nrow(gdb)), ceiling(seq_len(nrow(gdb)) / CHUNK))
  jobs <- lapply(seq_along(idx), function(k) {
    # the FileX base MUST be exactly 8 characters (the EXP.DETAILS code). A
    # shorter name makes DSSAT write NUL bytes into the experiment-name field of
    # Summary.OUT, which then parses as empty - the same trap as the early
    # cassava "unit 23" failure.
    f <- file.path(rd, sprintf("DIAG%s%02d.SNX", toupper(meta$cr), k))
    build_filex(meta, gdb[idx[[k]], ], f, nyers = Y1 - Y0 + 1L, start_year = Y0, ic_layers = ic)
    list(snx = f, cul = NULL, sol = file.path(repo, "Soil_DSSAT", "WAF.SOL"),
         wdir = file.path(repo, "Weather", "W5E5"), exe = EXE, dir = file.path(rd, sprintf("c%02d", k))) })
  t0 <- Sys.time()
  cl <- makeCluster(min(W, length(jobs))); clusterExport(cl, "run_chunk", envir = environment())
  outs <- unlist(parLapplyLB(cl, jobs, function(j) tryCatch(run_chunk(j), error = function(e) NULL)))
  stopCluster(cl)
  mins <- round(as.numeric(difftime(Sys.time(), t0, units = "mins")), 1)

  s <- if (!length(outs)) NULL else do.call(rbind, lapply(outs, function(p) {
    x <- tryCatch(read_summary(p), error = function(e) NULL); if (is.null(x)) return(NULL)
    tn <- names(x)[startsWith(names(x), "TNAM")][1]; x <- add_phenology(x)
    data.frame(GridID = trimws(x[[tn]]),
               Year = as.integer(substr(sprintf("%07d", as.integer(x$PDAT)), 1, 4)),
               sim = suppressWarnings(as.numeric(x[[yc]])), MDAP = x$MDAP,
               stringsAsFactors = FALSE) }))
  if (is.null(s)) { message(sprintf("  %-22s FAILED", v$id)); next }
  s <- s[is.finite(s$sim) & s$sim >= 0, ]
  m <- merge(s, ov, by = c("GridID", "Year"))
  mt <- compute_all_metrics(m$sim, m$yield)
  res[[v$id]] <- data.frame(variant = v$id, note = v$note, minutes = mins,
    n = nrow(m), sim_mean = round(mean(m$sim)), obs_mean = round(mean(m$yield)),
    ratio = round(mean(m$sim) / mean(m$yield), 2),
    R2 = round(mt[["r2"]], 3), d = round(mt[["d_index"]], 3),
    RMSE = round(mt[["rmse"]]), nRMSE = round(mt[["nrmse"]]),
    NSE = round(mt[["nse"]], 2), PBIAS = round(mt[["pbias"]]),
    MDAP = round(mean(m$MDAP, na.rm = TRUE)), stringsAsFactors = FALSE)
  message(sprintf("  %-22s %4.1f min | sim %6.0f vs obs %6.0f (x%.2f) | d=%.3f PBIAS=%+.0f%%",
    v$id, mins, mean(m$sim), mean(m$yield), mean(m$sim) / mean(m$yield),
    mt[["d_index"]], mt[["pbias"]]))
}
tab <- do.call(rbind, res); rownames(tab) <- NULL
f <- file.path(out_dir, sprintf("%s_diagnostics.csv", CROP))
utils::write.csv(tab, f, row.names = FALSE)
cat(sprintf("\n=== %s: sorted by |PBIAS| ===\n", CROP))
print(tab[order(abs(tab$PBIAS)), c("variant", "sim_mean", "obs_mean", "ratio", "d", "nRMSE", "PBIAS", "MDAP")],
      row.names = FALSE)
cat("\n->", f, "\n")
