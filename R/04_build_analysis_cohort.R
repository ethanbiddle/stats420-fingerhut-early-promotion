# =============================================================================
# 04_build_analysis_cohort.R
# Builds the journey-level analysis dataset for the 24-hour landmark design.
#
#   Unit:        reconstructed (account_id, customer_id) journey
#   Time zero:   first recorded event of the journey
#   Eligibility: journey_start + 61 days <= last timestamp in the export, and
#                no order_shipped during the first 24 hours
#   Treatment:   early_promotion = 1 if the first promotion_created occurs
#                strictly before journey_start + 24 hours
#   Outcome:     shipped = 1 if the first order_shipped falls in
#                [journey_start + 24 hours, journey_start + 61 days)
#   Covariates:  prior promotion, prior shipment, prior journey count (from
#                the customer's journeys that ended before this one began),
#                first-event pathway, and journey start month
#
# Output: output/analysis_data.rds (journey-level; git-ignored, never commit)
#         output/tables/eligibility_*.csv, crossover.csv (aggregates only)
# =============================================================================

source(file.path(if (basename(getwd()) == "R") ".." else ".", "R", "00_config.R"))

# ---- Eligibility and exclusions --------------------------------------------

eligibility_by_month <- DBI::dbGetQuery(con, read_sql("eligibility_by_month.sql"))
eligibility_by_month

eligibility_totals <- eligibility_by_month %>%
  summarise(
    total_journeys = sum(total_journeys),
    eligible_journeys = sum(eligible_journeys),
    insufficient_followup = sum(insufficient_followup),
    early_shipment_exclusions = sum(early_shipment_exclusions)
  ) %>%
  mutate(
    eligible_pct = 100 * eligible_journeys / total_journeys,
    insufficient_followup_pct = 100 * insufficient_followup / total_journeys,
    early_shipment_exclusions_pct = 100 * early_shipment_exclusions / total_journeys
  )

eligibility_totals

save_table(eligibility_by_month, "eligibility_by_month")
save_table(eligibility_totals, "eligibility_totals")

# ---- Journey-level analysis dataset -----------------------------------------

analysis_data <- DBI::dbGetQuery(con, read_sql("analysis_cohort.sql")) %>%
  mutate(
    prior_journey_group = factor(
      case_when(
        prior_journey_count == 0 ~ "0",
        prior_journey_count == 1 ~ "1",
        TRUE ~ "2+"
      ),
      levels = c("0", "1", "2+")
    ),
    start_month = factor(start_month)
  )

dim(analysis_data)
colSums(is.na(analysis_data))
nlevels(analysis_data$start_month)

saveRDS(analysis_data, file.path(output_dir, "analysis_data.rds"))

# ---- Treatment crossover in the comparison group ------------------------------

crossover <- DBI::dbGetQuery(con, read_sql("crossover.sql"))
crossover
save_table(crossover, "crossover")
