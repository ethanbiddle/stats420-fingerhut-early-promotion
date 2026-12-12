-- Eligibility counts by journey start month (selection check).
WITH journey_summary AS (
    SELECT
        account_id,
        customer_id,
        MIN(event_timestamp) AS journey_start,
        MIN(
            CASE
                WHEN event_name = 'order_shipped'
                THEN event_timestamp
            END
        ) AS first_shipment
    FROM events
    GROUP BY account_id, customer_id
),
cutoff AS (
    SELECT MAX(event_timestamp) AS cutoff_timestamp
    FROM events
),
classified AS (
    SELECT
        j.account_id,
        j.customer_id,
        j.journey_start,
        j.first_shipment,
        CASE
            WHEN j.journey_start + INTERVAL '61 days'
                 <= c.cutoff_timestamp
            THEN 1 ELSE 0
        END AS enough_followup,
        CASE
            WHEN j.first_shipment IS NULL
              OR j.first_shipment >=
                 j.journey_start + INTERVAL '24 hours'
            THEN 1 ELSE 0
        END AS no_shipment_in_first_24h
    FROM journey_summary j
    CROSS JOIN cutoff c
)
SELECT
    strftime(journey_start, '%Y-%m') AS start_month,
    COUNT(*) AS total_journeys,
    SUM(
        CASE
            WHEN enough_followup = 1
             AND no_shipment_in_first_24h = 1
            THEN 1 ELSE 0
        END
    ) AS eligible_journeys,
    SUM(
        CASE WHEN enough_followup = 0
             THEN 1 ELSE 0 END
    ) AS insufficient_followup,
    SUM(
        CASE WHEN enough_followup = 1
              AND no_shipment_in_first_24h = 0
             THEN 1 ELSE 0 END
    ) AS early_shipment_exclusions
FROM classified
GROUP BY start_month
ORDER BY start_month
