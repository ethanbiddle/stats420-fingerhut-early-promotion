# =============================================================================
# 08_iptw.R
# Inverse probability of treatment weighting (ATE weights) as an alternative
# estimator that relies on a treatment model instead of an outcome model.
#
#   1. Propensity model: early_promotion ~ prior promotion + prior shipment
#      + start month (same covariates as the primary outcome model)
#   2. Overlap: propensity-score quantiles by treatment group
#   3. Unstabilized ATE weights; effective sample size per group
#   4. Weighted marginal risks with untruncated and 1st/99th-percentile
#      truncated weights (customer-clustered SEs)
#   5. Covariate balance (standardized mean differences) before and after
#      weighting
#
# Note: the sandwich SEs treat the estimated weights as fixed, which usually
# makes intervals slightly conservative for the ATE.
# =============================================================================

source(file.path(if (basename(getwd()) == "R") ".." else ".", "R", "00_config.R"))

analysis_data <- readRDS(file.path(output_dir, "analysis_data.rds"))

# ---- 1. Propensity model -------------------------------------------------------

propensity_model <- glm(
  early_promotion ~ had_prior_promotion + had_prior_shipment + start_month,
  family = binomial(link = "logit"),
  data = analysis_data
)

analysis_data$propensity_score <- predict(propensity_model, type = "response")

# ---- 2. Overlap --------------------------------------------------------------------

propensity_summary <- analysis_data %>%
  group_by(early_promotion) %>%
  summarise(
    journeys = n(),
    minimum = min(propensity_score),
    p01 = quantile(propensity_score, 0.01),
    p05 = quantile(propensity_score, 0.05),
    median = median(propensity_score),
    p95 = quantile(propensity_score, 0.95),
    p99 = quantile(propensity_score, 0.99),
    maximum = max(propensity_score),
    .groups = "drop"
  )
propensity_summary
save_table(propensity_summary, "propensity_summary")

overlap_plot <- ggplot(analysis_data,
                       aes(propensity_score,
                           fill = factor(early_promotion,
                                         labels = c("No early promotion",
                                                    "Early promotion")))) +
  geom_histogram(position = "identity", alpha = 0.5, bins = 60) +
  labs(x = "Estimated propensity of early promotion", y = "Journeys",
       fill = NULL) +
  theme_minimal() +
  theme(legend.position = "bottom")

ggsave(file.path(output_dir, "propensity_overlap.png"),
       overlap_plot, width = 7, height = 3.5, dpi = 200)

# ---- 3. Weights ---------------------------------------------------------------------

analysis_data <- analysis_data %>%
  mutate(iptw = ifelse(early_promotion == 1,
                       1 / propensity_score,
                       1 / (1 - propensity_score)))

weight_summary <- analysis_data %>%
  group_by(early_promotion) %>%
  summarise(
    journeys = n(),
    minimum = min(iptw),
    p50 = median(iptw),
    p95 = quantile(iptw, 0.95),
    p99 = quantile(iptw, 0.99),
    p999 = quantile(iptw, 0.999),
    maximum = max(iptw),
    percent_over_10 = mean(iptw > 10) * 100,
    effective_sample_size = sum(iptw)^2 / sum(iptw^2),
    .groups = "drop"
  )
weight_summary
save_table(weight_summary, "iptw_weight_summary")

weight_cutoffs <- quantile(analysis_data$iptw, probs = c(0.01, 0.99))
weight_cutoffs

analysis_data <- analysis_data %>%
  mutate(iptw_truncated = pmin(pmax(iptw, weight_cutoffs[1]), weight_cutoffs[2]))

# ---- 4. Weighted marginal risks -----------------------------------------------------

run_iptw_model <- function(data, weight_variable, label) {
  # quasibinomial gives the same point estimates as binomial but avoids
  # warnings about non-integer weights
  model <- glm(
    shipped ~ early_promotion,
    family = quasibinomial(link = "logit"),
    weights = data[[weight_variable]],
    data = data
  )
  vc <- sandwich::vcovCL(model, cluster = data$customer_id, type = "HC1")

  bind_rows(
    standardize_logit(model, vc, label),
    promotion_odds_ratio(model, vc, label) %>%
      transmute(model, measure = "Odds ratio",
                estimate = odds_ratio, lower_95, upper_95)
  )
}

iptw_results <- bind_rows(
  run_iptw_model(analysis_data, "iptw", "IPTW: untruncated"),
  run_iptw_model(analysis_data, "iptw_truncated", "IPTW: truncated 1st/99th")
)
iptw_results
save_table(iptw_results, "iptw_results")

# ---- 5. Covariate balance -------------------------------------------------------------

balance_data <- analysis_data %>%
  mutate(prior_promotion = as.numeric(had_prior_promotion),
         prior_shipment = as.numeric(had_prior_shipment))

month_indicators <- model.matrix(~ start_month - 1, data = balance_data)
balance_data <- bind_cols(balance_data, as.data.frame(month_indicators))

balance_variables <- c("prior_promotion", "prior_shipment",
                       colnames(month_indicators))

balance_results <- data.frame(
  variable = balance_variables,
  smd_before = sapply(balance_variables,
                      function(v) calculate_smd(balance_data, v)),
  smd_after = sapply(balance_variables,
                     function(v) calculate_smd(balance_data, v, "iptw"))
) %>%
  mutate(abs_before = abs(smd_before), abs_after = abs(smd_after))

balance_results
summarise(balance_results,
          max_abs_smd_before = max(abs_before, na.rm = TRUE),
          max_abs_smd_after = max(abs_after, na.rm = TRUE))

save_table(balance_results, "iptw_balance")
