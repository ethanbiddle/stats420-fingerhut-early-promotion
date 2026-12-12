# =============================================================================
# 09_sensitivity_evalue.R
# Sensitivity to unmeasured confounding (U in the DAG) using E-values.
#
# The E-value is the minimum strength of association, on the risk-ratio scale,
# that an unmeasured confounder would need with BOTH early promotion and
# shipment (conditional on the measured covariates) to fully explain away the
# observed risk ratio. The E-value for the confidence limit closest to 1 is
# the strength needed to move the interval to include 1.
#
# As a benchmark, the script also reports how strongly the measured
# covariates are associated with treatment and outcome, adjusting for
# calendar month.
# =============================================================================

source(file.path(if (basename(getwd()) == "R") ".." else ".", "R", "00_config.R"))

analysis_data <- readRDS(file.path(output_dir, "analysis_data.rds"))

# ---- 1. E-values for each adjusted risk ratio ------------------------------------

rr_rows <- bind_rows(
  read.csv(file.path(table_dir, "primary_standardized.csv")),
  read.csv(file.path(table_dir, "supporting_standardized.csv")),
  read.csv(file.path(table_dir, "iptw_results.csv"))
) %>%
  filter(measure == "Risk ratio")

evalues <- rr_rows %>%
  transmute(
    model,
    risk_ratio = estimate,
    lower_95,
    evalue_point = evalue_rr(estimate),
    evalue_ci = ifelse(lower_95 > 1, evalue_rr(lower_95), 1)
  )

evalues
save_table(evalues, "evalues")

# ---- 2. Benchmark: measured covariates -------------------------------------------
# Month-standardized risk ratios of each prior-history indicator with
# (a) early promotion and (b) shipment. These show how strong the measured
# confounders are, for comparison with the E-value.

benchmark_rr <- function(covariate, outcome, extra = NULL) {
  rhs <- paste(c(covariate, extra, "start_month"), collapse = " + ")
  model <- glm(as.formula(paste(outcome, "~", rhs)),
               data = analysis_data, family = binomial())
  vc <- sandwich::vcovCL(model, cluster = analysis_data$customer_id,
                         type = "HC1")
  std <- standardize_logit(model, vc, covariate, treatment = covariate)
  rr <- std$estimate[std$measure == "Risk ratio"]
  data.frame(covariate = covariate, outcome = outcome,
             risk_ratio = rr, rr_as_risk_increase = ifelse(rr < 1, 1 / rr, rr))
}

benchmarks <- bind_rows(
  benchmark_rr("had_prior_promotion", "early_promotion"),
  benchmark_rr("had_prior_promotion", "shipped", "early_promotion"),
  benchmark_rr("had_prior_shipment", "early_promotion"),
  benchmark_rr("had_prior_shipment", "shipped", "early_promotion")
)

benchmarks
save_table(benchmarks, "evalue_benchmarks")
