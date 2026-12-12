# =============================================================================
# 06_primary_model.R
# Primary calendar-adjusted analysis.
#
#   logit P(shipped = 1) = early_promotion + had_prior_promotion
#                          + had_prior_shipment + start_month
#
# Standard errors are clustered by customer (a customer can contribute several
# journeys). The adjusted effect is reported on the risk scale by marginal
# standardization: predict every journey's shipment probability with
# early_promotion set to 0 and to 1, then average.
# =============================================================================

source(file.path(if (basename(getwd()) == "R") ".." else ".", "R", "00_config.R"))

analysis_data <- readRDS(file.path(output_dir, "analysis_data.rds"))

primary <- fit_adjusted_model(
  shipped ~ early_promotion + had_prior_promotion + had_prior_shipment +
    start_month,
  data = analysis_data,
  label = "Primary: calendar-adjusted"
)

primary$coefficients
primary$odds_ratio
primary$standardized

save_table(primary$odds_ratio, "primary_odds_ratio")
save_table(primary$standardized, "primary_standardized")

saveRDS(primary$standardized, file.path(output_dir, "primary_standardized.rds"))
