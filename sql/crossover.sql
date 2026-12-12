-- Later (post-landmark) promotion among journeys, by treatment group,
-- split by whether it came before or after the first shipment.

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

