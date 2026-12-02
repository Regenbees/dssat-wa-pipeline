# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-12-02 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/00_install_deps.R
# =============================================================================
# Install the R packages this pipeline needs. Run once (laptop or cluster login node).
#   Rscript scripts/00_install_deps.R                    # core + cluster + maps, current CRAN versions
#   Rscript scripts/00_install_deps.R --app              # also the map-based input editor (Shiny)
#   Rscript scripts/00_install_deps.R --lib=~/R/library  # install into a personal library (needed on a cluster)
#   Rscript scripts/00_install_deps.R --pinned           # the EXACT versions of config/r_packages.csv (reproduction on a new cluster)
#   Rscript scripts/00_install_deps.R --record           # write config/r_packages.csv from the versions installed here
#                                                        # (run once where the results were produced, then commit the file)
# On a cluster load the modules first (R, gcc, gdal, proj, sqlite3, geos: load_modules after source slurm/config.env),
# because terra and sf are compiled against GDAL/PROJ/GEOS.
args <- commandArgs(trailingOnly = TRUE)
lib <- sub("^--lib=", "", grep("^--lib=", args, value = TRUE)[1])
if (is.na(lib)) lib <- .libPaths()[1] else { lib <- path.expand(lib); dir.create(lib, recursive = TRUE, showWarnings = FALSE); .libPaths(c(lib, .libPaths())) }
repos <- "https://cloud.r-project.org"
here <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1])) else "scripts" })
LOCK <- file.path(dirname(here), "config", "r_packages.csv")
needed <- c(
  "data.table", "R.utils", "yaml", "jsonlite", "readxl", "writexl",   # core tables and files (R.utils lets data.table read .csv.gz)
  "terra", "sf", "foreign",                                            # rasters, shapefiles
  "ggplot2", "patchwork", "scales", "RColorBrewer", "ragg")            # figures and maps
if ("--app" %in% args) needed <- c(needed, "shiny", "shinyFiles", "DT", "leaflet", "leaflet.extras")

if ("--record" %in% args) {                    # the needed packages and everything they depend on, dependencies first
  ip <- utils::installed.packages(); base <- rownames(ip)[ip[, "Priority"] %in% "base"]
  deps <- tools::package_dependencies(needed, db = ip, which = c("Depends", "Imports", "LinkingTo"), recursive = TRUE)
  all <- setdiff(unique(c(unlist(deps), needed)), base); all <- all[all %in% rownames(ip)]
  ord <- character(0); visit <- function(p) { if (p %in% ord) return(); d <- tools::package_dependencies(p, db = ip, which = c("Depends", "Imports", "LinkingTo"))[[1]]
    for (q in intersect(d, all)) visit(q); ord <<- c(ord, p) }
  for (p in all) visit(p)
  out <- data.frame(order = seq_along(ord), package = ord, version = ip[ord, "Version"], needed_directly = ord %in% needed,
                    r_version = paste(R.version$major, R.version$minor, sep = "."), recorded = format(Sys.time(), "%F"), host = Sys.info()[["nodename"]])
  dir.create(dirname(LOCK), showWarnings = FALSE); utils::write.csv(out, LOCK, row.names = FALSE)
  message(sprintf("recorded %d packages (R %s) -> %s", nrow(out), out$r_version[1], LOCK)); quit(save = "no")
}

if ("--pinned" %in% args) {
  if (!file.exists(LOCK)) stop("no ", LOCK, ": record it first where the results were produced (--record)")
  lk <- utils::read.csv(LOCK, stringsAsFactors = FALSE); lk <- lk[order(lk$order), ]
  rv <- paste(R.version$major, R.version$minor, sep = ".")
  if (!identical(rv, lk$r_version[1])) message(sprintf("NOTE: R %s here, R %s where the versions were recorded; use that R version if you can", rv, lk$r_version[1]))
  if (!requireNamespace("remotes", quietly = TRUE)) install.packages("remotes", repos = repos, lib = lib)
  for (i in seq_len(nrow(lk))) {
    p <- lk$package[i]; v <- lk$version[i]
    have <- tryCatch(as.character(utils::packageVersion(p, lib.loc = .libPaths())), error = function(e) NA_character_)
    if (identical(have, v)) { message(p, " ", v, " already installed."); next }
    message(sprintf("Installing %s %s (%d/%d) ...", p, v, i, nrow(lk)))
    remotes::install_version(p, version = v, repos = repos, lib = lib, dependencies = FALSE, upgrade = "never", quiet = TRUE)
  }
  bad <- lk$package[vapply(seq_len(nrow(lk)), function(i) !identical(tryCatch(as.character(utils::packageVersion(lk$package[i])), error = function(e) ""), lk$version[i]), TRUE)]
  if (length(bad)) stop("not at the recorded version: ", paste(bad, collapse = ", "))
  message("Done. All ", nrow(lk), " packages at the recorded versions in ", lib); quit(save = "no")
}

for (pkg in needed) {
  if (!requireNamespace(pkg, quietly = TRUE)) {
    message("Installing ", pkg, " ...")
    install.packages(pkg, repos = repos, lib = lib)
  } else {
    message(pkg, " already installed.")
  }
}
message("Done. Dependencies ready in ", lib, if (file.exists(LOCK)) " (for the exact recorded versions use --pinned)" else "")
