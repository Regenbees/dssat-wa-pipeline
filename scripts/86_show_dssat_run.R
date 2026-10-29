# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-14 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/86_show_dssat_run.R
# =============================================================================
# WHAT DID DSSAT DO IN THIS RUN? (2026-10-13) Reads the files DSSAT left in a kept scratch directory (HPC_KEEP_SCRATCH=1):
# WARNING.OUT, ERROR.OUT, Overview.OUT (key lines) and the season table Summary.OUT (planting, emergence, anthesis,
# maturity, harvest dates and yields). A season with yield 0 and ADAT/MDAT = -99 never flowered or never matured.
#
#   Rscript scripts/86_show_dssat_run.R <scratch_dir> [n_rows=8]

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 1) stop("usage: Rscript scripts/86_show_dssat_run.R <scratch_dir> [n_rows]")
d <- args[1]; NR <- if (length(args) >= 2) as.integer(args[2]) else 8L
if (!dir.exists(d)) stop("no such directory: ", d)
find1 <- function(p) { z <- list.files(d, pattern = p, ignore.case = TRUE, full.names = TRUE); if (length(z)) z[1] else NA_character_ }
cat("directory:", d, "\nfiles:", paste(list.files(d), collapse = " "), "\n")
show <- function(label, f, n = 20, pat = NULL, tail_n = 0) {
  cat(sprintf("\n----- %s -----\n", label))
  if (is.na(f)) { cat("(not present)\n"); return(invisible()) }
  x <- readLines(f, warn = FALSE)
  if (!is.null(pat)) x <- grep(pat, x, ignore.case = TRUE, value = TRUE)
  x <- x[nzchar(trimws(x))]
  cat(sprintf("%d line(s)\n", length(x))); cat(head(x, n), sep = "\n")
  if (tail_n > 0 && length(x) > n) { cat(sprintf("   ... last %d line(s):\n", tail_n)); cat(tail(x, tail_n), sep = "\n") }
}
show("ERROR.OUT (first 15 lines)", find1("^ERROR\\.OUT$"), 15, tail_n = 10)
show("WARNING.OUT (first 25 lines, then the end of the file)", find1("^WARNING\\.OUT$"), 25, tail_n = 25)
show("Overview.OUT, lines with failure / termination / stress / maturity (first 40)", find1("^OVERVIEW\\.OUT$"), 40,
     "fail|terminat|no emerg|not mature|premature|stress|maturity|anthesis|silking|harvest")

sf <- find1("^Summary\\.OUT$")
cat("\n----- Summary.OUT -----\n")
if (is.na(sf)) { cat("(not present: DSSAT did not finish)\n"); quit(save = "no") }
x <- readLines(sf, warn = FALSE); h <- grep("^@", x)[1]
nm <- strsplit(trimws(sub("^@", "", x[h])), "\\s+")[[1]]
rows <- x[(h + 1):length(x)]; rows <- rows[nzchar(trimws(rows)) & !grepl("^[*!@]", rows)]
tok <- strsplit(trimws(rows), "\\s+")
# index from the right, so a free-text name with spaces in the middle cannot shift the numeric columns
col <- function(cn) { k <- length(nm) - match(cn, nm); if (is.na(k)) rep(NA_character_, length(tok)) else vapply(tok, function(t) if (length(t) > k) t[length(t) - k] else NA_character_, "") }
want <- intersect(c("SDAT", "PDAT", "EDAT", "ADAT", "MDAT", "HDAT", "CWAM", "HWAM", "HWAH", "HWAHF", "LAIX", "PRCP", "TMAXA", "TMINA", "CO2A"), nm)   # HWAHF = fresh yield (Cassava)
tab <- as.data.frame(stats::setNames(lapply(want, col), want), stringsAsFactors = FALSE)
cat(sprintf("%d season row(s), columns: %s\n", nrow(tab), paste(want, collapse = " ")))
print(utils::head(tab, NR), row.names = FALSE)
if (nrow(tab) > NR) { cat("\nlast season rows (a batch that crashed stops here: TNAM/WSTA = the cell, dates = the season):\n"); print(utils::tail(tab, 5), row.names = FALSE) }
num <- function(cn) suppressWarnings(as.numeric(tab[[cn]]))
if ("HWAH" %in% want) cat(sprintf("\nyield HWAH = 0 or missing: %d of %d seasons\n", sum(!(num("HWAH") > 0), na.rm = TRUE) + sum(is.na(num("HWAH"))), nrow(tab)))
for (cn in intersect(c("EDAT", "ADAT", "MDAT"), want)) cat(sprintf("%s = -99 (event never happened): %d of %d seasons\n", cn, sum(num(cn) < 0, na.rm = TRUE), nrow(tab)))
