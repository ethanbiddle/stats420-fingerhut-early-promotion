# Early Promotional Exposure and Subsequent Shipment in Fingerhut Customer Journeys

STATS 420 – Causal Inference, Fall 2026 · Ethan Biddle

This repository contains the code and report for a landmark analysis of the
Fingerhut customer-journey event log (project Option A). The question:

> Among Fingerhut journeys with at least 61 days of observable follow-up and
> no shipment in their first 24 hours, how does recording at least one
> promotion in the first 24 hours, compared with none, change the probability
> that an order ships during the following 60 days?

The final report is [`report/STATS420_Fingerhut_Report.pdf`](report/STATS420_Fingerhut_Report.pdf)
(source: [`report/STATS420_Fingerhut_Report.Rmd`](report/STATS420_Fingerhut_Report.Rmd)).

## Repository layout

```
R/
  00_config.R                                packages, data path, DuckDB connection
  helpers.R                                  standardization, clustered ORs, SMDs, E-values
  01_data_audit.R                            structure checks on the raw event log
  02_exploratory_promotion.R                 exploratory queries used to design the study
  03_check_interventional_data.R             daily promotion coverage (blanket-campaign search)
  03b_campaign_quasi_experiment.R            campaign coverage of open journeys; start-time comparison
  04_build_analysis_cohort.R                 eligibility, analysis dataset, crossover
  05_descriptives.R                          crude risks, overlap, monthly trends
  05b_first_event_and_history_diagnostics.R  first-event pathway and prior-history checks
  06_primary_model.R                         calendar-adjusted logistic model + standardization
  07_supporting_models.R                     pathway-adjusted and prior-journey-count models
  08_iptw.R                                  propensity scores, ATE weights, balance
  09_sensitivity_evalue.R                    E-values for unmeasured confounding
sql/                                         core queries read by the R scripts
report/                                      R Markdown source and rendered PDF
output/tables/                               aggregate result tables (created on run)
run_all.R                                    runs every script in order
```

## Reproducing the analysis

1. Download the Fingerhut event-log export from the link in the course
   project handout. **The raw data are not included in this repository.**
2. Tell R where the file is, either in the R session

   ```r
   Sys.setenv(FINGERHUT_DATA = "/path/to/export-001.csv")
   ```

   or with a line `FINGERHUT_DATA=/path/to/export-001.csv` in a local
   `.Renviron` file.
3. From the repository root run

   ```r
   source("run_all.R")
   ```

   Missing packages (`DBI`, `duckdb`, `dplyr`, `sandwich`, `lmtest`,
   `ggplot2`) are installed automatically. Scripts 01, 02 and 05b are
   exploratory and can be skipped; 06–09 depend on the dataset written by 04.
4. To rebuild the report, knit `report/STATS420_Fingerhut_Report.Rmd`
   (requires `rmarkdown`, `knitr` and a LaTeX installation). The report's
   tables contain the estimates produced by the scripts above, so it knits
   without the raw data.

The full pipeline reads ~65 million rows through DuckDB and fits models on
~1.66 million journeys; expect it to take several minutes and a few GB of RAM.

Journey-level data (`output/analysis_data.rds`) and the DuckDB file are
git-ignored and should never be committed.

## Software

Developed with R 4.x and DuckDB. Record the exact versions used for the final
run with `sessionInfo()` and list them in the report appendix.
