# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-13 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/dssat_codes.R
# =============================================================================
# DSSAT code database: parse DETAIL.CDE (the file DSSAT itself uses for the
# FileX pick-lists) into (kind, code, description) rows, so the input editor can
# show human-readable options (e.g. "Urea") and save the DSSAT code (FE005).
#
# Prefer the shipped data/codes/dssat_codes.csv (works without a DSSAT install);
# fall back to parsing DETAIL.CDE from the DSSAT folder.

# Which DETAIL.CDE section each coded field draws its options from.
.cde_kind <- function(header) {
  h <- trimws(header)
  if (grepl("^Fertilizers", h))            "fertilizer"
  else if (grepl("^Methods - Fertilizer", h)) "appmethod"
  else if (grepl("^Residues", h))          "residue"
  else if (grepl("^Methods - Irrigation", h)) "irrmethod"
  else if (grepl("^Tillage Implements", h))   "tillage"
  else if (grepl("^Chemicals", h))         "chemical"
  else if (grepl("^Planting Material", h)) "plmethod"
  else if (grepl("^Plant Distribution", h)) "pldist"
  else if (grepl("^Crop and Weed", h))     "crop"
  else NA_character_
}

# editable field -> code kind
IE_FIELD_KIND <- c(
  FMCD = "fertilizer", NCODE = "fertilizer",
  FACD = "appmethod", CHME = "appmethod", RACD = "appmethod",
  RCOD = "residue",
  IROP = "irrmethod", IAME = "irrmethod", IMETH = "irrmethod",
  TIMPL = "tillage", CHCOD = "chemical",
  PLME = "plmethod", PLDS = "pldist", PCR = "crop")

# Parse DETAIL.CDE -> data.frame(kind, code, description). Only sections we map.
parse_detail_cde <- function(path) {
  ln <- readLines(path, warn = FALSE, encoding = "latin1")
  ln <- iconv(ln, from = "latin1", to = "UTF-8", sub = "")   # drop stray bytes
  kind <- NA_character_; rows <- list()
  for (l in ln) {
    if (grepl("^\\*", l)) { kind <- .cde_kind(sub("^\\*", "", l)); next }
    if (is.na(kind)) next
    if (grepl("^\\s*[@!]", l) || !nzchar(trimws(l))) next
    tok <- strsplit(trimws(l), "\\s{2,}")[[1]]          # split on 2+ spaces
    if (length(tok) < 2) next
    code <- trimws(tok[1])
    desc <- trimws(tok[2])                              # description column
    if (!nzchar(code) || !nzchar(desc)) next
    rows[[length(rows) + 1L]] <- data.frame(kind = kind, code = code,
                                            description = desc, stringsAsFactors = FALSE)
  }
  out <- do.call(rbind, rows)
  out[!duplicated(out[, c("kind", "code")]), ]
}

# Load the code DB: shipped CSV first, else parse from the DSSAT install.
load_dssat_codes <- function(codes_csv = NULL, dssat_dir = "C:/DSSAT48") {
  if (!is.null(codes_csv) && file.exists(codes_csv))
    return(utils::read.csv(codes_csv, stringsAsFactors = FALSE))
  det <- file.path(dssat_dir, "DETAIL.CDE")
  if (file.exists(det)) return(parse_detail_cde(det))
  NULL
}

# Named choices for a selectInput: label "Description (CODE)" -> value CODE.
# Always offers "none / not applied" (-99) and keeps the current value visible.
ie_code_choices <- function(codes, field, current = NA) {
  kind <- IE_FIELD_KIND[[field]]
  ch <- c("-- none / not applied --" = "-99")
  if (!is.null(codes) && !is.null(kind)) {
    sub <- codes[codes$kind == kind, ]
    if (nrow(sub)) ch <- c(ch,
      setNames(sub$code, sprintf("%s (%s)", sub$description, sub$code)))
  }
  cur <- if (length(current)) as.character(current) else ""
  if (nzchar(cur) && cur != "-99" && !cur %in% ch)
    ch <- c(setNames(cur, paste0(cur, " (current)")), ch)
  ch
}
