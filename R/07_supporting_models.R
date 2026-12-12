# =============================================================================
# 07_supporting_models.R
# Supporting regression analyses (all with customer-clustered SEs):
#
#   A. First-event pathway adjustment. Excludes journeys whose first event is
#      promotion_created (these are treated by construction, so there is no
#      comparison journey with the same pathway) and adds the grouped
#      first-event pathway. This targets a different population than the
#      primary model.
#   B. Prior journey count. Adds the 0 / 1 / 2+ prior-journey category to the
#      primary specification.
#   C. Earlier specifications without calendar month, kept for comparison.
# =============================================================================

source(file.path(if (basename(getwd()) == "R") ".." else ".", "R", "00_config.R"))

analysis_data <- readRDS(file.path(output_dir, "analysis_data.rds"))

# ---- A. First-event pathway adjustment ----------------------------------------

pathway_data <- analysis_data %>%
  filter(first_event_pathway != "Promotion_first") %>%
  mutate(first_event_pathway = factor(first_event_pathway),
         start_month = droplevels(start_month))

nrow(analysis_data) - nrow(pathway_data)   # promotion-first journeys excluded
table(pathway_data$first_event_pathway)

pathway <- fit_adjusted_model(
  shipped ~ early_promotion + had_prior_promotion + had_prior_shipment +
    first_event_pathway + start_month,
  data = pathway_data,
  label = "Secondary: first-event pathway adjusted"
)

pathway$odds_ratio
pathway$standardized

# ---- B. Prior journey count ---------------------------------------------------------

table(analysis_data$prior_journey_group, analysis_data$early_promotion)

prior_count <- fit_adjusted_model(
  shipped ~ early_promotion + had_prior_promotion + had_prior_shipment +
    prior_journey_group + start_month,
  data = analysis_data,
  label = "Sensitivity: + prior journey count"
)

prior_count$odds_ratio
prior_count$standardized

# ---- C. Specifications without calendar month ---------------------------------------

no_month <- fit_adjusted_model(
  shipped ~ early_promotion + had_prior_promotion + had_prior_shipment,
  data = analysis_data,
  label = "Without calendar month"
)

no_month_pathway <- fit_adjusted_model(
  shipped ~ early_promotion + had_prior_promotion + had_prior_shipment +
    first_event_pathway,
  data = pathway_data,
  label = "Without calendar month: pathway adjusted"
)

# ---- Collect ---------------------------------------------------------------------------

supporting_or <- bind_rows(
  pathway$odds_ratio, prior_count$odds_ratio,
  no_month$odds_ratio, no_month_pathway$odds_ratio
)
supporting_standardized <- bind_rows(
  pathway$standardized, prior_count$standardized,
  no_month$standardized, no_month_pathway$standardized
)

supporting_or
supporting_standardized

save_table(supporting_or, "supporting_odds_ratios")
save_table(supporting_standardized, "supporting_standardized")
