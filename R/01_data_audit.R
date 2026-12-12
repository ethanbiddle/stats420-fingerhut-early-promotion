# =============================================================================
# 01_data_audit.R
# Structural checks on the raw event log, used to decide how to reconstruct
# journeys:
#   - row counts, distinct customers / accounts / event codes
#   - event-type frequencies
#   - customers with several accounts and accounts with several customers
#   - step numbering, step gaps and repeated step numbers
#   - chronological order of steps within account and account-customer pairs
#   - missing identifiers and timestamps
#
# Conclusion used in the report: journeys are reconstructed at the
# (account_id, customer_id) level.
# =============================================================================

source(file.path(if (basename(getwd()) == "R") ".." else ".", "R", "00_config.R"))

dbGetQuery(con, "DESCRIBE events")

dbGetQuery(con, "SELECT * FROM events LIMIT 10")

dbGetQuery(con, "SELECT COUNT(*) AS total_rows FROM events")

dbGetQuery(con, "
  SELECT
    COUNT(DISTINCT customer_id) AS unique_customers,
    COUNT(DISTINCT account_id) AS unique_accounts,
    COUNT(DISTINCT ed_id) AS unique_event_ids
  FROM events
")
dbGetQuery(con, "
  SELECT
    event_name,
    COUNT(*) AS event_count
  FROM events
  GROUP BY event_name
  ORDER BY event_count DESC
")
dbGetQuery(con, "
  SELECT COUNT(*) AS accounts_with_multiple_customers
  FROM (
    SELECT account_id
    FROM events
    GROUP BY account_id
    HAVING COUNT(DISTINCT customer_id) > 1
  )
")
dbGetQuery(con, "
  SELECT
    journey_steps_until_end,
    COUNT(*) AS event_count
  FROM events
  GROUP BY journey_steps_until_end
  ORDER BY journey_steps_until_end
  LIMIT 20
")

dbGetQuery(con, "
  SELECT
    COUNT(*) AS total_accounts,
    AVG(events_per_account) AS avg_events_per_account,
    MEDIAN(events_per_account) AS median_events_per_account,
    MAX(events_per_account) AS max_events_per_account
  FROM (
    SELECT
      account_id,
      COUNT(*) AS events_per_account
    FROM events
    GROUP BY account_id
  )
")
dbGetQuery(con, "
  SELECT
    COUNT(*) AS account_step_combinations,
    SUM(CASE WHEN n > 1 THEN 1 ELSE 0 END) AS duplicated_combinations
  FROM (
    SELECT
      account_id,
      journey_steps_until_end,
      COUNT(*) AS n
    FROM events
    GROUP BY account_id, journey_steps_until_end
  )
")
dbGetQuery(con, "
  SELECT
    COUNT(*) AS customers_with_multiple_accounts
  FROM (
    SELECT customer_id
    FROM events
    GROUP BY customer_id
    HAVING COUNT(DISTINCT account_id) > 1
  )
")


dbGetQuery(con, "
  SELECT
    account_id,
    COUNT(*) AS event_count,
    COUNT(DISTINCT event_name) AS distinct_event_types,
    MIN(event_timestamp) AS first_event,
    MAX(event_timestamp) AS last_event,
    COUNT(DISTINCT journey_steps_until_end) AS distinct_steps,
    MAX(journey_steps_until_end) AS max_step
  FROM events
  GROUP BY account_id
  ORDER BY event_count DESC
  LIMIT 10
")

dbGetQuery(con, "
  WITH ordered AS (
    SELECT
      account_id,
      journey_steps_until_end,
      event_timestamp,
      LAG(event_timestamp) OVER (
        PARTITION BY account_id
        ORDER BY journey_steps_until_end
      ) AS previous_timestamp
    FROM events
  )
  SELECT
    COUNT(*) AS events_with_previous_step,
    SUM(
      CASE
        WHEN event_timestamp < previous_timestamp THEN 1
        ELSE 0
      END
    ) AS chronological_violations
  FROM ordered
  WHERE previous_timestamp IS NOT NULL
")

dbGetQuery(con, "
  SELECT
    SUM(CASE WHEN customer_id IS NULL THEN 1 ELSE 0 END)
      AS missing_customer_ids,
    SUM(CASE WHEN account_id IS NULL THEN 1 ELSE 0 END)
      AS missing_account_ids,
    SUM(CASE WHEN event_timestamp IS NULL THEN 1 ELSE 0 END)
      AS missing_timestamps,
    SUM(CASE WHEN journey_steps_until_end IS NULL THEN 1 ELSE 0 END)
      AS missing_steps
  FROM events
")

dbGetQuery(con, "
  WITH step_times AS (
    SELECT
      account_id,
      journey_steps_until_end,
      MIN(event_timestamp) AS first_timestamp,
      MAX(event_timestamp) AS last_timestamp
    FROM events
    GROUP BY account_id, journey_steps_until_end
  ),
  ordered_steps AS (
    SELECT
      account_id,
      journey_steps_until_end,
      first_timestamp,
      LAG(last_timestamp) OVER (
        PARTITION BY account_id
        ORDER BY journey_steps_until_end
      ) AS previous_step_last_timestamp
    FROM step_times
  )
  SELECT
    COUNT(*) AS step_groups_with_previous,
    SUM(
      CASE
        WHEN first_timestamp < previous_step_last_timestamp
        THEN 1 ELSE 0
      END
    ) AS overlapping_or_reversed_steps
  FROM ordered_steps
  WHERE previous_step_last_timestamp IS NOT NULL
")


dbGetQuery(con, "
  WITH account_customers AS (
    SELECT
      account_id,
      COUNT(DISTINCT customer_id) AS customer_count
    FROM events
    GROUP BY account_id
  ),
  customer_accounts AS (
    SELECT
      customer_id,
      COUNT(DISTINCT account_id) AS account_count
    FROM events
    GROUP BY customer_id
  )
  SELECT
    (SELECT COUNT(*) FROM account_customers)
      AS total_accounts,
    (SELECT COUNT(*) FROM account_customers
      WHERE customer_count > 1)
      AS accounts_with_multiple_customers,
    (SELECT MAX(customer_count) FROM account_customers)
      AS max_customers_per_account,
    (SELECT COUNT(*) FROM customer_accounts
      WHERE account_count > 1)
      AS customers_with_multiple_accounts,
    (SELECT MAX(account_count) FROM customer_accounts)
      AS max_accounts_per_customer
")
dbGetQuery(con, "
  SELECT
    account_id,
    COUNT(*) AS event_count,
    COUNT(DISTINCT customer_id) AS customer_count,
    COUNT(DISTINCT event_name) AS distinct_event_types,
    MIN(event_timestamp) AS first_event,
    MAX(event_timestamp) AS last_event
  FROM events
  GROUP BY account_id
  HAVING COUNT(DISTINCT customer_id) > 1
  ORDER BY customer_count DESC, event_count DESC
  LIMIT 15
")
dbGetQuery(con, "
  WITH account_sizes AS (
    SELECT
      account_id,
      COUNT(*) AS event_count,
      COUNT(DISTINCT event_name) AS event_types,
      COUNT(DISTINCT journey_steps_until_end) AS distinct_steps,
      MIN(journey_steps_until_end) AS min_step,
      MAX(journey_steps_until_end) AS max_step,
      DATE_DIFF(
        'day',
        MIN(event_timestamp),
        MAX(event_timestamp)
      ) AS duration_days
    FROM events
    GROUP BY account_id
  )
  SELECT
    COUNT(*) AS total_accounts,
    AVG(event_count) AS avg_events,
    MEDIAN(event_count) AS median_events,
    QUANTILE_CONT(event_count, 0.90) AS p90_events,
    QUANTILE_CONT(event_count, 0.99) AS p99_events,
    MAX(event_count) AS max_events,
    AVG(duration_days) AS avg_duration_days,
    MEDIAN(duration_days) AS median_duration_days
  FROM account_sizes
")


dbGetQuery(con, "
  SELECT
    account_id,
    customer_id,
    COUNT(*) AS event_count,
    MIN(event_timestamp) AS first_event,
    MAX(event_timestamp) AS last_event,
    MIN(journey_steps_until_end) AS first_step,
    MAX(journey_steps_until_end) AS last_step
  FROM events
  WHERE account_id IN (
    SELECT account_id
    FROM events
    GROUP BY account_id
    HAVING COUNT(DISTINCT customer_id) > 1
  )
  GROUP BY account_id, customer_id
  ORDER BY account_id, first_event
  LIMIT 30
")

dbGetQuery(con, "
  SELECT
    customer_id,
    COUNT(DISTINCT account_id) AS account_count,
    COUNT(*) AS event_count,
    MIN(event_timestamp) AS first_event,
    MAX(event_timestamp) AS last_event
  FROM events
  WHERE customer_id IN (
    SELECT customer_id
    FROM events
    GROUP BY customer_id
    HAVING COUNT(DISTINCT account_id) > 1
  )
  GROUP BY customer_id
  ORDER BY account_count DESC, event_count DESC
  LIMIT 20
")

dbGetQuery(con, "
  WITH pair_stats AS (
    SELECT
      account_id,
      customer_id,
      COUNT(*) AS event_count,
      COUNT(DISTINCT journey_steps_until_end) AS distinct_steps,
      MIN(journey_steps_until_end) AS min_step,
      MAX(journey_steps_until_end) AS max_step
    FROM events
    GROUP BY account_id, customer_id
  )
  SELECT
    COUNT(*) AS total_account_customer_pairs,
    AVG(event_count) AS avg_events_per_pair,
    MEDIAN(event_count) AS median_events_per_pair,
    MAX(event_count) AS max_events_per_pair,
    SUM(CASE WHEN min_step <> 1 THEN 1 ELSE 0 END)
      AS pairs_not_starting_at_step_1,
    SUM(CASE WHEN event_count <> distinct_steps THEN 1 ELSE 0 END)
      AS pairs_with_repeated_step_numbers,
    SUM(CASE WHEN max_step <> distinct_steps THEN 1 ELSE 0 END)
      AS pairs_with_possible_step_gaps
  FROM pair_stats
")
dbGetQuery(con, "
  WITH step_times AS (
    SELECT
      account_id,
      customer_id,
      journey_steps_until_end,
      MIN(event_timestamp) AS first_timestamp,
      MAX(event_timestamp) AS last_timestamp
    FROM events
    GROUP BY
      account_id,
      customer_id,
      journey_steps_until_end
  ),
  ordered_steps AS (
    SELECT
      account_id,
      customer_id,
      journey_steps_until_end,
      first_timestamp,
      LAG(last_timestamp) OVER (
        PARTITION BY account_id, customer_id
        ORDER BY journey_steps_until_end
      ) AS previous_step_last_timestamp
    FROM step_times
  )
  SELECT
    COUNT(*) AS step_groups_with_previous,
    SUM(
      CASE
        WHEN first_timestamp < previous_step_last_timestamp
        THEN 1 ELSE 0
      END
    ) AS overlapping_or_reversed_steps
  FROM ordered_steps
  WHERE previous_step_last_timestamp IS NOT NULL
")
