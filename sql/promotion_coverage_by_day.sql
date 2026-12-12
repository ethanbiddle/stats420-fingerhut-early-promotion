-- Check for interventional data: was there a day on which (nearly) every
-- active journey received a promotion?
--
-- For each calendar day (UTC): the number of journeys with any recorded
-- event, the number of those journeys with a promotion_created event, and
-- the share promoted. A blanket campaign would show up as a day (or run of
-- days) with a share close to 1 and a large number of promoted journeys.
WITH daily_events AS (
    SELECT
        -- UTC calendar day; epoch() works for TIMESTAMP and TIMESTAMPTZ
        CAST(floor(epoch(event_timestamp) / 86400) AS BIGINT) AS day_num,
        account_id,
        customer_id,
        MAX(CASE WHEN event_name = 'promotion_created'
                 THEN 1 ELSE 0 END) AS promoted_that_day,
        MAX(CASE WHEN event_name <> 'promotion_created'
                 THEN 1 ELSE 0 END) AS other_activity_that_day
    FROM events
    GROUP BY 1, 2, 3
)
SELECT
    day_num,
    COUNT(*) AS journeys_with_any_event,
    SUM(promoted_that_day) AS journeys_promoted,
    SUM(other_activity_that_day) AS journeys_with_non_promotion_event,
    ROUND(100.0 * SUM(promoted_that_day) / COUNT(*), 2)
        AS percent_of_active_journeys_promoted
FROM daily_events
GROUP BY day_num
ORDER BY day_num;
