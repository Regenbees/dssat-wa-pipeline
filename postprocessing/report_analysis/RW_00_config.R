# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : reports_work/codes/RW_00_config.R
# =============================================================================
# Paths, periods, labels, colours and map helpers shared by the analysis of Reports 2, 3 and 4.
# Every folder can be overridden with an environment variable (WA_DB, WA_TRANSFER, WA_SHP, WA_WORK).

suppressMessages({ library(data.table); library(ggplot2); library(sf); library(patchwork) })
env <- function(k, d) { v <- Sys.getenv(k, ""); if (nzchar(v)) v else d }
OD <- env("WA_BASE", path.expand("~"))   # folder that holds CLIMAKID_PIK/ and PIK_Crop_Modeling/ (2026-12-02: no longer fixed to one computer)
DB       <- env("WA_DB", path.expand("~/ClusterSync/database_reports"))          # <run>/<Crop>/<Crop>_grid_year_<scenario>.csv.gz
TRANSFER <- env("WA_TRANSFER", file.path(OD, "CLIMAKID_PIK/WA_simulations/transfer"))
SHP      <- env("WA_SHP", file.path(OD, "PIK_Crop_Modeling/shp/westafrica.shp"))
WORK     <- env("WA_WORK", file.path(OD, "CLIMAKID_PIK/WA_simulations/reports_work"))
LOOKUP   <- file.path(TRANSFER, "lookup", "grid_lookup.csv")
SUMM     <- file.path(WORK, "summaries")
FIGS     <- file.path(WORK, "figures_review")
TABS     <- file.path(WORK, "tables")
for (d in c(SUMM, FIGS, TABS)) dir.create(d, recursive = TRUE, showWarnings = FALSE)

CROPS    <- c("Maize", "Rice", "Sorghum", "PearlMillet", "Cassava")
CROP_LAB <- c(Maize = "Maize", Rice = "Rice", Sorghum = "Sorghum", PearlMillet = "Pearl millet", Cassava = "Cassava")
RUNS     <- c("standard", "co2_284", "adapt_irr", "adapt_fert_L2", "adapt_both_L2", "sow_m20", "sow_m10", "sow_p10", "sow_p20")
SCENS    <- c("historical", "historicalLowCO2", "hist-nat", "w5e5")
SCEN_LAB <- c(historical = "Historical", historicalLowCO2 = "HistoricalLowCO2", `hist-nat` = "Hist-nat", w5e5 = "W5E5")
# periods as in Report 2: harvest years common to all crops; recent period = the contrast period
YEARS_ALL <- 1961:2018; P_EARLY <- 1961:1989; P_RECENT <- 1990:2018; P_W5E5 <- 1979:2017
# productive cells (as Report 2): ensemble-mean hist-nat yield of the recent period, standard run, at or above this value (kg/ha)
MIN_YIELD <- c(Maize = 100, Rice = 100, Sorghum = 100, PearlMillet = 100, Cassava = 1000)
# bin width of the seasonal yield distributions (kg/ha)
BIN <- c(Maize = 50, Rice = 50, Sorghum = 50, PearlMillet = 25, Cassava = 250)

log_msg <- function(...) cat(format(Sys.time(), "%H:%M:%S"), sprintf(...), "\n")
db_file <- function(run, crop, scen) file.path(DB, run, crop, sprintf("%s_grid_year_%s.csv.gz", crop, scen))

# ---- look and maps ----------------------------------------------------------------------------------------------------
FONT <- env("WA_FONT", "Arial")              # report figures in Arial; slide versions with WA_FONT="Google Sans"
theme_rw <- function(base = 8) theme_bw(base_size = base, base_family = FONT) +
  theme(panel.grid.minor = element_blank(), strip.background = element_rect(fill = "grey95", colour = "grey70"),
        strip.text = element_text(face = "bold"), legend.position = "bottom", plot.title = element_text(size = base + 1, face = "bold"))
load_map <- function() {
  sf::sf_use_s2(FALSE)
  shp <- sf::st_read(SHP, quiet = TRUE)
  by_c <- split(seq_len(nrow(shp)), shp$COUNTRY)
  sf::st_sf(country = names(by_c), geometry = do.call(c, lapply(by_c, function(i) suppressMessages(sf::st_union(sf::st_geometry(shp)[i])))), crs = sf::st_crs(shp))
}
lookup <- function() fread(LOOKUP, encoding = "UTF-8")
# one map panel: tiles of 0.5 degree cells coloured by a factor or a number
map_panel <- function(x, var, scale, cty, xlim, ylim, title = NULL, ylab = NULL) {
  ggplot() + geom_tile(data = x, aes(lon, lat, fill = .data[[var]]), width = 0.5, height = 0.5) +
    geom_sf(data = cty, fill = NA, colour = "grey25", linewidth = 0.15) + scale + coord_sf(xlim = xlim, ylim = ylim, expand = FALSE) +
    labs(title = title, x = NULL, y = ylab) + theme_void(base_size = 8, base_family = FONT) +
    theme(plot.title = element_text(face = "bold", hjust = 0.5, size = 8.5),
          axis.title.y = element_text(angle = 90, face = "bold", size = 8.5, margin = margin(r = 3)),
          legend.position = "none", panel.border = element_rect(colour = "grey60", fill = NA, linewidth = 0.3), plot.margin = margin(1, 1, 1, 1))
}
legend_panel <- function(levels, pal) {
  ggplot(data.frame(lev = factor(levels, levels = levels), x = 1, y = seq_along(levels)), aes(x, y, fill = lev)) + geom_tile() +
    scale_fill_manual(values = setNames(pal, levels), drop = FALSE, name = NULL) + coord_cartesian(xlim = c(10, 11)) + theme_void(base_family = FONT) +
    theme(legend.position = "left", legend.key.width = unit(0.3, "cm"), legend.key.height = unit(0.3, "cm"),
          legend.text = element_text(size = 6.5), plot.margin = margin(0, 0, 0, 0))
}
# yield classes (green) and change classes (red-blue, % change), as in Report 2
PAL_Y <- c("#FFFFCC", "#D9F0A3", "#ADDD8E", "#78C679", "#31A354", "#006837", "#00441B")
yield_classes <- function(v_all) {
  top <- quantile(v_all, 0.98, names = FALSE, na.rm = TRUE)
  br <- pretty(c(0, top), n = 6); br <- br[br <= top * 1.001]; br <- br[seq_len(min(length(br), 7))]
  kk <- max(br) >= 10000
  fb <- function(v) if (kk) format(v / 1000, trim = TRUE) else format(v, big.mark = ",", trim = TRUE)
  list(br = br, lab = c(paste0(fb(br[-length(br)]), "-", fb(br[-1])), paste0("> ", fb(br[length(br)]))), thousand = kk)
}
LB_D <- c("< -20", "-20 to -10", "-10 to -5", "-5 to 5", "5 to 10", "10 to 20", "> 20", "not significant")
BR_D <- c(-Inf, -20, -10, -5, 5, 10, 20, Inf)
PAL_D <- c("#B2182B", "#EF8A62", "#FDDBC7", "#F7F7F7", "#D1E5F0", "#67A9CF", "#2166AC", "#D0D0D0")
cut_d <- function(v, sig = rep(TRUE, length(v))) { z <- as.character(cut(v, BR_D, labels = LB_D[1:7], right = FALSE)); z[!sig] <- LB_D[8]; factor(z, levels = LB_D) }
# wider classes for large gains (adaptation)
LB_G <- c("< -10", "-10 to 0", "0 to 10", "10 to 25", "25 to 50", "50 to 100", "> 100", "not significant")
BR_G <- c(-Inf, -10, 0, 10, 25, 50, 100, Inf)
PAL_G <- c("#B2182B", "#FDDBC7", "#F7F7F7", "#C6DBEF", "#6BAED6", "#2171B5", "#08306B", "#D0D0D0")
cut_g <- function(v, sig = rep(TRUE, length(v))) { z <- as.character(cut(v, BR_G, labels = LB_G[1:7], right = FALSE)); z[!sig] <- LB_G[8]; factor(z, levels = LB_G) }
COL_SCEN <- c(historical = "#B2182B", `hist-nat` = "#2166AC", co2_284 = "#E08214", w5e5 = "#1B7837")

# ---- reading the summaries and comparing runs -------------------------------------------------------------------------
read_cell <- function(run, crop, scen, var = "m_recent") {
  f <- file.path(SUMM, sprintf("cell_%s_%s_%s.csv.gz", run, crop, scen)); if (!file.exists(f)) return(NULL)
  x <- fread(f); setnames(x, var, "v"); x[, .(gcm, GridID, v)]
}
productive <- function(cr) { P <- fread(file.path(SUMM, "productive_cells.csv")); P[P$crop == cr & P$productive == TRUE, GridID] }
# paired comparison over the same realizations (same weather): run A minus run B per realization, t test of the mean difference
paired_cmp <- function(A, B) {
  x <- merge(A, B, by = c("gcm", "GridID"), suffixes = c("_a", "_b"))
  x[, .(mean_a = mean(v_a), mean_b = mean(v_b), n = .N, d = mean(v_a - v_b), sdd = sd(v_a - v_b)), by = GridID][
    , `:=`(pct = 100 * d / mean_b, p = { t <- d / (sdd / sqrt(n)); ifelse(is.finite(t), 2 * pt(-abs(t), n - 1), ifelse(abs(d) < 1e-9, 1, 0)) })][]
}
# unpaired comparison of two ensembles (Welch t test over realization means), as in Report 2
welch_cmp <- function(A, B) {
  a <- A[, .(mean_a = mean(v), va = var(v), na = .N), by = GridID]; b <- B[, .(mean_b = mean(v), vb = var(v), nb = .N), by = GridID]
  x <- merge(a, b, by = "GridID")
  x[, `:=`(d = mean_a - mean_b, pct = 100 * (mean_a - mean_b) / mean_b)]
  x[, p := { se <- sqrt(va / na + vb / nb); t <- d / se; df <- (va / na + vb / nb)^2 / ((va / na)^2 / (na - 1) + (vb / nb)^2 / (nb - 1))
             ifelse(is.finite(t), 2 * pt(-abs(t), df), ifelse(abs(d) < 1e-9, 1, 0)) }]
  x[]
}
read_domain <- function(run, crop, scen) { f <- file.path(SUMM, sprintf("domain_year_%s_%s_%s.csv", run, crop, scen)); if (file.exists(f)) fread(f, encoding = "UTF-8") else NULL }
read_dist <- function(run, crop, scen) { f <- file.path(SUMM, sprintf("dist_%s_%s_%s.csv", run, crop, scen)); if (file.exists(f)) fread(f, encoding = "UTF-8") else NULL }
save_fig <- function(p, name, w, h) {
  f <- file.path(FIGS, paste0(Sys.getenv("WA_FIG_PREFIX", ""), name, ".png")); ggsave(f, p, width = w, height = h, dpi = 300, device = ragg::agg_png, bg = "white"); log_msg("figure %s", basename(f)); invisible(f)
}
# map grid with aligned columns: rows = list of lists of panels (same length), widths per column
map_grid <- function(rows, widths) wrap_plots(unlist(rows, recursive = FALSE), ncol = length(rows[[1]]), widths = widths, byrow = TRUE)
# smooth distribution curves (kernel density) from the binned seasonal yields: one curve per group, from 0 to the 99.5th
# percentile of the group; adjust > 1 gives a smoother, bell-shaped curve (Gaussian kernel, bandwidth = adjust x Silverman's rule)
smooth_dist <- function(D, by, adjust = 2.5) {
  D[, {
    o <- order(bin); x <- bin[o] + BIN[crop[1]] / 2; w <- n[o] / sum(n)
    top <- x[which(cumsum(w) >= 0.995)[1]]
    m <- sum(w * x); s <- sqrt(sum(w * (x - m)^2)); bw <- adjust * 0.9 * s * sum(n)^(-1 / 5)
    bw <- max(bw, 0.28 * s)                                    # with millions of seasons Silverman's rule is tiny: smoothing width at least 28 % of the SD gives bell-shaped curves
    d <- stats::density(x, weights = w, bw = bw, from = 0, to = top, n = 400)
    .(x = d$x, dens = d$y) }, by = by]
}
