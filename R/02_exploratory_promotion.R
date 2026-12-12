# =============================================================================
# 02_exploratory_promotion.R
# Exploratory queries used while designing the study. These are kept for
# transparency; the final estimates come from scripts 04-09.
#
# Contents, in order:
#   1. Promotion and shipment counts per journey, and their ordering
#   2. Time from journey start to first promotion / first shipment
#   3. Successful / unsuccessful / ongoing classification (60-day rule)
#   4. Repeated promotion records at identical timestamps
#   5. A first 7-day landmark design (later replaced by the 24-hour landmark
#      because most early promotions occur within the first day)
#   6. Distribution of time-to-first-promotion within the first 7 days
#   7. The 24-hour landmark design: shipment rates, first events, time to
#      shipment, and later promotion (crossover) in the comparison group
#   8. Prior customer history by treatment group
#   9. Pre-promotion behaviour within the first 24 hours
# =============================================================================

source(file.path(if (basename(getwd()) == "R") ".." else ".", "R", "00_config.R"))



dbGetQuery(con, "
  WITH journey_summary AS (
    SELECT
      account_id,
      customer_id,
      COUNT(*) AS event_count,
      MIN(event_timestamp) AS journey_start,
      MAX(event_timestamp) AS journey_end,

      SUM(CASE WHEN event_name = 'promotion_created'
        THEN 1 ELSE 0 END) AS promotion_count,

      MIN(CASE WHEN event_name = 'promotion_created'
        THEN event_timestamp END) AS first_promotion,

      SUM(CASE WHEN event_name = 'order_shipped'
        THEN 1 ELSE 0 END) AS shipment_count,

      MIN(CASE WHEN event_name = 'order_shipped'
        THEN event_timestamp END) AS first_shipment

    FROM events
    GROUP BY account_id, customer_id
  )
  SELECT
    COUNT(*) AS total_journeys,

    SUM(CASE WHEN promotion_count > 0
      THEN 1 ELSE 0 END) AS journeys_with_promotion,

    SUM(CASE WHEN promotion_count = 0
      THEN 1 ELSE 0 END) AS journeys_without_promotion,

    SUM(CASE WHEN promotion_count > 1
      THEN 1 ELSE 0 END) AS journeys_with_multiple_promotions,

    SUM(CASE WHEN shipment_count > 0
      THEN 1 ELSE 0 END) AS journeys_with_shipment,

    SUM(CASE WHEN shipment_count = 0
      THEN 1 ELSE 0 END) AS journeys_without_shipment,

    SUM(CASE WHEN promotion_count > 0
      AND shipment_count > 0
      THEN 1 ELSE 0 END) AS promoted_and_shipped,

    SUM(CASE WHEN promotion_count > 0
      AND shipment_count > 0
      AND first_promotion < first_shipment
      THEN 1 ELSE 0 END) AS promotion_before_shipment,

    SUM(CASE WHEN promotion_count > 0
      AND shipment_count > 0
      AND first_promotion > first_shipment
      THEN 1 ELSE 0 END) AS promotion_after_shipment

  FROM journey_summary
")
dbGetQuery(con, "
  WITH journey_summary AS (
    SELECT
      account_id,
      customer_id,

      MIN(event_timestamp) AS journey_start,

      MIN(CASE WHEN event_name = 'promotion_created'
        THEN event_timestamp END) AS first_promotion,

      MIN(CASE WHEN event_name = 'order_shipped'
        THEN event_timestamp END) AS first_shipment

    FROM events
    GROUP BY account_id, customer_id
  )
  SELECT
    COUNT(*) AS promoted_journeys,

    AVG(DATE_DIFF(
      'day', journey_start, first_promotion
    )) AS avg_days_to_promotion,

    MEDIAN(DATE_DIFF(
      'day', journey_start, first_promotion
    )) AS median_days_to_promotion,

    AVG(DATE_DIFF(
      'day', first_promotion, first_shipment
    )) FILTER (
      WHERE first_shipment > first_promotion
    ) AS avg_days_promotion_to_shipment

  FROM journey_summary
  WHERE first_promotion IS NOT NULL
")
dbGetQuery(con, "
  SELECT
    account_id,
    customer_id,
    journey_steps_until_end,
    event_name,
    event_timestamp
  FROM events
  WHERE (account_id, customer_id) IN (
    SELECT account_id, customer_id
    FROM events
    WHERE event_name = 'promotion_created'
    LIMIT 5
  )
  ORDER BY account_id, customer_id, journey_steps_until_end
")


dbGetQuery(con, "
  WITH data_cutoff AS (
    SELECT MAX(event_timestamp) AS cutoff_date
    FROM events
  ),
  journey_summary AS (
    SELECT
      account_id,
      customer_id,
      MAX(event_timestamp) AS journey_end,
      SUM(CASE WHEN event_name = 'order_shipped'
        THEN 1 ELSE 0 END) AS shipment_count
    FROM events
    GROUP BY account_id, customer_id
  ),
  classified AS (
    SELECT
      j.*,
      DATE_DIFF(
        'day', j.journey_end, d.cutoff_date
      ) AS days_since_last_event
    FROM journey_summary j
    CROSS JOIN data_cutoff d
  )
  SELECT
    COUNT(*) AS total_journeys,

    SUM(CASE WHEN shipment_count > 0
      THEN 1 ELSE 0 END) AS successful_journeys,

    SUM(CASE WHEN shipment_count = 0
      AND days_since_last_event >= 60
      THEN 1 ELSE 0 END) AS unsuccessful_journeys,

    SUM(CASE WHEN shipment_count = 0
      AND days_since_last_event < 60
      THEN 1 ELSE 0 END) AS ongoing_journeys,

    MAX(days_since_last_event) AS max_days_since_last_event,
    MIN(days_since_last_event) AS min_days_since_last_event

  FROM classified
")

dbGetQuery(con, "
  WITH promotion_events AS (
    SELECT
      account_id,
      customer_id,
      event_timestamp,
      COUNT(*) AS events_at_timestamp
    FROM events
    WHERE event_name = 'promotion_created'
    GROUP BY
      account_id,
      customer_id,
      event_timestamp
  ),
  journey_promotions AS (
    SELECT
      account_id,
      customer_id,
      SUM(events_at_timestamp) AS total_promotion_events,
      COUNT(*) AS distinct_promotion_timestamps,
      MAX(events_at_timestamp) AS max_events_at_one_timestamp
    FROM promotion_events
    GROUP BY account_id, customer_id
  )
  SELECT
    COUNT(*) AS promoted_journeys,

    SUM(total_promotion_events) AS total_promotion_event_records,

    SUM(CASE WHEN distinct_promotion_timestamps > 1
      THEN 1 ELSE 0 END) AS journeys_with_multiple_promotion_times,

    SUM(CASE WHEN max_events_at_one_timestamp > 1
      THEN 1 ELSE 0 END) AS journeys_with_same_time_repetitions,

    MAX(max_events_at_one_timestamp) AS maximum_events_at_one_timestamp,

    AVG(distinct_promotion_timestamps) AS avg_distinct_promotion_times

  FROM journey_promotions
")


dbGetQuery(con, "
  WITH data_cutoff AS (
    SELECT MAX(event_timestamp) AS cutoff_date
    FROM events
  ),

  journey_summary AS (
    SELECT
      account_id,
      customer_id,
      MIN(event_timestamp) AS journey_start,
      MAX(event_timestamp) AS journey_end,

      SUM(CASE WHEN event_name = 'order_shipped'
        THEN 1 ELSE 0 END) AS shipment_count,

      SUM(CASE WHEN event_name = 'promotion_created'
        THEN 1 ELSE 0 END) AS promotion_count,

      MIN(CASE WHEN event_name = 'promotion_created'
        THEN event_timestamp END) AS first_promotion

    FROM events
    GROUP BY account_id, customer_id
  ),

  classified AS (
    SELECT
      j.*,

      CASE
        WHEN shipment_count > 0 THEN 'Successful'
        WHEN journey_end <= d.cutoff_date - INTERVAL '60 days'
          THEN 'Unsuccessful'
        ELSE 'Ongoing'
      END AS outcome,

      CASE
        WHEN promotion_count > 0 THEN 'Promoted'
        ELSE 'Not promoted'
      END AS promotion_status

    FROM journey_summary j
    CROSS JOIN data_cutoff d
  )

  SELECT
    promotion_status,
    outcome,
    COUNT(*) AS journeys,
    ROUND(
      100.0 * COUNT(*) /
      SUM(COUNT(*)) OVER (PARTITION BY promotion_status),
      2
    ) AS percentage_within_promotion_group

  FROM classified
  GROUP BY promotion_status, outcome
  ORDER BY promotion_status, outcome
")


dbGetQuery(con, "
  WITH data_cutoff AS (
    SELECT MAX(event_timestamp) AS cutoff_date
    FROM events
  ),

  journey_summary AS (
    SELECT
      account_id,
      customer_id,
      MIN(event_timestamp) AS journey_start,
      MAX(event_timestamp) AS journey_end,

      MIN(CASE WHEN event_name = 'promotion_created'
        THEN event_timestamp END) AS first_promotion,

      MIN(CASE WHEN event_name = 'order_shipped'
        THEN event_timestamp END) AS first_shipment

    FROM events
    GROUP BY account_id, customer_id
  ),

  classified AS (
    SELECT
      j.*,

      CASE
        WHEN first_shipment IS NOT NULL THEN 'Successful'
        WHEN journey_end <= d.cutoff_date - INTERVAL '60 days'
          THEN 'Unsuccessful'
        ELSE 'Ongoing'
      END AS outcome,

      DATE_DIFF(
        'day', journey_start, first_promotion
      ) AS days_to_first_promotion,

      DATE_DIFF(
        'day', journey_start, first_shipment
      ) AS days_to_first_shipment

    FROM journey_summary j
    CROSS JOIN data_cutoff d
    WHERE first_promotion IS NOT NULL
  )

  SELECT
    outcome,
    COUNT(*) AS promoted_journeys,
    ROUND(AVG(days_to_first_promotion), 2) AS avg_days_to_promotion,
    MEDIAN(days_to_first_promotion) AS median_days_to_promotion,
    ROUND(AVG(days_to_first_shipment), 2) AS avg_days_to_shipment,
    MEDIAN(days_to_first_shipment) AS median_days_to_shipment

  FROM classified
  GROUP BY outcome
  ORDER BY outcome
")


dbGetQuery(con, "
  WITH first_promotions AS (
    SELECT
      account_id,
      customer_id,
      MIN(event_timestamp) AS first_promotion
    FROM events
    WHERE event_name = 'promotion_created'
    GROUP BY account_id, customer_id
  ),

  prior_events AS (
    SELECT DISTINCT
      e.account_id,
      e.customer_id,
      e.event_name
    FROM events e
    INNER JOIN first_promotions p
      ON e.account_id = p.account_id
      AND e.customer_id = p.customer_id
    WHERE e.event_timestamp < p.first_promotion
  )

  SELECT
    event_name,
    COUNT(*) AS journeys_with_prior_event,
    ROUND(
      100.0 * COUNT(*) /
      (SELECT COUNT(*) FROM first_promotions),
      2
    ) AS percentage_of_promoted_journeys
  FROM prior_events
  GROUP BY event_name
  ORDER BY journeys_with_prior_event DESC
")


dbGetQuery(con, "
  WITH first_promotions AS (
    SELECT
      account_id,
      customer_id,
      MIN(event_timestamp) AS first_promotion
    FROM events
    WHERE event_name = 'promotion_created'
    GROUP BY account_id, customer_id
  ),

  journey_status AS (
    SELECT
      j.account_id,
      j.customer_id,
      CASE
        WHEN p.first_promotion IS NOT NULL THEN 'Promoted'
        ELSE 'Not promoted'
      END AS promotion_status,
      p.first_promotion
    FROM (
      SELECT DISTINCT account_id, customer_id
      FROM events
    ) j
    LEFT JOIN first_promotions p
      ON j.account_id = p.account_id
      AND j.customer_id = p.customer_id
  ),

  group_sizes AS (
    SELECT
      promotion_status,
      COUNT(*) AS total_journeys
    FROM journey_status
    GROUP BY promotion_status
  ),

  prior_behavior AS (
    SELECT DISTINCT
      s.account_id,
      s.customer_id,
      s.promotion_status,
      e.event_name
    FROM journey_status s
    JOIN events e
      ON s.account_id = e.account_id
      AND s.customer_id = e.customer_id
    WHERE
      (s.promotion_status = 'Promoted'
        AND e.event_timestamp < s.first_promotion)
      OR s.promotion_status = 'Not promoted'
  )

  SELECT
    p.promotion_status,
    p.event_name,
    COUNT(*) AS journeys_with_event,
    ROUND(
      100.0 * COUNT(*) / g.total_journeys,
      2
    ) AS percentage_of_group
  FROM prior_behavior p
  JOIN group_sizes g
    ON p.promotion_status = g.promotion_status
  GROUP BY
    p.promotion_status,
    p.event_name,
    g.total_journeys
  ORDER BY
    p.event_name,
    p.promotion_status
")


dbGetQuery(con, "
  WITH data_cutoff AS (
    SELECT MAX(event_timestamp) AS cutoff_date
    FROM events
  ),

  journey_summary AS (
    SELECT
      account_id,
      customer_id,
      MIN(event_timestamp) AS journey_start,

      MIN(CASE WHEN event_name = 'promotion_created'
        THEN event_timestamp END) AS first_promotion,

      MIN(CASE WHEN event_name = 'order_shipped'
        THEN event_timestamp END) AS first_shipment

    FROM events
    GROUP BY account_id, customer_id
  ),

  eligible AS (
    SELECT
      j.*,
      j.journey_start + INTERVAL '7 days' AS landmark_date,
      j.journey_start + INTERVAL '67 days' AS followup_end

    FROM journey_summary j
    CROSS JOIN data_cutoff d

    WHERE j.journey_start + INTERVAL '67 days' <= d.cutoff_date
      AND (
        j.first_shipment IS NULL
        OR j.first_shipment >= j.journey_start + INTERVAL '7 days'
      )
  )

  SELECT
    COUNT(*) AS eligible_journeys,

    SUM(CASE
      WHEN first_promotion < landmark_date
      THEN 1 ELSE 0
    END) AS promoted_within_first_7_days,

    SUM(CASE
      WHEN first_promotion IS NULL
        OR first_promotion >= landmark_date
      THEN 1 ELSE 0
    END) AS not_promoted_within_first_7_days,

    SUM(CASE
      WHEN first_shipment >= landmark_date
        AND first_shipment <= followup_end
      THEN 1 ELSE 0
    END) AS shipped_during_followup

  FROM eligible
")

dbGetQuery(con, "
  WITH data_cutoff AS (
    SELECT MAX(event_timestamp) AS cutoff_date
    FROM events
  ),

  journey_summary AS (
    SELECT
      account_id,
      customer_id,
      MIN(event_timestamp) AS journey_start,

      MIN(CASE WHEN event_name = 'promotion_created'
        THEN event_timestamp END) AS first_promotion,

      MIN(CASE WHEN event_name = 'order_shipped'
        THEN event_timestamp END) AS first_shipment

    FROM events
    GROUP BY account_id, customer_id
  ),

  eligible AS (
    SELECT
      j.*,
      j.journey_start + INTERVAL '7 days' AS landmark_date,
      j.journey_start + INTERVAL '67 days' AS followup_end

    FROM journey_summary j
    CROSS JOIN data_cutoff d

    WHERE j.journey_start + INTERVAL '67 days' <= d.cutoff_date
      AND (
        j.first_shipment IS NULL
        OR j.first_shipment >= j.journey_start + INTERVAL '7 days'
      )
  ),

  treatment_outcomes AS (
    SELECT
      CASE
        WHEN first_promotion < landmark_date THEN 'Promoted'
        ELSE 'Not promoted'
      END AS treatment_group,

      CASE
        WHEN first_shipment >= landmark_date
          AND first_shipment < followup_end
        THEN 1
        ELSE 0
      END AS shipped

    FROM eligible
  )

  SELECT
    treatment_group,
    COUNT(*) AS total_journeys,
    SUM(shipped) AS shipped_journeys,
    COUNT(*) - SUM(shipped) AS not_shipped_journeys,
    ROUND(100.0 * AVG(shipped), 2) AS shipment_rate
  FROM treatment_outcomes
  GROUP BY treatment_group
  ORDER BY treatment_group
")


dbGetQuery(con, "
  WITH data_cutoff AS (
    SELECT MAX(event_timestamp) AS cutoff_date
    FROM events
  ),

  journey_summary AS (
    SELECT
      account_id,
      customer_id,
      MIN(event_timestamp) AS journey_start,

      MIN(CASE WHEN event_name = 'promotion_created'
        THEN event_timestamp END) AS first_promotion,

      MIN(CASE WHEN event_name = 'order_shipped'
        THEN event_timestamp END) AS first_shipment

    FROM events
    GROUP BY account_id, customer_id
  ),

  first_events AS (
    SELECT
      account_id,
      customer_id,
      event_name AS first_event
    FROM events
    WHERE journey_steps_until_end = 1
  ),

  eligible AS (
    SELECT
      j.account_id,
      j.customer_id,
      f.first_event,

      CASE
        WHEN j.first_promotion < j.journey_start + INTERVAL '7 days'
          THEN 'Promoted'
        ELSE 'Not promoted'
      END AS treatment_group

    FROM journey_summary j

    JOIN first_events f
      ON j.account_id = f.account_id
      AND j.customer_id = f.customer_id

    CROSS JOIN data_cutoff d

    WHERE j.journey_start + INTERVAL '67 days' <= d.cutoff_date
      AND (
        j.first_shipment IS NULL
        OR j.first_shipment >= j.journey_start + INTERVAL '7 days'
      )
  ),

  group_sizes AS (
    SELECT
      treatment_group,
      COUNT(*) AS total_journeys
    FROM eligible
    GROUP BY treatment_group
  )

  SELECT
    e.treatment_group,
    e.first_event,
    COUNT(*) AS journeys,
    ROUND(
      100.0 * COUNT(*) / g.total_journeys,
      2
    ) AS percentage_of_group

  FROM eligible e

  JOIN group_sizes g
    ON e.treatment_group = g.treatment_group

  GROUP BY
    e.treatment_group,
    e.first_event,
    g.total_journeys

  ORDER BY
    e.first_event,
    e.treatment_group
")

dbGetQuery(con, "
  WITH data_cutoff AS (
    SELECT MAX(event_timestamp) AS cutoff_date
    FROM events
  ),

  journey_summary AS (
    SELECT
      account_id,
      customer_id,
      MIN(event_timestamp) AS journey_start,

      MIN(CASE WHEN event_name = 'promotion_created'
        THEN event_timestamp END) AS first_promotion,

      MIN(CASE WHEN event_name = 'order_shipped'
        THEN event_timestamp END) AS first_shipment

    FROM events
    GROUP BY account_id, customer_id
  ),

  eligible AS (
    SELECT
      j.*,

      CASE
        WHEN first_promotion < journey_start + INTERVAL '7 days'
          THEN 1
        ELSE 0
      END AS promoted

    FROM journey_summary j
    CROSS JOIN data_cutoff d

    WHERE journey_start + INTERVAL '67 days' <= d.cutoff_date
      AND (
        first_shipment IS NULL
        OR first_shipment >= journey_start + INTERVAL '7 days'
      )
  ),

  customer_history AS (
    SELECT
      *,

      COUNT(*) OVER (
        PARTITION BY customer_id
        ORDER BY journey_start, account_id
        ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING
      ) AS previous_journeys

    FROM eligible
  ),

  categorized AS (
    SELECT
      CASE
        WHEN previous_journeys = 0 THEN 'First observed journey'
        WHEN previous_journeys = 1 THEN '1 previous journey'
        WHEN previous_journeys BETWEEN 2 AND 3 THEN '2-3 previous journeys'
        ELSE '4+ previous journeys'
      END AS customer_history,

      CASE
        WHEN promoted = 1 THEN 'Promoted'
        ELSE 'Not promoted'
      END AS treatment_group

    FROM customer_history
  ),

  counts AS (
    SELECT
      customer_history,
      treatment_group,
      COUNT(*) AS journeys
    FROM categorized
    GROUP BY customer_history, treatment_group
  )

  SELECT
    customer_history,
    treatment_group,
    journeys,

    ROUND(
      100.0 * journeys /
      SUM(journeys) OVER (PARTITION BY treatment_group),
      2
    ) AS percentage

  FROM counts
  ORDER BY
    CASE customer_history
      WHEN 'First observed journey' THEN 1
      WHEN '1 previous journey' THEN 2
      WHEN '2-3 previous journeys' THEN 3
      ELSE 4
    END,
    treatment_group
")

dbGetQuery(con, "
  WITH data_cutoff AS (
    SELECT MAX(event_timestamp) AS cutoff_date
    FROM events
  ),

  journey_summary AS (
    SELECT
      account_id,
      customer_id,
      MIN(event_timestamp) AS journey_start,

      MIN(CASE WHEN event_name = 'promotion_created'
        THEN event_timestamp END) AS first_promotion,

      MIN(CASE WHEN event_name = 'order_shipped'
        THEN event_timestamp END) AS first_shipment

    FROM events
    GROUP BY account_id, customer_id
  ),

  customer_history AS (
    SELECT
      current.account_id,
      current.customer_id,
      current.journey_start,
      current.first_promotion,
      current.first_shipment,

      MAX(
        CASE
          WHEN previous.first_shipment IS NOT NULL
            AND previous.first_shipment < current.journey_start
          THEN 1
          ELSE 0
        END
      ) AS previously_shipped

    FROM journey_summary current

    LEFT JOIN journey_summary previous
      ON current.customer_id = previous.customer_id
      AND previous.journey_start < current.journey_start
      AND previous.account_id <> current.account_id

    GROUP BY
      current.account_id,
      current.customer_id,
      current.journey_start,
      current.first_promotion,
      current.first_shipment
  ),

  eligible AS (
    SELECT
      h.*,

      CASE
        WHEN first_promotion < journey_start + INTERVAL '7 days'
          THEN 'Promoted'
        ELSE 'Not promoted'
      END AS treatment_group

    FROM customer_history h
    CROSS JOIN data_cutoff d

    WHERE journey_start + INTERVAL '67 days' <= d.cutoff_date
      AND (
        first_shipment IS NULL
        OR first_shipment >= journey_start + INTERVAL '7 days'
      )
  )

  SELECT
    treatment_group,

    CASE
      WHEN previously_shipped = 1
        THEN 'Previously shipped'
      ELSE 'No previous shipment'
    END AS customer_purchase_history,

    COUNT(*) AS journeys,

    ROUND(
      100.0 * COUNT(*) /
      SUM(COUNT(*)) OVER (PARTITION BY treatment_group),
      2
    ) AS percentage

  FROM eligible

  GROUP BY treatment_group, customer_purchase_history

  ORDER BY customer_purchase_history, treatment_group
")

dbGetQuery(con, "

WITH data_cutoff AS (
    SELECT MAX(event_timestamp) AS cutoff_date
    FROM events
),

journey_summary AS (
    SELECT
        account_id,
        customer_id,
        MIN(event_timestamp) AS journey_start,

        MIN(CASE
            WHEN event_name = 'promotion_created'
            THEN event_timestamp
        END) AS first_promotion,

        MIN(CASE
            WHEN event_name = 'order_shipped'
            THEN event_timestamp
        END) AS first_shipment

    FROM events
    GROUP BY account_id, customer_id
),

eligible AS (
    SELECT
        j.*,

        CASE
            WHEN first_promotion < journey_start + INTERVAL '7 days'
            THEN 'Promoted'
            ELSE 'Not promoted'
        END AS treatment_group

    FROM journey_summary j
    CROSS JOIN data_cutoff d

    WHERE journey_start + INTERVAL '67 days' <= d.cutoff_date
      AND (
          first_shipment IS NULL
          OR first_shipment >= journey_start + INTERVAL '7 days'
      )
),

behavior AS (
    SELECT
        e.account_id,
        e.customer_id,
        e.treatment_group,

        ev.event_name,

        COUNT(*) AS event_count

    FROM eligible e

    JOIN events ev
      ON ev.account_id = e.account_id
     AND ev.customer_id = e.customer_id

    WHERE ev.event_timestamp >= e.journey_start
      AND ev.event_timestamp < e.journey_start + INTERVAL '7 days'

      AND (
          e.first_promotion IS NULL
          OR ev.event_timestamp < e.first_promotion
      )

      AND ev.event_name <> 'promotion_created'

    GROUP BY
        e.account_id,
        e.customer_id,
        e.treatment_group,
        ev.event_name
),

journey_behavior AS (
    SELECT
        e.treatment_group,
        e.account_id,
        e.customer_id,
        b.event_name,

        CASE
            WHEN b.event_name IS NOT NULL THEN 1
            ELSE 0
        END AS had_event

    FROM eligible e

    LEFT JOIN behavior b
      ON e.account_id = b.account_id
     AND e.customer_id = b.customer_id
)

SELECT
    treatment_group,
    event_name,
    COUNT(*) AS journeys_with_event,

    ROUND(
        100.0 * COUNT(*) /
        (SELECT COUNT(*) FROM eligible e2
         WHERE e2.treatment_group = journey_behavior.treatment_group),
        2
    ) AS percentage

FROM journey_behavior

WHERE had_event = 1

GROUP BY treatment_group, event_name

ORDER BY event_name, treatment_group

")


dbGetQuery(con, "

WITH journey_summary AS (
    SELECT
        account_id,
        customer_id,
        MIN(event_timestamp) AS journey_start,

        MIN(CASE
            WHEN event_name = 'promotion_created'
            THEN event_timestamp
        END) AS first_promotion

    FROM events
    GROUP BY account_id, customer_id
),

eligible AS (
    SELECT
        j.*,

        DATE_DIFF(
            'hour',
            journey_start,
            first_promotion
        ) AS hours_to_promotion

    FROM journey_summary j

    CROSS JOIN (
        SELECT MAX(event_timestamp) AS cutoff_date
        FROM events
    ) d

    WHERE journey_start + INTERVAL '67 days' <= d.cutoff_date
      AND first_promotion < journey_start + INTERVAL '7 days'
)

SELECT
    CASE
        WHEN hours_to_promotion < 1 THEN 'Within 1 hour'
        WHEN hours_to_promotion < 24 THEN '1–23 hours'
        WHEN hours_to_promotion < 48 THEN '1–2 days'
        WHEN hours_to_promotion < 72 THEN '2–3 days'
        WHEN hours_to_promotion < 96 THEN '3–4 days'
        WHEN hours_to_promotion < 120 THEN '4–5 days'
        WHEN hours_to_promotion < 144 THEN '5–6 days'
        ELSE '6–7 days'
    END AS promotion_timing,

    COUNT(*) AS journeys,

    ROUND(
        100.0 * COUNT(*) / SUM(COUNT(*)) OVER (),
        2
    ) AS percentage

FROM eligible

GROUP BY promotion_timing

ORDER BY
    CASE promotion_timing
        WHEN 'Within 1 hour' THEN 1
        WHEN '1–23 hours' THEN 2
        WHEN '1–2 days' THEN 3
        WHEN '2–3 days' THEN 4
        WHEN '3–4 days' THEN 5
        WHEN '4–5 days' THEN 6
        WHEN '5–6 days' THEN 7
        ELSE 8
    END

")


dbGetQuery(con, "

WITH data_cutoff AS (
    SELECT MAX(event_timestamp) AS cutoff_date
    FROM events
),

journey_summary AS (
    SELECT
        account_id,
        customer_id,
        MIN(event_timestamp) AS journey_start,

        MIN(CASE
            WHEN event_name = 'promotion_created'
            THEN event_timestamp
        END) AS first_promotion,

        MIN(CASE
            WHEN event_name = 'order_shipped'
            THEN event_timestamp
        END) AS first_shipment

    FROM events
    GROUP BY account_id, customer_id
),

eligible AS (
    SELECT
        j.*,

        CASE
            WHEN first_promotion < journey_start + INTERVAL '24 hours'
            THEN 'Promoted'
            ELSE 'Not promoted'
        END AS treatment_group

    FROM journey_summary j
    CROSS JOIN data_cutoff d

    WHERE journey_start + INTERVAL '61 days' <= d.cutoff_date

      AND (
          first_shipment IS NULL
          OR first_shipment >= journey_start + INTERVAL '24 hours'
      )
),

outcomes AS (
    SELECT
        *,
        CASE
            WHEN first_shipment >= journey_start + INTERVAL '24 hours'
             AND first_shipment < journey_start + INTERVAL '61 days'
            THEN 1
            ELSE 0
        END AS shipped_during_followup

    FROM eligible
)

SELECT
    treatment_group,
    COUNT(*) AS total_journeys,

    SUM(shipped_during_followup) AS shipped_journeys,

    COUNT(*) - SUM(shipped_during_followup) AS not_shipped_journeys,

    ROUND(
        100.0 * SUM(shipped_during_followup) / COUNT(*),
        2
    ) AS shipment_rate

FROM outcomes

GROUP BY treatment_group

ORDER BY treatment_group

")

dbGetQuery(con, "

WITH data_cutoff AS (
    SELECT MAX(event_timestamp) AS cutoff_date
    FROM events
),

journey_summary AS (
    SELECT
        account_id,
        customer_id,
        MIN(event_timestamp) AS journey_start,

        MIN(CASE
            WHEN event_name = 'promotion_created'
            THEN event_timestamp
        END) AS first_promotion,

        MIN(CASE
            WHEN event_name = 'order_shipped'
            THEN event_timestamp
        END) AS first_shipment

    FROM events
    GROUP BY account_id, customer_id
),

eligible AS (
    SELECT
        j.*,

        CASE
            WHEN first_promotion < journey_start + INTERVAL '24 hours'
            THEN 'Promoted'
            ELSE 'Not promoted'
        END AS treatment_group

    FROM journey_summary j
    CROSS JOIN data_cutoff d

    WHERE journey_start + INTERVAL '61 days' <= d.cutoff_date

      AND (
          first_shipment IS NULL
          OR first_shipment >= journey_start + INTERVAL '24 hours'
      )
),

first_events AS (
    SELECT
        e.account_id,
        e.customer_id,
        e.treatment_group,
        ev.event_name AS first_event

    FROM eligible e

    JOIN events ev
      ON ev.account_id = e.account_id
     AND ev.customer_id = e.customer_id
     AND ev.event_timestamp = e.journey_start

    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY e.account_id, e.customer_id
        ORDER BY ev.journey_steps_until_end, ev.event_name
    ) = 1
)

SELECT
    treatment_group,
    first_event,
    COUNT(*) AS journeys,

    ROUND(
        100.0 * COUNT(*) /
        SUM(COUNT(*)) OVER (PARTITION BY treatment_group),
        2
    ) AS percentage

FROM first_events

GROUP BY treatment_group, first_event

ORDER BY first_event, treatment_group

")
dbGetQuery(con, "

WITH data_cutoff AS (
    SELECT MAX(event_timestamp) AS cutoff_date
    FROM events
),

journey_summary AS (
    SELECT
        account_id,
        customer_id,
        MIN(event_timestamp) AS journey_start,

        MIN(CASE
            WHEN event_name = 'promotion_created'
            THEN event_timestamp
        END) AS first_promotion,

        MIN(CASE
            WHEN event_name = 'order_shipped'
            THEN event_timestamp
        END) AS first_shipment

    FROM events
    GROUP BY account_id, customer_id
),

eligible AS (
    SELECT
        j.*,

        CASE
            WHEN first_promotion < journey_start + INTERVAL '24 hours'
            THEN 'Promoted'
            ELSE 'Not promoted'
        END AS treatment_group

    FROM journey_summary j
    CROSS JOIN data_cutoff d

    WHERE journey_start + INTERVAL '61 days' <= d.cutoff_date

      AND (
          first_shipment IS NULL
          OR first_shipment >= journey_start + INTERVAL '24 hours'
      )
),

shipped AS (
    SELECT
        treatment_group,

        DATE_DIFF(
            'day',
            journey_start + INTERVAL '24 hours',
            first_shipment
        ) AS days_to_shipment

    FROM eligible

    WHERE first_shipment >= journey_start + INTERVAL '24 hours'
      AND first_shipment < journey_start + INTERVAL '61 days'
)

SELECT
    treatment_group,
    COUNT(*) AS shipped_journeys,

    ROUND(AVG(days_to_shipment), 2) AS average_days_to_shipment,

    MEDIAN(days_to_shipment) AS median_days_to_shipment,

    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE days_to_shipment <= 7
        ) / COUNT(*),
        2
    ) AS shipped_within_7_days_percentage,

    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE days_to_shipment <= 30
        ) / COUNT(*),
        2
    ) AS shipped_within_30_days_percentage

FROM shipped

GROUP BY treatment_group

ORDER BY treatment_group

")

dbGetQuery(con, "

WITH data_cutoff AS (
    SELECT MAX(event_timestamp) AS cutoff_date
    FROM events
),

journey_summary AS (
    SELECT
        account_id,
        customer_id,
        MIN(event_timestamp) AS journey_start,

        MIN(CASE
            WHEN event_name = 'promotion_created'
            THEN event_timestamp
        END) AS first_promotion,

        MIN(CASE
            WHEN event_name = 'order_shipped'
            THEN event_timestamp
        END) AS first_shipment

    FROM events
    GROUP BY account_id, customer_id
),

eligible AS (
    SELECT
        j.*,

        CASE
            WHEN first_promotion < journey_start + INTERVAL '24 hours'
            THEN 'Promoted'
            ELSE 'Not promoted'
        END AS treatment_group

    FROM journey_summary j
    CROSS JOIN data_cutoff d

    WHERE journey_start + INTERVAL '61 days' <= d.cutoff_date

      AND (
          first_shipment IS NULL
          OR first_shipment >= journey_start + INTERVAL '24 hours'
      )
),

crossover AS (
    SELECT
        *,

        CASE
            WHEN first_promotion >= journey_start + INTERVAL '24 hours'
             AND first_promotion < journey_start + INTERVAL '61 days'
            THEN 1
            ELSE 0
        END AS promoted_later

    FROM eligible
)

SELECT
    treatment_group,

    COUNT(*) AS total_journeys,

    SUM(promoted_later) AS journeys_promoted_later,

    COUNT(*) - SUM(promoted_later) AS journeys_not_promoted_later,

    ROUND(
        100.0 * SUM(promoted_later) / COUNT(*),
        2
    ) AS later_promotion_percentage

FROM crossover

GROUP BY treatment_group

ORDER BY treatment_group

")
dbGetQuery(con, "

WITH data_cutoff AS (
    SELECT MAX(event_timestamp) AS cutoff_date
    FROM events
),

journey_summary AS (
    SELECT
        account_id,
        customer_id,
        MIN(event_timestamp) AS journey_start,

        MIN(CASE
            WHEN event_name = 'promotion_created'
            THEN event_timestamp
        END) AS first_promotion,

        MIN(CASE
            WHEN event_name = 'order_shipped'
            THEN event_timestamp
        END) AS first_shipment

    FROM events
    GROUP BY account_id, customer_id
),

eligible AS (
    SELECT
        j.*,

        CASE
            WHEN first_promotion < journey_start + INTERVAL '24 hours'
            THEN 'Promoted'
            ELSE 'Not promoted'
        END AS treatment_group

    FROM journey_summary j
    CROSS JOIN data_cutoff d

    WHERE journey_start + INTERVAL '61 days' <= d.cutoff_date

      AND (
          first_shipment IS NULL
          OR first_shipment >= journey_start + INTERVAL '24 hours'
      )
),

crossover AS (
    SELECT
        *,

        CASE
            WHEN first_promotion >= journey_start + INTERVAL '24 hours'
             AND first_promotion < journey_start + INTERVAL '61 days'
             AND (
                 first_shipment IS NULL
                 OR first_promotion < first_shipment
             )
            THEN 1
            ELSE 0
        END AS promoted_before_shipment,

        CASE
            WHEN first_promotion >= journey_start + INTERVAL '24 hours'
             AND first_promotion < journey_start + INTERVAL '61 days'
             AND first_shipment IS NOT NULL
             AND first_promotion >= first_shipment
            THEN 1
            ELSE 0
        END AS promoted_after_shipment

    FROM eligible
)

SELECT
    treatment_group,
    COUNT(*) AS total_journeys,

    SUM(promoted_before_shipment) AS promoted_before_shipment,

    SUM(promoted_after_shipment) AS promoted_after_shipment,

    COUNT(*) -
      SUM(promoted_before_shipment) -
      SUM(promoted_after_shipment) AS no_later_promotion,

    ROUND(
        100.0 * SUM(promoted_before_shipment) / COUNT(*),
        2
    ) AS promoted_before_shipment_percentage,

    ROUND(
        100.0 * SUM(promoted_after_shipment) / COUNT(*),
        2
    ) AS promoted_after_shipment_percentage

FROM crossover

GROUP BY treatment_group

ORDER BY treatment_group

")


dbGetQuery(con, "DESCRIBE events")
dbGetQuery(con, "
    SELECT
        ed_id,
        event_name,
        COUNT(*) AS event_records
    FROM events
    GROUP BY ed_id, event_name
    ORDER BY ed_id
")
dbGetQuery(con, "
    SELECT *
    FROM events
    ORDER BY event_timestamp
    LIMIT 15
")
dbGetQuery(con, "

WITH journey_summary AS (
    SELECT
        customer_id,
        account_id,
        MIN(event_timestamp) AS journey_start,
        MAX(event_timestamp) AS journey_end,

        MIN(CASE
            WHEN event_name = 'promotion_created'
            THEN event_timestamp
        END) AS first_promotion,

        MIN(CASE
            WHEN event_name = 'order_shipped'
            THEN event_timestamp
        END) AS first_shipment,

        MAX(CASE
            WHEN event_name = 'promotion_created'
            THEN 1 ELSE 0
        END) AS ever_promoted,

        MAX(CASE
            WHEN event_name = 'order_shipped'
            THEN 1 ELSE 0
        END) AS ever_shipped

    FROM events
    GROUP BY customer_id, account_id
),

data_cutoff AS (
    SELECT MAX(event_timestamp) AS cutoff_date
    FROM events
),

eligible AS (
    SELECT *
    FROM journey_summary
    CROSS JOIN data_cutoff

    WHERE journey_start + INTERVAL '61 days' <= cutoff_date

      AND (
          first_shipment IS NULL
          OR first_shipment >= journey_start + INTERVAL '24 hours'
      )
),

prior_history AS (
    SELECT
        current.customer_id,
        current.account_id,

        COUNT(previous.account_id) AS prior_journey_count,

        COALESCE(MAX(previous.ever_promoted), 0)
            AS prior_promotion,

        COALESCE(MAX(previous.ever_shipped), 0)
            AS prior_shipment

    FROM eligible current

    LEFT JOIN journey_summary previous
        ON current.customer_id = previous.customer_id
       AND previous.journey_end < current.journey_start

    GROUP BY
        current.customer_id,
        current.account_id
),

classified AS (
    SELECT
        e.customer_id,
        e.account_id,

        CASE
            WHEN e.first_promotion < e.journey_start
                + INTERVAL '24 hours'
            THEN 'Promoted'
            ELSE 'Not promoted'
        END AS treatment_group,

        p.prior_journey_count,
        p.prior_promotion,
        p.prior_shipment

    FROM eligible e

    JOIN prior_history p
      ON e.customer_id = p.customer_id
     AND e.account_id = p.account_id
)

SELECT
    treatment_group,
    COUNT(*) AS total_journeys,

    ROUND(AVG(prior_journey_count), 3)
        AS average_prior_journeys,

    SUM(CASE WHEN prior_journey_count = 0
        THEN 1 ELSE 0 END) AS no_prior_journey,

    SUM(prior_promotion) AS with_prior_promotion,

    ROUND(
        100.0 * SUM(prior_promotion) / COUNT(*), 2
    ) AS prior_promotion_percentage,

    SUM(prior_shipment) AS with_prior_shipment,

    ROUND(
        100.0 * SUM(prior_shipment) / COUNT(*), 2
    ) AS prior_shipment_percentage

FROM classified

GROUP BY treatment_group
ORDER BY treatment_group

")

dbGetQuery(con, "

WITH data_cutoff AS (
    SELECT MAX(event_timestamp) AS cutoff_date
    FROM events
),

journey_summary AS (
    SELECT
        customer_id,
        account_id,
        MIN(event_timestamp) AS journey_start,

        MIN(CASE
            WHEN event_name = 'promotion_created'
            THEN event_timestamp
        END) AS first_promotion,

        MIN(CASE
            WHEN event_name = 'order_shipped'
            THEN event_timestamp
        END) AS first_shipment

    FROM events
    GROUP BY customer_id, account_id
),

eligible AS (
    SELECT
        j.*,

        CASE
            WHEN first_promotion < journey_start
                + INTERVAL '24 hours'
            THEN 'Promoted'
            ELSE 'Not promoted'
        END AS treatment_group

    FROM journey_summary j
    CROSS JOIN data_cutoff d

    WHERE journey_start + INTERVAL '61 days' <= d.cutoff_date

      AND (
          first_shipment IS NULL
          OR first_shipment >= journey_start + INTERVAL '24 hours'
      )
),

baseline_events AS (
    SELECT
        e.customer_id,
        e.account_id,
        e.treatment_group,
        ev.event_name

    FROM eligible e

    JOIN events ev
      ON e.customer_id = ev.customer_id
     AND e.account_id = ev.account_id

    WHERE ev.event_timestamp >= e.journey_start

      AND ev.event_timestamp < e.journey_start
          + INTERVAL '24 hours'

      AND (
          e.treatment_group = 'Not promoted'
          OR ev.event_timestamp < e.first_promotion
      )

      AND ev.event_name <> 'promotion_created'
),

journey_behavior AS (
    SELECT
        customer_id,
        account_id,
        treatment_group,

        COUNT(*) AS total_prior_event_records,

        COUNT(DISTINCT event_name) AS distinct_prior_event_types

    FROM baseline_events

    GROUP BY customer_id, account_id, treatment_group
),

all_journeys AS (
    SELECT
        e.customer_id,
        e.account_id,
        e.treatment_group,

        COALESCE(b.total_prior_event_records, 0)
            AS total_prior_event_records,

        COALESCE(b.distinct_prior_event_types, 0)
            AS distinct_prior_event_types

    FROM eligible e

    LEFT JOIN journey_behavior b
      ON e.customer_id = b.customer_id
     AND e.account_id = b.account_id
)

SELECT
    treatment_group,
    COUNT(*) AS total_journeys,

    ROUND(AVG(total_prior_event_records), 2)
        AS average_prior_event_records,

    ROUND(AVG(distinct_prior_event_types), 2)
        AS average_distinct_event_types,

    SUM(CASE WHEN total_prior_event_records = 0
        THEN 1 ELSE 0 END) AS journeys_with_no_prior_events

FROM all_journeys

GROUP BY treatment_group
ORDER BY treatment_group

")

dbGetQuery(con, "

WITH data_cutoff AS (
    SELECT MAX(event_timestamp) AS cutoff_date
    FROM events
),

journey_summary AS (
    SELECT
        customer_id,
        account_id,
        MIN(event_timestamp) AS journey_start,

        MIN(CASE
            WHEN event_name = 'promotion_created'
            THEN event_timestamp
        END) AS first_promotion,

        MIN(CASE
            WHEN event_name = 'order_shipped'
            THEN event_timestamp
        END) AS first_shipment

    FROM events
    GROUP BY customer_id, account_id
),

eligible AS (
    SELECT
        j.*,

        CASE
            WHEN first_promotion < journey_start
                + INTERVAL '24 hours'
            THEN 'Promoted'
            ELSE 'Not promoted'
        END AS treatment_group

    FROM journey_summary j
    CROSS JOIN data_cutoff d

    WHERE journey_start + INTERVAL '61 days' <= d.cutoff_date

      AND (
          first_shipment IS NULL
          OR first_shipment >= journey_start + INTERVAL '24 hours'
      )
),

first_events AS (
    SELECT
        e.customer_id,
        e.account_id,
        e.treatment_group,
        ev.event_name AS first_event

    FROM eligible e

    JOIN events ev
      ON e.customer_id = ev.customer_id
     AND e.account_id = ev.account_id
     AND ev.event_timestamp = e.journey_start

    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY e.customer_id, e.account_id
        ORDER BY ev.journey_steps_until_end, ev.event_name
    ) = 1
)

SELECT
    treatment_group,
    first_event,
    COUNT(*) AS journeys,

    ROUND(
        100.0 * COUNT(*) /
        SUM(COUNT(*)) OVER (PARTITION BY treatment_group),
        2
    ) AS percentage

FROM first_events

GROUP BY treatment_group, first_event

ORDER BY treatment_group, journeys DESC

")

dbGetQuery(con, "

WITH data_cutoff AS (
    SELECT MAX(event_timestamp) AS cutoff_date
    FROM events
),

journey_summary AS (
    SELECT
        customer_id,
        account_id,
        MIN(event_timestamp) AS journey_start,

        MIN(CASE
            WHEN event_name = 'promotion_created'
            THEN event_timestamp
        END) AS first_promotion,

        MIN(CASE
            WHEN event_name = 'order_shipped'
            THEN event_timestamp
        END) AS first_shipment

    FROM events
    GROUP BY customer_id, account_id
),

eligible AS (
    SELECT
        j.*,

        CASE
            WHEN first_promotion < journey_start
                + INTERVAL '24 hours'
            THEN 'Promoted'
            ELSE 'Not promoted'
        END AS treatment_group

    FROM journey_summary j
    CROSS JOIN data_cutoff d

    WHERE journey_start + INTERVAL '61 days' <= d.cutoff_date

      AND (
          first_shipment IS NULL
          OR first_shipment >= journey_start + INTERVAL '24 hours'
      )
),

first_events AS (
    SELECT
        e.customer_id,
        e.account_id,
        e.treatment_group,
        ev.event_name AS first_event

    FROM eligible e

    JOIN events ev
      ON e.customer_id = ev.customer_id
     AND e.account_id = ev.account_id
     AND ev.event_timestamp = e.journey_start

    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY e.customer_id, e.account_id
        ORDER BY ev.journey_steps_until_end, ev.event_name
    ) = 1
)

SELECT
    treatment_group,

    COUNT(*) AS total_journeys,

    SUM(CASE
        WHEN first_event <> 'promotion_created'
        THEN 1 ELSE 0
    END) AS non_promotion_first_event,

    SUM(CASE
        WHEN first_event = 'promotion_created'
        THEN 1 ELSE 0
    END) AS promotion_first_event,

    ROUND(
        100.0 * SUM(CASE
            WHEN first_event <> 'promotion_created'
            THEN 1 ELSE 0
        END) / COUNT(*),
        2
    ) AS non_promotion_first_event_percentage

FROM first_events

GROUP BY treatment_group
ORDER BY treatment_group

")

