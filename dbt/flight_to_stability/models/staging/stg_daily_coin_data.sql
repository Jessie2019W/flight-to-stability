-- Unnests the CoinGecko market_chart payload into one row per daily point and drops the intraday real-time point.
-- Grain: one row per (_source_uri, observed_at_ts).
-- The same coin and day can appear in several files (backfill + 3-day lookback); deduplication is done in the next model.

WITH unnested AS (
    -- Flatten the nested dictionaries and lists returned in the payload (API response).
    -- One row per element of payload.prices; market cap and volume are matched to the price point by timestamp (see macros/json_point_value.sql)
    SELECT
        market_chart.coin_id,
        TIMESTAMP_MILLIS(CAST(JSON_VALUE(price_points, '$[0]') AS INT64)) AS observed_at_ts,
        CAST(JSON_VALUE(price_points, '$[1]') AS FLOAT64) AS open_price_usd,
        {{ json_point_value('market_chart.payload','$.market_caps',"json_value(price_points,'$[0]')") }}
            AS market_cap_usd,
        {{ json_point_value('market_chart.payload','$.total_volumes',"json_value(price_points,'$[0]')") }}
            AS total_volume_usd,
        CAST(market_chart.extracted_at AS TIMESTAMP) AS extracted_at,
        market_chart.request_params,
        market_chart.payload,
        market_chart._source_uri,
        market_chart.ingest_date,
        market_chart.run_type
    FROM {{ source('coingecko', 'market_chart') }} AS market_chart
    CROSS JOIN UNNEST(JSON_QUERY_ARRAY(market_chart.payload, '$.prices')) AS price_points
)

-- Keep only the 00:00 UTC daily points; the last point of each API response is an intraday real-time price
SELECT
    coin_id,
    observed_at_ts,
    open_price_usd,
    market_cap_usd,
    total_volume_usd,
    extracted_at,
    request_params,
    payload,
    _source_uri,
    ingest_date,
    run_type
FROM unnested
WHERE TIMESTAMP_TRUNC(observed_at_ts, DAY) = observed_at_ts -- drop the intraday real-time point
