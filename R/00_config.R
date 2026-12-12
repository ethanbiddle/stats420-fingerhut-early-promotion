# =============================================================================
# 00_config.R
# Shared setup: packages, data path, DuckDB connection, and the `events` view.
# Every other script sources this file first.
#
# The raw Fingerhut export is NOT included in this repository. Point the
# FINGERHUT_DATA environment variable at your local copy of the event log, e.g.
#   Sys.setenv(FINGERHUT_DATA = "~/data/fingerhut/export-001.csv")
# or add FINGERHUT_DATA=... to a local .Renviron file (ignored by git).
# =============================================================================

required_packages <- c("DBI", "duckdb", "dplyr", "sandwich", "lmtest", "ggplot2")

missing_packages <- required_packages[
  !vapply(required_packages, requireNamespace, logical(1), quietly = TRUE)
]
if (length(missing_packages) > 0) {
  install.packages(missing_packages)
}

suppressPackageStartupMessages({
  library(DBI)
  library(duckdb)
  library(dplyr)
  library(sandwich)
  library(lmtest)
  library(ggplot2)
})

# ---- Paths -------------------------------------------------------------------

# Repository root (works when scripts are run from the repo root or from R/)
repo_root <- if (basename(getwd()) == "R") normalizePath("..") else getwd()

data_file <- Sys.getenv("FINGERHUT_DATA", unset = NA)
if (is.na(data_file) || !file.exists(data_file)) {
  stop(
    "Set the FINGERHUT_DATA environment variable to the path of the ",
    "Fingerhut event-log CSV before running the analysis."
  )
}
data_file <- normalizePath(data_file, winslash = "/", mustWork = TRUE)

output_dir <- file.path(repo_root, "output")
table_dir  <- file.path(output_dir, "tables")
dir.create(table_dir, recursive = TRUE, showWarnings = FALSE)

# ---- Database connection -----------------------------------------------------

# Re-use an open connection if a previous script already created one
if (!exists("con") || !DBI::dbIsValid(con)) {
  con <- DBI::dbConnect(
    duckdb::duckdb(),
    dbdir = file.path(output_dir, "fingerhut_analysis.duckdb")
  )
}

sql_path <- gsub("'", "''", data_file)

DBI::dbExecute(
  con,
  sprintf(
    "CREATE OR REPLACE VIEW events AS
     SELECT * FROM read_csv_auto('%s', header = true)",
    sql_path
  )
)

# ---- Helper to run a query stored in sql/ -------------------------------------

read_sql <- function(name) {
  paste(readLines(file.path(repo_root, "sql", name), warn = FALSE),
        collapse = "\n")
}

source(file.path(repo_root, "R", "helpers.R"))
