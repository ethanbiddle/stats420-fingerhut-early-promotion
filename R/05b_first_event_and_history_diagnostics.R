# =============================================================================
# 05b_first_event_and_history_diagnostics.R
# Diagnostics for the first-event pathway and prior-history covariates:
#   - treatment overlap by first recorded event and by grouped pathway
#   - shipment rates by pathway and treatment
#   - pathway-standardized shipment rates (direct standardization)
#   - shipment rates by prior journey count and prior history indicators
#   - joint distribution of prior promotion / prior shipment by treatment
# =============================================================================

source(file.path(if (basename(getwd()) == "R") ".." else ".", "R", "00_config.R"))

overlap_query <- "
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
            WHEN first_promotion < journey_start + INTERVAL '24 hours'
                THEN 'Promoted'
            ELSE 'Not promoted'
        END AS treatment_group
    FROM journey_summary j
    CROSS JOIN data_cutoff d
    WHERE journey_start <= d.cutoff_date - INTERVAL '61 days'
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
        f.event_name AS first_event_name
    FROM eligible e
    JOIN events f
      ON f.account_id = e.account_id
     AND f.customer_id = e.customer_id
     AND f.event_timestamp = e.journey_start
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY e.account_id, e.customer_id
        ORDER BY f.journey_steps_until_end, f.event_name
    ) = 1
)
SELECT
    first_event_name,
    COUNT(*) FILTER (
        WHERE treatment_group = 'Not promoted'
    ) AS not_promoted_journeys,
    COUNT(*) FILTER (
        WHERE treatment_group = 'Promoted'
    ) AS promoted_journeys,
    COUNT(*) AS total_journeys,
    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE treatment_group = 'Not promoted'
        ) / COUNT(*), 2
    ) AS not_promoted_percentage,
    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE treatment_group = 'Promoted'
        ) / COUNT(*), 2
    ) AS promoted_percentage
FROM first_events
WHERE first_event_name <> 'promotion_created'
GROUP BY first_event_name
ORDER BY total_journeys DESC;
"

DBI::dbGetQuery(con, overlap_query)


pathway_query <- "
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
            WHEN first_promotion < journey_start + INTERVAL '24 hours'
                THEN 'Promoted'
            ELSE 'Not promoted'
        END AS treatment_group
    FROM journey_summary j
    CROSS JOIN data_cutoff d
    WHERE journey_start <= d.cutoff_date - INTERVAL '61 days'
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
        f.event_name AS first_event_name
    FROM eligible e
    JOIN events f
      ON f.account_id = e.account_id
     AND f.customer_id = e.customer_id
     AND f.event_timestamp = e.journey_start
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY e.account_id, e.customer_id
        ORDER BY f.journey_steps_until_end, f.event_name
    ) = 1
),
pathways AS (
    SELECT
        *,
        CASE
            WHEN first_event_name IN (
                'campaign_click',
                'campaignemail_clicked',
                'catalog_(mail)',
                'catalog_(email)_(experian)',
                'pre-application_(3rd_party_affiliates)'
            ) THEN 'Marketing_or_catalog'

            WHEN first_event_name LIKE 'application_%'
                THEN 'Application'

            WHEN first_event_name IN (
                'browse_products',
                'view_cart',
                'add_to_cart',
                'begin_checkout'
            ) THEN 'Browsing_and_checkout'

            WHEN first_event_name IN (
                'account_activitation',
                'place_downpayment',
                'place_order_web',
                'place_order_phone'
            ) THEN 'Account_or_order'

            ELSE 'Other'
        END AS first_event_pathway
    FROM first_events
    WHERE first_event_name <> 'promotion_created'
)
SELECT
    first_event_pathway,
    COUNT(*) FILTER (
        WHERE treatment_group = 'Not promoted'
    ) AS not_promoted_journeys,
    COUNT(*) FILTER (
        WHERE treatment_group = 'Promoted'
    ) AS promoted_journeys,
    COUNT(*) AS total_journeys,
    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE treatment_group = 'Promoted'
        ) / COUNT(*), 2
    ) AS promoted_percentage
FROM pathways
GROUP BY first_event_pathway
ORDER BY total_journeys DESC;
"

DBI::dbGetQuery(con, pathway_query)


pathway_outcome_query <- "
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
            WHEN first_promotion < journey_start + INTERVAL '24 hours'
                THEN 'Promoted'
            ELSE 'Not promoted'
        END AS treatment_group
    FROM journey_summary j
    CROSS JOIN data_cutoff d
    WHERE journey_start <= d.cutoff_date - INTERVAL '61 days'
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
        e.journey_start,
        e.first_shipment,
        f.event_name AS first_event_name
    FROM eligible e
    JOIN events f
      ON f.account_id = e.account_id
     AND f.customer_id = e.customer_id
     AND f.event_timestamp = e.journey_start
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY e.account_id, e.customer_id
        ORDER BY f.journey_steps_until_end, f.event_name
    ) = 1
),
pathways AS (
    SELECT
        *,
        CASE
            WHEN first_event_name IN (
                'campaign_click',
                'campaignemail_clicked',
                'catalog_(mail)',
                'catalog_(email)_(experian)',
                'pre-application_(3rd_party_affiliates)'
            ) THEN 'Marketing_or_catalog'

            WHEN first_event_name LIKE 'application_%'
                THEN 'Application'

            WHEN first_event_name IN (
                'browse_products',
                'view_cart',
                'add_to_cart',
                'begin_checkout'
            ) THEN 'Browsing_and_checkout'

            WHEN first_event_name IN (
                'account_activitation',
                'place_downpayment',
                'place_order_web',
                'place_order_phone'
            ) THEN 'Account_or_order'

            ELSE 'Other'
        END AS first_event_pathway
    FROM first_events
    WHERE first_event_name <> 'promotion_created'
)
SELECT
    first_event_pathway,
    treatment_group,
    COUNT(*) AS total_journeys,
    COUNT(*) FILTER (
        WHERE first_shipment >= journey_start + INTERVAL '24 hours'
          AND first_shipment < journey_start + INTERVAL '61 days'
    ) AS shipped_journeys,
    COUNT(*) FILTER (
        WHERE first_shipment IS NULL
           OR first_shipment >= journey_start + INTERVAL '61 days'
    ) AS not_shipped_journeys,
    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE first_shipment >= journey_start + INTERVAL '24 hours'
              AND first_shipment < journey_start + INTERVAL '61 days'
        ) / COUNT(*), 2
    ) AS shipment_rate
FROM pathways
GROUP BY first_event_pathway, treatment_group
ORDER BY first_event_pathway, treatment_group;
"

DBI::dbGetQuery(con, pathway_outcome_query)


standardization_query <- "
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
            WHEN first_promotion < journey_start + INTERVAL '24 hours'
                THEN 'Promoted'
            ELSE 'Not promoted'
        END AS treatment_group
    FROM journey_summary j
    CROSS JOIN data_cutoff d
    WHERE journey_start <= d.cutoff_date - INTERVAL '61 days'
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
        f.event_name AS first_event_name
    FROM eligible e
    JOIN events f
      ON f.account_id = e.account_id
     AND f.customer_id = e.customer_id
     AND f.event_timestamp = e.journey_start
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY e.account_id, e.customer_id
        ORDER BY f.journey_steps_until_end, f.event_name
    ) = 1
),
pathways AS (
    SELECT
        account_id,
        customer_id,
        treatment_group,
        CASE
            WHEN first_event_name IN (
                'campaign_click',
                'campaignemail_clicked',
                'catalog_(mail)',
                'catalog_(email)_(experian)',
                'pre-application_(3rd_party_affiliates)'
            ) THEN 'Marketing_or_catalog'
            WHEN first_event_name LIKE 'application_%'
                THEN 'Application'
            WHEN first_event_name IN (
                'browse_products',
                'view_cart',
                'add_to_cart',
                'begin_checkout'
            ) THEN 'Browsing_and_checkout'
            WHEN first_event_name IN (
                'account_activitation',
                'place_downpayment',
                'place_order_web',
                'place_order_phone'
            ) THEN 'Account_or_order'
            ELSE 'Other'
        END AS first_event_pathway
    FROM first_events
    WHERE first_event_name <> 'promotion_created'
),
pathway_rates AS (
    SELECT
        p.first_event_pathway,
        p.treatment_group,
        COUNT(*) AS total_journeys,
        COUNT(*) FILTER (
            WHERE e.first_shipment >= e.journey_start + INTERVAL '24 hours'
              AND e.first_shipment < e.journey_start + INTERVAL '61 days'
        ) AS shipped_journeys
    FROM pathways p
    JOIN eligible e
      USING (account_id, customer_id, treatment_group)
    GROUP BY p.first_event_pathway, p.treatment_group
),
pooled_weights AS (
    SELECT
        first_event_pathway,
        SUM(total_journeys) AS pathway_total,
        SUM(SUM(total_journeys)) OVER () AS cohort_total
    FROM pathway_rates
    GROUP BY first_event_pathway
),
standardized AS (
    SELECT
        r.treatment_group,
        SUM(
            (w.pathway_total * 1.0 / w.cohort_total)
            * (r.shipped_journeys * 1.0 / r.total_journeys)
        ) AS standardized_shipment_rate
    FROM pathway_rates r
    JOIN pooled_weights w
      USING (first_event_pathway)
    GROUP BY r.treatment_group
)
SELECT
    treatment_group,
    ROUND(100 * standardized_shipment_rate, 2)
        AS standardized_shipment_percentage
FROM standardized
ORDER BY treatment_group;
"

DBI::dbGetQuery(con, standardization_query)


prior_history_query <- "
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
    WHERE journey_start <= d.cutoff_date - INTERVAL '61 days'
      AND (
          first_shipment IS NULL
          OR first_shipment >= journey_start + INTERVAL '24 hours'
      )
),
prior_history AS (
    SELECT
        e.account_id,
        e.customer_id,
        e.treatment_group,
        COUNT(p.account_id) AS prior_journey_count,
        MAX(CASE WHEN p.first_promotion IS NOT NULL
                 THEN 1 ELSE 0 END) AS had_prior_promotion,
        MAX(CASE WHEN p.first_shipment IS NOT NULL
                 THEN 1 ELSE 0 END) AS had_prior_shipment
    FROM eligible e
    LEFT JOIN journey_summary p
      ON p.customer_id = e.customer_id
     AND p.journey_end < e.journey_start
    GROUP BY
        e.account_id,
        e.customer_id,
        e.treatment_group
),
outcomes AS (
    SELECT
        h.*,
        CASE
            WHEN e.first_shipment >= e.journey_start + INTERVAL '24 hours'
             AND e.first_shipment < e.journey_start + INTERVAL '61 days'
            THEN 1 ELSE 0
        END AS shipped
    FROM prior_history h
    JOIN eligible e
      USING (account_id, customer_id, treatment_group)
),
history_groups AS (
    SELECT
        *,
        CASE
            WHEN prior_journey_count = 0 THEN '0 prior journeys'
            WHEN prior_journey_count = 1 THEN '1 prior journey'
            ELSE '2+ prior journeys'
        END AS prior_journey_group
    FROM outcomes
)
SELECT
    treatment_group,
    prior_journey_group,
    COUNT(*) AS total_journeys,
    SUM(shipped) AS shipped_journeys,
    ROUND(100.0 * AVG(shipped), 2) AS shipment_rate,
    SUM(had_prior_promotion) AS journeys_with_prior_promotion,
    SUM(had_prior_shipment) AS journeys_with_prior_shipment
FROM history_groups
GROUP BY treatment_group, prior_journey_group
ORDER BY
    CASE WHEN treatment_group = 'Not promoted' THEN 1 ELSE 2 END,
    CASE prior_journey_group
        WHEN '0 prior journeys' THEN 1
        WHEN '1 prior journey' THEN 2
        ELSE 3
    END;
"

DBI::dbGetQuery(con, prior_history_query)


prior_indicators_query <- "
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
    WHERE journey_start <= d.cutoff_date - INTERVAL '61 days'
      AND (
          first_shipment IS NULL
          OR first_shipment >= journey_start + INTERVAL '24 hours'
      )
),
prior_history AS (
    SELECT
        e.account_id,
        e.customer_id,
        e.treatment_group,
        MAX(CASE WHEN p.first_promotion IS NOT NULL
                 THEN 1 ELSE 0 END) AS had_prior_promotion,
        MAX(CASE WHEN p.first_shipment IS NOT NULL
                 THEN 1 ELSE 0 END) AS had_prior_shipment
    FROM eligible e
    LEFT JOIN journey_summary p
      ON p.customer_id = e.customer_id
     AND p.journey_end < e.journey_start
    GROUP BY
        e.account_id,
        e.customer_id,
        e.treatment_group
),
outcomes AS (
    SELECT
        h.*,
        CASE
            WHEN e.first_shipment >= e.journey_start + INTERVAL '24 hours'
             AND e.first_shipment < e.journey_start + INTERVAL '61 days'
            THEN 1 ELSE 0
        END AS shipped
    FROM prior_history h
    JOIN eligible e
      USING (account_id, customer_id, treatment_group)
),
indicator_groups AS (
    SELECT
        treatment_group,
        'Prior promotion' AS history_type,
        had_prior_promotion AS history_present,
        shipped
    FROM outcomes

    UNION ALL

    SELECT
        treatment_group,
        'Prior shipment' AS history_type,
        had_prior_shipment AS history_present,
        shipped
    FROM outcomes
)
SELECT
    history_type,
    treatment_group,
    CASE
        WHEN history_present = 1 THEN 'Yes'
        ELSE 'No'
    END AS prior_history,
    COUNT(*) AS total_journeys,
    SUM(shipped) AS shipped_journeys,
    ROUND(100.0 * AVG(shipped), 2) AS shipment_rate
FROM indicator_groups
GROUP BY history_type, treatment_group, history_present
ORDER BY
    history_type,
    CASE WHEN treatment_group = 'Not promoted' THEN 1 ELSE 2 END,
    history_present;
"

DBI::dbGetQuery(con, prior_indicators_query)


history_overlap_query <- "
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
    WHERE journey_start <= d.cutoff_date - INTERVAL '61 days'
      AND (
          first_shipment IS NULL
          OR first_shipment >= journey_start + INTERVAL '24 hours'
      )
),
history AS (
    SELECT
        e.account_id,
        e.customer_id,
        e.treatment_group,
        MAX(CASE WHEN p.first_promotion IS NOT NULL
                 THEN 1 ELSE 0 END) AS had_prior_promotion,
        MAX(CASE WHEN p.first_shipment IS NOT NULL
                 THEN 1 ELSE 0 END) AS had_prior_shipment
    FROM eligible e
    LEFT JOIN journey_summary p
      ON p.customer_id = e.customer_id
     AND p.journey_end < e.journey_start
    GROUP BY
        e.account_id,
        e.customer_id,
        e.treatment_group
)
SELECT
    treatment_group,
    had_prior_promotion,
    had_prior_shipment,
    COUNT(*) AS total_journeys
FROM history
GROUP BY
    treatment_group,
    had_prior_promotion,
    had_prior_shipment
ORDER BY
    treatment_group,
    had_prior_promotion,
    had_prior_shipment;
"

DBI::dbGetQuery(con, history_overlap_query)
