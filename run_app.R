# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-08 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : run_app.R
# =============================================================================
# Launch the DSSAT input-builder interface.
#
#   cd dssat-autocal
#   Rscript run_app.R
#
# Then open the URL it prints (it also tries to open your browser).
# Stop with Ctrl+C.

# Resolve this script's folder robustly (works with Rscript, R CMD, source()).
.args <- commandArgs(FALSE)
.fa <- grep("^--file=", .args, value = TRUE)
app_dir <- if (length(.fa)) dirname(sub("^--file=", "", .fa[1])) else getwd()
if (length(app_dir) != 1 || is.na(app_dir) || !nzchar(app_dir)) app_dir <- getwd()
app_dir <- normalizePath(app_dir, mustWork = FALSE)
setwd(app_dir)

for (pkg in c("shiny", "sf", "foreign", "shinyFiles", "DT")) {
  if (!requireNamespace(pkg, quietly = TRUE)) {
    message("Installing ", pkg, " ...")
    install.packages(pkg, repos = "https://cloud.r-project.org")
  }
}

# Pick the first free port from a small list.
port <- NULL
for (p in c(7845, 7846, 7847, 8100, 8787)) {
  con <- suppressWarnings(try(base::socketConnection("127.0.0.1", p, blocking = TRUE,
                              open = "r+", timeout = 1), silent = TRUE))
  if (inherits(con, "try-error")) { port <- p; break } else close(con)
}
if (is.null(port)) port <- 7845

cat(sprintf("\nStarting the input-builder at  http://127.0.0.1:%d\n", port))
cat("If the browser does not open, paste that URL into your browser. Ctrl+C to stop.\n\n")
shiny::runApp(app_dir, launch.browser = TRUE, port = port, host = "127.0.0.1")
