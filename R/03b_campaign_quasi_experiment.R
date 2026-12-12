# =============================================================================
# 03b_campaign_quasi_experiment.R
# Follow-up on the blanket-promotion campaign days found by fill_brackets.R.
#
# Part A. Coverage among OPEN journeys on each campaign day.
#   Open = journey started before the day, no shipment before the day, and at
#   least one non-promotion event in the 60 days before the day.
#
# Part B. Quasi-experiment around each campaign.
#   Let T = median promotion time on the campaign day. A journey that starts
#   in [T - 24h, T) receives the campaign promotion inside its first 24 hours
#   (early promotion). A journey that starts in [T - 48h, T - 24h) receives
#   the same campaign promotion, at the same calendar time, but 24-48 hours
#   after it started (not early). Which group a journey falls in depends only
#   on when it happened to start, not on anything Fingerhut knew about the
#   customer. Comparing their shipment rates estimates the effect of early vs
#   slightly later promotion with much less room for targeting confounding.
#
# Results are printed and saved to output/tables/campaign_*.csv.
# =============================================================================

source(file.path(if (basename(getwd()) == "R") ".." else ".", "R", "00_config.R"))

q <- function(sql) tryCatch(dbGetQuery(con, sql),
                            error = function(e) paste("QUERY FAILED:", conditionMessage(e)))
out <- list()

# All times are handled as seconds since 1970 (UTC) to avoid time-zone issues.
dbExecute(con, "
CREATE OR REPLACE VIEW ev AS
SELECT account_id, customer_id, event_name, epoch(event_timestamp) AS t
FROM events")

# ---- Campaign days: >= 97% of active journeys promoted and >= 100k promoted ----
dbExecute(con, "
CREATE OR REPLACE TEMP TABLE campaign_days AS
WITH d AS (
  SELECT CAST(floor(t / 86400) AS BIGINT) AS day_num, account_id, customer_id,
         MAX(CASE WHEN event_name = 'promotion_created' THEN 1 ELSE 0 END) AS promoted
  FROM ev GROUP BY 1, 2, 3),
c AS (
  SELECT day_num, COUNT(*) AS active_journeys, SUM(promoted) AS promoted
  FROM d GROUP BY day_num)
SELECT c.*, 100.0 * promoted / active_journeys AS pct_promoted_active
FROM c
WHERE promoted >= 100000 AND 100.0 * promoted / active_journeys >= 97")

# Median promotion time and spread on each campaign day
dbExecute(con, "
CREATE OR REPLACE TEMP TABLE campaign_times AS
SELECT c.day_num,
       MEDIAN(e.t) AS t_campaign,
       QUANTILE_CONT(e.t, 0.05) AS t_p05,
       QUANTILE_CONT(e.t, 0.95) AS t_p95
FROM campaign_days c
JOIN ev e
  ON e.event_name = 'promotion_created'
 AND CAST(floor(e.t / 86400) AS BIGINT) = c.day_num
GROUP BY c.day_num")

out$campaign_days <- q("
SELECT c.day_num, active_journeys, promoted,
       ROUND(pct_promoted_active, 2) AS pct_promoted_active,
       ROUND((t_campaign - c.day_num * 86400) / 3600, 2) AS median_hour_utc,
       ROUND((t_p95 - t_p05) / 3600, 2) AS hours_p05_to_p95
FROM campaign_days c JOIN campaign_times USING (day_num)
ORDER BY day_num")

# ---- Part A: coverage among open journeys ---------------------------------------
out$open_journey_coverage <- q("
WITH js AS (
  SELECT account_id, customer_id,
         MIN(t) AS t_start,
         MIN(CASE WHEN event_name = 'order_shipped' THEN t END) AS t_ship
  FROM ev GROUP BY 1, 2),
open_j AS (
  SELECT DISTINCT c.day_num, e.account_id, e.customer_id
  FROM campaign_days c
  JOIN ev e
    ON e.event_name <> 'promotion_created'
   AND e.t >= c.day_num * 86400 - 60 * 86400
   AND e.t <  c.day_num * 86400
  JOIN js
    ON js.account_id = e.account_id AND js.customer_id = e.customer_id
  WHERE js.t_ship IS NULL OR js.t_ship >= c.day_num * 86400),
promo AS (
  SELECT DISTINCT CAST(floor(t / 86400) AS BIGINT) AS day_num, account_id, customer_id
  FROM ev WHERE event_name = 'promotion_created')
SELECT o.day_num,
       COUNT(*) AS open_journeys,
       COUNT(p.account_id) AS open_and_promoted,
       ROUND(100.0 * COUNT(p.account_id) / COUNT(*), 2) AS pct_open_promoted
FROM open_j o
LEFT JOIN promo p USING (day_num, account_id, customer_id)
GROUP BY o.day_num ORDER BY o.day_num")

# ---- Part B: journeys starting around each campaign --------------------------------
dbExecute(con, "
CREATE OR REPLACE TEMP TABLE around AS
WITH cutoff AS (SELECT MAX(t) AS c FROM ev),
js AS (
  SELECT account_id, customer_id, MIN(t) AS t_start,
         MIN(CASE WHEN event_name = 'promotion_created' THEN t END) AS t_promo,
         MIN(CASE WHEN event_name = 'order_shipped' THEN t END) AS t_ship
  FROM ev GROUP BY 1, 2),
el AS (
  SELECT js.*, ct.day_num AS campaign_day,
         (js.t_start - ct.t_campaign) / 3600 AS start_rel_hours
  FROM js CROSS JOIN cutoff
  JOIN campaign_times ct
    ON js.t_start >= ct.t_campaign - 96 * 3600
   AND js.t_start <  ct.t_campaign + 24 * 3600
  WHERE js.t_start + 61 * 86400 <= cutoff.c
    AND (js.t_ship IS NULL OR js.t_ship >= js.t_start + 86400))
SELECT *,
  CASE WHEN t_promo < t_start + 86400 THEN 1 ELSE 0 END AS early_promotion,
  CASE WHEN t_ship >= t_start + 86400 AND t_ship < t_start + 61 * 86400
       THEN 1 ELSE 0 END AS shipped,
  CASE
    WHEN start_rel_hours >= -24 AND start_rel_hours < 0  THEN 'A: start 0-24h before campaign'
    WHEN start_rel_hours >= -48 AND start_rel_hours < -24 THEN 'B: start 24-48h before campaign'
    ELSE NULL
  END AS design_group
FROM el")

# Early-promotion and shipment rates by 6-hour start bin, pooled over campaigns
out$by_start_bin <- q("
SELECT CAST(floor(start_rel_hours / 6) * 6 AS INTEGER) AS start_bin_hours,
       COUNT(*) AS journeys,
       ROUND(100.0 * AVG(early_promotion), 2) AS pct_early_promoted,
       ROUND(100.0 * AVG(shipped), 2) AS pct_shipped
FROM around GROUP BY 1 ORDER BY 1")

# Main contrast, pooled and by campaign
out$design_contrast_pooled <- q("
SELECT design_group, COUNT(*) AS journeys,
       SUM(early_promotion) AS early_promoted,
       ROUND(100.0 * AVG(early_promotion), 2) AS pct_early_promoted,
       SUM(shipped) AS shipped,
       ROUND(100.0 * AVG(shipped), 3) AS pct_shipped
FROM around WHERE design_group IS NOT NULL
GROUP BY 1 ORDER BY 1")

out$design_contrast_by_campaign <- q("
SELECT campaign_day, design_group, COUNT(*) AS journeys,
       ROUND(100.0 * AVG(early_promotion), 2) AS pct_early_promoted,
       ROUND(100.0 * AVG(shipped), 3) AS pct_shipped
FROM around WHERE design_group IS NOT NULL
GROUP BY 1, 2 ORDER BY 1, 2")

# Risk difference A - B with a 95% CI (journeys treated as independent;
# customer clustering is negligible within a 48-hour window)
dc <- out$design_contrast_pooled
if (is.data.frame(dc) && nrow(dc) == 2) {
  pA <- dc$shipped[1] / dc$journeys[1]; pB <- dc$shipped[2] / dc$journeys[2]
  se <- sqrt(pA * (1 - pA) / dc$journeys[1] + pB * (1 - pB) / dc$journeys[2])
  se_log_rr <- sqrt((1 - pA) / dc$shipped[1] + (1 - pB) / dc$shipped[2])
  out$design_estimate <- round(c(
    risk_A = 100 * pA, risk_B = 100 * pB,
    rd_pp = 100 * (pA - pB),
    rd_lo = 100 * (pA - pB - 1.96 * se), rd_hi = 100 * (pA - pB + 1.96 * se),
    rr = pA / pB,
    rr_lo = exp(log(pA / pB) - 1.96 * se_log_rr),
    rr_hi = exp(log(pA / pB) + 1.96 * se_log_rr)), 3)
}

# First-event mix in the two groups (are they comparable?)
out$design_first_event <- q("
WITH fe AS (
  SELECT a.design_group, e.event_name,
         ROW_NUMBER() OVER (PARTITION BY a.account_id, a.customer_id
                            ORDER BY e.event_name) AS rn
  FROM around a JOIN ev e
    ON e.account_id = a.account_id AND e.customer_id = a.customer_id
   AND e.t = a.t_start
  WHERE a.design_group IS NOT NULL)
SELECT design_group, event_name, COUNT(*) AS journeys
FROM fe WHERE rn = 1
GROUP BY 1, 2 HAVING COUNT(*) >= 50 ORDER BY 1, 3 DESC")

for (n in names(out)) {
  if (is.data.frame(out[[n]])) save_table(out[[n]], paste0("campaign_", n))
}
if (!is.null(out$design_estimate)) {
  save_table(as.data.frame(as.list(out$design_estimate)), "campaign_design_estimate")
}

options(width = 120, scipen = 6)
for (n in names(out)) { cat("\n##", n, "\n"); print(out[[n]]) }
