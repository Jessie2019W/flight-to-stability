-- Deduplicates stg_daily_coin_data to one row per coin per UTC day.
-- Grain: one row per (coin_id, observed_at_ts); observed_at_ts is always 00:00 UTC, so this is one row per coin per day.
-- The same day appears in several files (backfill + 3-day lookback); use the latest extraction,
-- because CoinGecko may revise recent days.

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
    run_type,
    DATE(observed_at_ts) AS price_date
FROM {{ ref('stg_daily_coin_data') }}
QUALIFY ROW_NUMBER() OVER (
    PARTITION BY coin_id, observed_at_ts
    ORDER BY
        extracted_at DESC,
        IF(run_type = 'daily', 1, 0) DESC, -- same extracted_at: prefer the daily run over backfill
        _source_uri DESC -- final tie-breaker so the result is deterministic
) = 1
