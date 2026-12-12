# =============================================================================
# 05_descriptives.R
# Unadjusted comparisons and overlap checks on the analysis cohort.
# Requires output/analysis_data.rds from 04_build_analysis_cohort.R.
# =============================================================================

source(file.path(if (basename(getwd()) == "R") ".." else ".", "R", "00_config.R"))

analysis_data <- readRDS(file.path(output_dir, "analysis_data.rds"))

# ---- 1. Crude shipment risk by treatment --------------------------------------

crude <- analysis_data %>%
  group_by(early_promotion) %>%
  summarise(
    journeys = n(),
    shipped = sum(shipped),
    not_shipped = sum(shipped == 0),
    shipment_risk_pct = round(100 * mean(shipped), 2),
    .groups = "drop"
  )

crude
crude_rd_pp <- diff(crude$shipment_risk_pct)
crude_rr <- crude$shipment_risk_pct[2] / crude$shipment_risk_pct[1]
c(crude_risk_difference_pp = crude_rd_pp, crude_risk_ratio = crude_rr)

save_table(crude, "crude_shipment_by_treatment")

# ---- 2. First-event pathway by treatment ----------------------------------------

pathway_counts <- analysis_data %>%
  count(first_event_pathway, early_promotion) %>%
  arrange(first_event_pathway, early_promotion)
pathway_counts
save_table(pathway_counts, "first_event_pathway_by_treatment")

# ---- 3. Repeated journeys per customer (motivates clustered SEs) ---------------

journeys_per_customer <- analysis_data %>%
  count(customer_id, name = "journey_count") %>%
  summarise(
    unique_customers = n(),
    customers_with_multiple_journeys = sum(journey_count > 1),
    maximum_journeys_per_customer = max(journey_count),
    percentage_with_multiple_journeys = round(100 * mean(journey_count > 1), 2)
  )
journeys_per_customer
save_table(journeys_per_customer, "journeys_per_customer")

# ---- 4. Covariate overlap ---------------------------------------------------

overlap_by <- function(var) {
  analysis_data %>%
    group_by(level = .data[[var]], early_promotion) %>%
    summarise(journeys = n(),
              shipment_rate = mean(shipped),
              .groups = "drop") %>%
    mutate(covariate = var, level = as.character(level), .before = 1)
}

overlap <- bind_rows(
  overlap_by("prior_journey_group"),
  overlap_by("had_prior_promotion"),
  overlap_by("had_prior_shipment")
)
overlap
save_table(overlap, "covariate_overlap")

# ---- 5. Shipment risk by start month and treatment ------------------------------

monthly <- analysis_data %>%
  group_by(start_month, early_promotion) %>%
  summarise(journeys = n(),
            shipped = sum(shipped),
            shipment_rate_pct = round(100 * mean(shipped), 2),
            .groups = "drop")
monthly
save_table(monthly, "shipment_by_start_month")

monthly_plot <- monthly %>%
  mutate(group = ifelse(early_promotion == 1, "Early promotion",
                        "No early promotion"),
         month = as.Date(paste0(start_month, "-01"))) %>%
  ggplot(aes(month, shipment_rate_pct, colour = group)) +
  geom_line() +
  labs(x = "Journey start month", y = "Shipment within 60 days (%)",
       colour = NULL) +
  theme_minimal() +
  theme(legend.position = "bottom")

ggsave(file.path(output_dir, "shipment_by_start_month.png"),
       monthly_plot, width = 7, height = 3.5, dpi = 200)
