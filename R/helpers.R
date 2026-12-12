# =============================================================================
# helpers.R
# Small reusable functions used across the modelling scripts.
# =============================================================================

# Write a summary table (aggregate results only, never journey-level data)
save_table <- function(df, name) {
  out <- file.path(table_dir, paste0(name, ".csv"))
  utils::write.csv(df, out, row.names = FALSE)
  invisible(out)
}

# -----------------------------------------------------------------------------
# Early-promotion odds ratio with customer-clustered 95% CI
# -----------------------------------------------------------------------------
promotion_odds_ratio <- function(model, clustered_vcov, label,
                                 treatment = "early_promotion") {
  beta <- coef(model)[treatment]
  se <- sqrt(clustered_vcov[treatment, treatment])

  data.frame(
    model = label,
    log_odds = unname(beta),
    robust_se = se,
    odds_ratio = unname(exp(beta)),
    lower_95 = unname(exp(beta - 1.96 * se)),
    upper_95 = unname(exp(beta + 1.96 * se)),
    p_value = unname(2 * pnorm(abs(beta / se), lower.tail = FALSE))
  )
}

# -----------------------------------------------------------------------------
# Marginal standardization (g-computation) for a logistic outcome model.
#
# Sets the treatment to 0 and then 1 for every journey, averages the predicted
# probabilities, and returns standardized risks, the risk difference and the
# risk ratio. Standard errors use the delta method with the supplied
# (customer-clustered) covariance matrix, holding the covariate distribution
# fixed at the observed sample.
# -----------------------------------------------------------------------------
standardize_logit <- function(model, clustered_vcov, label,
                              treatment = "early_promotion") {
  X <- model.matrix(model)
  b <- coef(model)

  # Drop any aliased (NA) coefficients so matrix algebra lines up
  keep <- !is.na(b)
  X <- X[, keep, drop = FALSE]
  b <- b[keep]
  V <- clustered_vcov[names(b), names(b), drop = FALSE]

  X0 <- X
  X1 <- X
  X0[, treatment] <- 0
  X1[, treatment] <- 1

  p0 <- plogis(drop(X0 %*% b))
  p1 <- plogis(drop(X1 %*% b))

  risk0 <- mean(p0)
  risk1 <- mean(p1)

  # Gradients of the averaged predictions with respect to beta
  g0 <- colMeans(X0 * (p0 * (1 - p0)))
  g1 <- colMeans(X1 * (p1 * (1 - p1)))

  se0 <- sqrt(drop(t(g0) %*% V %*% g0))
  se1 <- sqrt(drop(t(g1) %*% V %*% g1))

  rd <- risk1 - risk0
  g_rd <- g1 - g0
  se_rd <- sqrt(drop(t(g_rd) %*% V %*% g_rd))

  rr <- risk1 / risk0
  g_log_rr <- g1 / risk1 - g0 / risk0
  se_log_rr <- sqrt(drop(t(g_log_rr) %*% V %*% g_log_rr))

  data.frame(
    model = label,
    measure = c("Risk: no early promotion", "Risk: early promotion",
                "Risk difference", "Risk ratio"),
    estimate = c(risk0, risk1, rd, rr),
    lower_95 = c(risk0 - 1.96 * se0, risk1 - 1.96 * se1,
                 rd - 1.96 * se_rd, exp(log(rr) - 1.96 * se_log_rr)),
    upper_95 = c(risk0 + 1.96 * se0, risk1 + 1.96 * se1,
                 rd + 1.96 * se_rd, exp(log(rr) + 1.96 * se_log_rr))
  )
}

# Fit a logistic model and return model, clustered vcov, OR and standardized
# risks in one list.
fit_adjusted_model <- function(formula, data, label) {
  model <- glm(formula, data = data, family = binomial(link = "logit"))
  vc <- sandwich::vcovCL(model, cluster = data$customer_id, type = "HC1")
  list(
    model = model,
    vcov = vc,
    coefficients = lmtest::coeftest(model, vcov. = vc),
    odds_ratio = promotion_odds_ratio(model, vc, label),
    standardized = standardize_logit(model, vc, label)
  )
}

# -----------------------------------------------------------------------------
# Standardized mean difference for a binary covariate (optionally weighted)
# -----------------------------------------------------------------------------
calculate_smd <- function(data, variable, weight_variable = NULL,
                          treatment = "early_promotion") {
  x <- data[[variable]]
  a <- data[[treatment]]
  w <- if (is.null(weight_variable)) rep(1, nrow(data)) else data[[weight_variable]]

  p0 <- weighted.mean(x[a == 0], w[a == 0])
  p1 <- weighted.mean(x[a == 1], w[a == 1])
  denominator <- sqrt((p0 * (1 - p0) + p1 * (1 - p1)) / 2)

  if (denominator == 0) return(NA_real_)
  (p1 - p0) / denominator
}

# -----------------------------------------------------------------------------
# E-value for a risk ratio (VanderWeele & Ding, 2017).
# For RR < 1 the reciprocal is used. For a confidence limit, pass the limit
# closest to the null; if the interval crosses 1 the E-value is 1.
# -----------------------------------------------------------------------------
evalue_rr <- function(rr) {
  rr <- ifelse(rr < 1, 1 / rr, rr)
  rr + sqrt(rr * (rr - 1))
}
