# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : tests/test_metrics.R
# =============================================================================
# Minimal self-contained tests for the fixed-width editor and metrics.
#   Rscript tests/test_metrics.R
this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))
source(file.path(root, "R", "fixedwidth.R"))
source(file.path(root, "R", "metrics.R"))

fail <- 0
check <- function(cond, msg) {
  if (isTRUE(cond)) cat("ok  -", msg, "\n")
  else { cat("FAIL-", msg, "\n"); fail <<- fail + 1 }
}
approx <- function(a, b, tol = 1e-6) is.finite(a) && abs(a - b) < tol

# --- metrics ---
sim <- c(10, 12, 14, 16); obs <- c(11, 11, 15, 15)
check(approx(m_rmse(sim, obs), 1.0), "rmse of +/-1 errors is 1")
check(approx(m_mbe(sim, obs), 0.0), "mbe cancels to 0")
check(approx(m_r2(c(1,2,3), c(2,4,6)), 1.0), "r2 of perfectly linear is 1")
check(m_d_index(sim, obs) > 0.8, "d_index high for close fit")
check(is.na(m_rmse(c(NA, NA), c(1, 2))), "rmse NA when no valid pairs")

# --- fixed-width round-trip (right-justified numeric columns) ---
header <- "@VAR#  VRNAME.......... EXPNO   ECO#    P1    P2    P5    G2    G3 PHINT"
row    <- "IB0011 PIO3382             . IB0001 200.0 0.750 800.0 750.0  8.50 38.90"
check(get_line_value(row, header, "P1") == "200.0", "read P1 field")
check(get_line_value(row, header, "VAR#") == "IB0011", "read left-justified code")
row2 <- set_line_value(row, header, "P1", 240)
check(get_line_value(row2, header, "P1") == "240.0", "write P1 preserves 1 decimal")
check(nchar(row2) == nchar(row), "row width unchanged after edit")
check(get_line_value(row2, header, "G2") == "750.0", "neighbour column intact")
check(get_line_value(row2, header, "PHINT") == "38.90", "last column intact")

# cultivar name containing a space must not shift the numeric columns
sprow <- "IB0035 McCurdy 84aa         . IB0001 259.0 1.193 947.1 924.3 8.168 43.00"
check(get_line_value(sprow, header, "VAR#") == "IB0035", "code read despite spaced name")
check(get_line_value(sprow, header, "P1") == "259.0", "P1 read despite spaced name")
check(get_line_value(sprow, header, "G2") == "924.3", "G2 read despite spaced name")
sprow2 <- set_line_value(sprow, header, "P1", 275)
check(get_line_value(sprow2, header, "P1") == "275.0", "P1 write despite spaced name")
check(get_line_value(sprow2, header, "G2") == "924.3", "G2 intact after spaced-name edit")
check(nchar(sprow2) == nchar(sprow), "spaced-name row width unchanged")

cat(sprintf("\n%s\n", if (fail == 0) "ALL TESTS PASSED" else paste(fail, "FAILURE(S)")))
if (fail > 0) quit(status = 1)
