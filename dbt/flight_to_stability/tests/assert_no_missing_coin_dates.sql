-- Lists every (coin_id, missing_date) with no row in stg_daily_coin_data_dedup.
-- Expected range per coin: from its own first date to yesterday (UTC).
-- Yesterday is the latest complete day: a run on day D returns the 00:00 UTC points up to D-1,
-- so gaps in the middle and a coin that stopped updating before yesterday are both reported.
-- Coins come from the coin_list seed, so a coin with no rows at all is reported as missing yesterday.

{{ config(store_failures=true) }}

WITH coin_first_dates AS (
    SELECT
        coin_list.coin_id,
        MIN(daily_data.price_date) AS first_date
    FROM {{ ref('coin_list') }} AS coin_list
    LEFT JOIN {{ ref('stg_daily_coin_data_dedup') }} AS daily_data
        ON coin_list.coin_id = daily_data.coin_id
    GROUP BY coin_list.coin_id
),

expected_dates AS (
    -- CURRENT_DATE('UTC') keeps "yesterday" on the same UTC calendar as price_date
    SELECT
        coin_first_dates.coin_id,
        expected_date
    FROM coin_first_dates
    CROSS JOIN UNNEST(
        GENERATE_DATE_ARRAY(
            COALESCE(coin_first_dates.first_date, DATE_SUB(CURRENT_DATE('UTC'), INTERVAL 1 DAY)),
            DATE_SUB(CURRENT_DATE('UTC'), INTERVAL 1 DAY)
        )
    ) AS expected_date
)

SELECT
    expected_dates.coin_id,
    expected_dates.expected_date AS missing_date
FROM expected_dates
LEFT JOIN {{ ref('stg_daily_coin_data_dedup') }} AS daily_data
    ON
        expected_dates.coin_id = daily_data.coin_id
        AND expected_dates.expected_date = daily_data.price_date
WHERE daily_data.coin_id IS NULL
ORDER BY expected_dates.coin_id, missing_date
