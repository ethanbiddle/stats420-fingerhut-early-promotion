-- Analysis cohort: one row per eligible (account_id, customer_id) journey.
-- Eligibility: >= 61 days of follow-up before the data cutoff and no
-- shipment during the first 24 hours. Treatment, outcome, prior history,
-- first-event pathway and journey start month are derived here.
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
                THEN 1 ELSE 0
        END AS early_promotion,
        CASE
            WHEN first_shipment >= journey_start + INTERVAL '24 hours'
             AND first_shipment < journey_start + INTERVAL '61 days'
            THEN 1 ELSE 0
        END AS shipped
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
prior_history AS (
    SELECT
        e.account_id,
        e.customer_id,
        COUNT(p.account_id) AS prior_journey_count,
        MAX(CASE WHEN p.first_promotion IS NOT NULL
                 THEN 1 ELSE 0 END) AS had_prior_promotion,
        MAX(CASE WHEN p.first_shipment IS NOT NULL
                 THEN 1 ELSE 0 END) AS had_prior_shipment
    FROM eligible e
    LEFT JOIN journey_summary p
      ON p.customer_id = e.customer_id
     AND p.journey_end < e.journey_start
    GROUP BY e.account_id, e.customer_id
)
SELECT
    e.account_id,
    e.customer_id,
    e.early_promotion,
    e.shipped,
    h.prior_journey_count,
    CASE WHEN h.prior_journey_count > 0
         THEN 1 ELSE 0 END AS had_prior_journey,
    h.had_prior_promotion,
    h.had_prior_shipment,
    f.first_event_name,
    CASE
        WHEN f.first_event_name IN (
            'campaign_click',
            'campaignemail_clicked',
            'catalog_(mail)',
            'catalog_(email)_(experian)',
            'pre-application_(3rd_party_affiliates)'
        ) THEN 'Marketing_or_catalog'
        WHEN f.first_event_name LIKE 'application_%'
            THEN 'Application'
        WHEN f.first_event_name IN (
            'browse_products',
            'view_cart',
            'add_to_cart',
            'begin_checkout'
        ) THEN 'Browsing_and_checkout'
        WHEN f.first_event_name IN (
            'account_activitation',
            'place_downpayment',
            'place_order_web',
            'place_order_phone'
        ) THEN 'Account_or_order'
        WHEN f.first_event_name = 'promotion_created'
            THEN 'Promotion_first'
        ELSE 'Other'
    END AS first_event_pathway,
    strftime(e.journey_start, '%Y-%m') AS start_month
FROM eligible e
JOIN prior_history h
  USING (account_id, customer_id)
JOIN first_events f
  USING (account_id, customer_id);
