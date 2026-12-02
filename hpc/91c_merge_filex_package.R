# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-23
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/91c_merge_filex_package.R
# =============================================================================
# ONE FILEX SET PER CROP FOR ALL 2,359 GRID CELLS (2026-11-23), for the stand-alone run package.
# Input: the FileX export of slurm/export_filex_all.sh: one folder per province (run_id) with its FileX chunks CAL<cr><k>.SNX and its own
# .CUL holding the province's calibrated coefficients as cultivar CAL001.
# Here the grid cells of ALL provinces are put together and cut into FileX of 99 cells (2,359 cells = 24 FileX; a FileX holds at most
# 99 treatments, its factor levels are 2-digit), cells ordered by province then by their order in the province's FileX.
# Every cell keeps the cultivar of ITS province: province i becomes cultivar <cr><iiii> (e.g. MZ0001) in one combined .CUL, and every
# cell's CULTIVARS line points to the code of its own province. Every other setting of a cell (field, soil, weather station, initial
# conditions, planting, irrigation, fertilizer, harvest, environment, simulation controls) is copied unchanged; only the level numbers
# are renumbered within the new file. Each new FileX is then checked treatment by treatment against its source (every factor's lines,
# without the level numbers, must be identical; the cultivar code is the only allowed difference).
# Output per <side>/<run>/<weather>/<Crop> (the 18-setting tuning: per <Crop>/<setting>):
#   CAL<cr>001.SNX ... CAL<cr>024.SNX, <cultivar file>.CUL, DSSBatch.v48 (all treatments, one DSSAT command),
#   FILEX_INDEX.csv (FileX, TRNO, GridID, weather station, province, cultivar code), CULTIVARS.csv (province -> cultivar code)
# and <out>/../MERGE_LOG.csv. The export folder is only read.
#
#   Rscript scripts/91c_merge_filex_package.R <EXPORT_DIR> <OUT_DIR> [--cells=99] [--only=<text>[,<text>]] [--force]
#   --only   merge only the folders whose path contains one of these texts, e.g. --only=A_fixed_sowing_date/standard/w5e5
args <- commandArgs(trailingOnly = TRUE); pos <- args[!startsWith(args, "--")]
if (length(pos) < 2) stop("usage: Rscript scripts/91c_merge_filex_package.R <EXPORT_DIR> <OUT_DIR> [--cells=99] [--force]")
getarg <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
EXP <- normalizePath(pos[1]); OUT <- pos[2]; FORCE <- "--force" %in% args; CELLS <- as.integer(getarg("cells", "99"))
if (!is.finite(CELLS) || CELLS < 1L || CELLS > 99L) stop("--cells must be 1 to 99")
ONLY <- Filter(nzchar, strsplit(getarg("only", ""), ",")[[1]])
TUNE <- "1_calibration_window_fao_18_settings"
dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
log_msg <- function(...) { cat(format(Sys.time(), "%H:%M:%S"), sprintf(...), "\n"); flush.console() }

# treatment factor -> FileX section
FACT <- c(CU = "*CULTIVARS", FL = "*FIELDS", SA = "*SOIL ANALYSIS", IC = "*INITIAL CONDITIONS", MP = "*PLANTING DETAILS",
          MI = "*IRRIGATION", MF = "*FERTILIZERS", MR = "*RESIDUES", MC = "*CHEMICALS", MT = "*TILLAGE", ME = "*ENVIRONMENT",
          MH = "*HARVEST", SM = "*SIMULATION CONTROLS")
key_of <- function(title) { k <- names(FACT)[vapply(FACT, function(p) startsWith(title, p), TRUE)]; if (length(k)) k[1] else NA_character_ }

# ---- read one FileX into: head (EXP.DETAILS + GENERAL), treatments, and its factor sections as (header, level, text) entries -------
parse_snx <- function(f) {
  ln <- readLines(f, warn = FALSE); st <- grep("^\\*", ln); it <- grep("^\\*TREATMENTS", ln)[1]
  if (is.na(it)) stop("no *TREATMENTS in ", f)
  s <- list(file = f, head = ln[seq_len(it - 1L)], titles = character(0), sec = list(), other = list())
  for (a in st[st >= it]) {
    b <- st[st > a][1]; if (is.na(b)) b <- length(ln) + 1L
    body <- if (b - 1L > a) ln[(a + 1L):(b - 1L)] else character(0)
    body <- body[nzchar(trimws(body)) & !startsWith(body, "!")]
    title <- ln[a]
    if (startsWith(title, "*TREATMENTS")) { s$trt_title <- title; s$trt_hdr <- body[startsWith(body, "@")][1]; s$trt <- body[!startsWith(body, "@")]; next }
    k <- key_of(title); s$titles <- c(s$titles, title)
    if (is.na(k)) { s$other[[title]] <- body; next }
    hdr <- NA_character_; lev <- NA_integer_; e <- list()
    for (x in body) {
      if (startsWith(x, "@")) { hdr <- x; next }
      v <- suppressWarnings(as.integer(substr(x, 1, 2))); if (is.finite(v)) lev <- v          # a line without a level continues the last one
      e[[length(e) + 1L]] <- c(hdr, lev, x)
    }
    m <- if (length(e)) do.call(rbind, e) else matrix(character(0), 0, 3)
    hd <- body[startsWith(body, "@")]
    s$sec[[k]] <- list(title = title, hdr = m[, 1], lev = as.integer(m[, 2]), txt = m[, 3], per_level = any(duplicated(hd)), headers = unique(hd))
  }
  h <- s$trt_hdr; s$pos <- vapply(names(FACT), function(k) { p <- regexpr(sprintf(" %s( |$)", k), h); if (p < 0) NA_integer_ else as.integer(p) + 1L }, 0L)
  s$trno <- as.integer(substr(s$trt, 1, 2))
  s$lv <- t(vapply(s$trt, function(r) vapply(names(FACT), function(k) { p <- s$pos[[k]]; if (is.na(p)) 0L else
    suppressWarnings(as.integer(substr(r, p - 1L, p + 1L))) }, 0L), integer(length(FACT)))); dimnames(s$lv) <- list(NULL, names(FACT))
  s$lv[is.na(s$lv)] <- 0L
  s
}
set_cols <- function(x, a, b, txt) { if (nchar(x) < b) x <- formatC(x, width = -b); paste0(substr(x, 1, a - 1L), txt, substr(x, b + 1L, nchar(x))) }
lines_of <- function(sec, lev) { i <- which(sec$lev == lev); list(hdr = sec$hdr[i], txt = sec$txt[i]) }
# what one treatment IS, without level numbers (used for the check)
signature <- function(s, j) {
  out <- set_cols(s$trt[j], 1L, 2L, "  ")
  for (k in names(FACT)) if (!is.na(s$pos[[k]])) out <- set_cols(out, s$pos[[k]] - 1L, s$pos[[k]] + 1L, "   ")
  for (k in names(FACT)) { l <- s$lv[j, k]; if (!l || is.null(s$sec[[k]])) next
    x <- lines_of(s$sec[[k]], l); out <- c(out, paste0(k, "|", x$hdr, "|", substring(x$txt, 3L))) }
  out
}

write_merged <- function(cells, srcs, f, base) {   # cells: data.frame(src, j, code) in output order
  maps <- list(); for (k in names(FACT)) maps[[k]] <- integer(0)
  newlev <- function(k, si, old) { id <- paste(si, old); m <- maps[[k]]; if (!is.na(m[id])) return(m[[id]])
    v <- length(m) + 1L; m[id] <- v; maps[[k]] <<- m; v }
  s1 <- srcs[[cells$src[1]]]; trt <- character(nrow(cells))
  for (n in seq_len(nrow(cells))) {
    s <- srcs[[cells$src[n]]]; r <- set_cols(s$trt[cells$j[n]], 1L, 2L, sprintf("%2d", n))
    for (k in names(FACT)) { p <- s$pos[[k]]; if (is.na(p)) next; old <- s$lv[cells$j[n], k]
      r <- set_cols(r, p - 1L, p + 1L, sprintf("%3d", if (old > 0L) newlev(k, cells$src[n], old) else 0L)) }
    trt[n] <- r
  }
  if (any(lengths(maps) > 99L)) stop(sprintf("%s: more than 99 levels in %s", base, paste(names(maps)[lengths(maps) > 99L], collapse = ",")))
  titles <- unique(unlist(lapply(unique(cells$src), function(i) srcs[[i]]$titles)))
  titles <- c(setdiff(titles, grep("^\\*SIMULATION", titles, value = TRUE)), grep("^\\*SIMULATION", titles, value = TRUE))
  out <- c(sub("^(\\*EXP\\.DETAILS: )[A-Za-z0-9]{8}", paste0("\\1", base), s1$head[1]), s1$head[-1])
  out <- c(out, s1$trt_title, s1$trt_hdr, trt, "")
  for (tt in titles) {
    k <- key_of(tt)
    if (is.na(k)) { b <- srcs[[cells$src[1]]]$other[[tt]]; if (!is.null(b)) out <- c(out, tt, b, ""); next }
    m <- maps[[k]]; if (!length(m)) next
    ids <- strsplit(names(m), " "); body <- character(0)
    per <- any(vapply(unique(cells$src), function(i) isTRUE(srcs[[i]]$sec[[k]]$per_level), TRUE))
    rows <- lapply(seq_along(m), function(v) { si <- as.integer(ids[[v]][1]); x <- lines_of(srcs[[si]]$sec[[k]], as.integer(ids[[v]][2]))
      x$txt <- ifelse(is.finite(suppressWarnings(as.integer(substr(x$txt, 1, 2)))), paste0(sprintf("%2d", m[[v]]), substring(x$txt, 3L)), x$txt)
      if (k == "CU") x$txt <- gsub("CAL001", srcs[[si]]$code, x$txt, fixed = TRUE)   # the cultivar of the cell's own province
      x })
    if (per) {                                      # the source repeats its headers for every level (SIMULATION CONTROLS): keep that
      for (x in rows) { last <- ""; for (i in seq_along(x$txt)) { if (x$hdr[i] != last) { body <- c(body, x$hdr[i]); last <- x$hdr[i] }; body <- c(body, x$txt[i]) } }
    } else {                                        # one header, then the rows of every level (FIELDS, CULTIVARS, PLANTING, ...)
      hs <- unique(unlist(lapply(rows, `[[`, "hdr")))
      for (h in hs) body <- c(body, h, unlist(lapply(rows, function(x) x$txt[x$hdr == h])))
    }
    out <- c(out, tt, body, "")
  }
  writeLines(out, f)
}

merge_group <- function(rdirs, dest, crop, label) {
  if (file.exists(file.path(dest, "DSSBatch.v48")) && !FORCE) { log_msg("%s: done before - kept (--force rebuilds)", label); return(NULL) }
  dir.create(dest, recursive = TRUE, showWarnings = FALSE)
  unlink(list.files(dest, pattern = "\\.(SNX|CUL|SPE)$|^DSSBatch\\.v48$|^FILEX_INDEX\\.csv$|^CULTIVARS\\.csv$", full.names = TRUE))
  rdirs <- sort(rdirs); hdr <- NULL; culname <- NULL; culrows <- character(0); srcs <- list(); cells <- list(); spe <- character(0); cr <- NULL; cv <- list()
  for (i in seq_along(rdirs)) {
    rd <- rdirs[i]; cf <- list.files(rd, pattern = "\\.CUL$", full.names = TRUE)
    if (length(cf) != 1L) stop(sprintf("%d .CUL files in %s", length(cf), rd))
    snx <- sort(list.files(rd, pattern = "\\.SNX$", full.names = TRUE)); if (!length(snx)) stop("no FileX in ", rd)
    if (is.null(cr)) cr <- substr(basename(snx[1]), 4, 5)
    code <- sprintf("%s%04d", cr, i)
    cl <- readLines(cf, warn = FALSE, encoding = "latin1"); h <- grep("^@VAR#", cl)[1]
    if (is.null(hdr)) { hdr <- cl[seq_len(h)]; culname <- basename(cf) }
    if (basename(cf) != culname) stop(sprintf("cultivar files differ (%s, %s)", culname, basename(cf)))
    row <- cl[startsWith(cl, "CAL001")]; if (length(row) != 1L) stop("no single CAL001 line in ", cf)
    culrows <- c(culrows, paste0(code, substr(row, 7, nchar(row))))
    cv[[i]] <- data.frame(cultivar = code, province_run_id = basename(rd), cultivar_name_in_cul = trimws(substr(row, 8, 23)), stringsAsFactors = FALSE)
    spe <- c(spe, list.files(rd, pattern = "\\.SPE$", full.names = TRUE))
    for (f in snx) { s <- parse_snx(f); s$code <- code; s$rid <- basename(rd); srcs[[length(srcs) + 1L]] <- s
      cells[[length(cells) + 1L]] <- data.frame(src = length(srcs), j = seq_along(s$trt), stringsAsFactors = FALSE) }
  }
  if (length(spe)) {
    if (length(unique(tools::md5sum(spe))) > 1L) stop("provinces with different .SPE files cannot share one folder")
    file.copy(spe[1], dest, overwrite = TRUE)
  }
  cells <- do.call(rbind, cells); grp <- ceiling(seq_len(nrow(cells)) / CELLS)
  if (max(grp) > 999L) stop("more than 999 FileX")
  bl <- character(0); idx <- list(); n_bad <- 0L
  for (g in unique(grp)) {
    base <- sprintf("CAL%s%03d", cr, g); f <- file.path(dest, paste0(base, ".SNX")); cg <- cells[grp == g, ]
    write_merged(cg, srcs, f, base)
    # check every treatment against its source
    m <- parse_snx(f)
    for (n in seq_len(nrow(cg))) { a <- signature(srcs[[cg$src[n]]], cg$j[n]); b <- signature(m, n)
      a <- gsub("CAL001", srcs[[cg$src[n]]]$code, a, fixed = TRUE); if (!identical(a, b)) n_bad <- n_bad + 1L }
    fl <- m$sec$FL; fr <- fl$txt[fl$hdr == fl$headers[grepl("ID_FIELD", fl$headers)][1]]
    fx <- strsplit(trimws(fr), "\\s+"); fld <- data.frame(L = as.integer(vapply(fx, `[`, "", 1)), id = vapply(fx, `[`, "", 2), ws = vapply(fx, `[`, "", 3))
    k <- match(m$lv[, "FL"], fld$L)
    idx[[g]] <- data.frame(filex = basename(f), TRNO = m$trno, GridID = fld$id[k], weather_station = fld$ws[k],
                           province_run_id = vapply(cg$src, function(i) srcs[[i]]$rid, ""), cultivar = vapply(cg$src, function(i) srcs[[i]]$code, ""),
                           source_filex = vapply(cg$src, function(i) basename(srcs[[i]]$file), ""), source_trno = cg$j, stringsAsFactors = FALSE)
    bl <- c(bl, sprintf("%-89s%7d%7d%7d%7d%7d", basename(f), m$trno, 1L, 0L, 0L, 0L))
  }
  if (n_bad) stop(sprintf("%d treatments differ from their source after the merge", n_bad))
  writeLines(c(hdr, culrows, ""), file.path(dest, culname))
  writeLines(c("$BATCH", "", paste0("@FILEX", strrep(" ", 88), "TRTNO     RP     SQ     OP     CO"), bl), file.path(dest, "DSSBatch.v48"))
  ix <- do.call(rbind, idx); utils::write.csv(ix, file.path(dest, "FILEX_INDEX.csv"), row.names = FALSE)
  utils::write.csv(do.call(rbind, cv), file.path(dest, "CULTIVARS.csv"), row.names = FALSE)
  if (anyNA(ix$GridID)) stop("treatments without a field")
  log_msg("%-72s %4d provinces -> %3d FileX, %5d cells, checked", label, length(rdirs), max(grp), nrow(ix))
  data.frame(folder = label, crop = crop, provinces = length(rdirs), filex = max(grp), treatments = nrow(ix), grid_cells = length(unique(ix$GridID)),
             cultivar_file = culname, stations = length(unique(ix$weather_station)), stringsAsFactors = FALSE)
}

sub_dirs <- function(d) sort(list.dirs(d, recursive = FALSE, full.names = TRUE))
logs <- list(); run1 <- function(rd, dest, crop, label) tryCatch(merge_group(rd, dest, crop, label),
  error = function(e) { log_msg("FAILED %s: %s", label, conditionMessage(e)); data.frame(folder = label, crop = crop, error = conditionMessage(e)) })
for (sd in sub_dirs(EXP)) { if (!grepl("^[AB]_", basename(sd))) next
  for (rn in sub_dirs(sd)) for (wd in sub_dirs(rn)) for (cd in sub_dirs(wd)) {
    crop <- basename(cd); rdirs <- sub_dirs(cd); if (!length(rdirs)) next
    rel <- file.path(basename(sd), basename(rn), basename(wd), crop)
    if (length(ONLY) && !any(vapply(ONLY, function(o) grepl(o, rel, fixed = TRUE), TRUE))) next
    if (basename(rn) == TUNE) { st <- sub("^WIN_[0-9]+_", "", basename(rdirs))           # WIN_<province>_<setting>: one folder per setting
      for (s in sort(unique(st))) logs[[length(logs) + 1L]] <- run1(rdirs[st == s], file.path(OUT, rel, s), crop, file.path(rel, s))
    } else logs[[length(logs) + 1L]] <- run1(rdirs, file.path(OUT, rel), crop, rel)
  } }
logs <- Filter(Negate(is.null), logs)
if (length(logs)) {
  cols <- unique(c("folder", "crop", "provinces", "filex", "treatments", "grid_cells", "cultivar_file", "stations", "error"))
  lg <- do.call(rbind, lapply(logs, function(y) { for (k in setdiff(cols, names(y))) y[[k]] <- NA; y[, cols] }))
  lf <- file.path(dirname(normalizePath(OUT)), "MERGE_LOG.csv")
  if (file.exists(lf)) { o <- utils::read.csv(lf, stringsAsFactors = FALSE); lg <- rbind(o[!o$folder %in% lg$folder, cols], lg) }
  utils::write.csv(lg, lf, row.names = FALSE)
  nf <- sum(!is.na(lg$error)); log_msg("%d folders, %d failed -> %s", nrow(lg), nf, lf); if (nf) quit(status = 1)
} else log_msg("nothing new to merge")
