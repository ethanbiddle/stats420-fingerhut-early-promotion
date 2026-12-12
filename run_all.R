# Runs the full analysis in order. Set FINGERHUT_DATA first (see README).
# Scripts 01, 02 and 05b are exploratory/diagnostic and can be skipped for a
# quicker reproduction of the reported estimates.

scripts <- c(
  "01_data_audit.R",
  "02_exploratory_promotion.R",
  "03_check_interventional_data.R",
  "03b_campaign_quasi_experiment.R",
  "04_build_analysis_cohort.R",
  "05_descriptives.R",
  "05b_first_event_and_history_diagnostics.R",
  "06_primary_model.R",
  "07_supporting_models.R",
  "08_iptw.R",
  "09_sensitivity_evalue.R"
)

for (s in scripts) {
  message("\n===== Running ", s, " =====")
  source(file.path("R", s), echo = FALSE)
}

message("\nDone. Summary tables are in output/tables/.")
