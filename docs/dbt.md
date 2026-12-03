# dbt

This part of the project turns the raw CoinGecko JSON in BigQuery into clean, tested tables for analysis. The dbt project is in `dbt/flight_to_stability/`.

## Layers

| Layer | Folder | Materialization | BigQuery dataset |  |
|---|---|---|---|---|
| Source | `models/staging/_sources.yml` | external table | `raw_dev` |  |
| Seed | `seeds/` | table | `<BQ_DBT_DATASET>_seeds` |  |
| Staging | `models/staging/` | view | `<BQ_DBT_DATASET>_staging` |  |
| Intermediate | `models/intermediate/` | view | `<BQ_DBT_DATASET>_intermediate` |  |
| Marts | `models/marts/` | table | `<BQ_DBT_DATASET>_marts` |  |

dbt writes to its own datasets and never writes to `raw_dev`. Downstream models read from `stg_daily_coin_data_dedup` only, not from the source.

## Models

| Model | Grain | What it does |
|---|---|---|
| source `coingecko.market_chart` | `(ingest_date, run_type, coin_id)`, one GCS file | Raw API response; `payload` holds the `prices`, `market_caps` and `total_volumes` arrays. |
| seed `coin_list` | `coin_id` | The 12 coins in scope, with `asset_class` = `risk` or `stablecoin`. The ingestion scripts read the same file. |
| `stg_daily_coin_data` | `(_source_uri, observed_at_ts)` | Unnests payload JSON, matches prices, market cap and volume by timestamp, casts types, drops the intraday point. |
| `stg_daily_coin_data_dedup` | `(coin_id, observed_at_ts)`, i.e. one row per coin per UTC day | Keeps one row per coin per day and adds `price_date`. |

Main columns: `open_price_usd`, `market_cap_usd`, `total_volume_usd`, `observed_at_ts` (always 00:00 UTC), `price_date`.

## Design decisions

1. **Daily grain at 00:00 UTC.** The research questions use daily returns. Each API response ends with a real-time intraday point whose timestamp changes on every call, so staging keeps only points where `observed_at_ts` is exactly midnight UTC.
2. **Unnest once, match by timestamp.** Only `prices` is unnested. The macro `json_point_value` looks up the market cap and volume point with the same timestamp. A missing point gives NULL and fails a `not_null` test; a duplicated timestamp makes the query fail. Joining three unnested arrays would drop or duplicate such rows silently.
3. **Deduplicate in a separate model.** A daily run re-fetches 3 days and a backfill fetches customized (up to 365 days under free API), so the same coin and day appears in several files. The dedup model keeps the row with the latest `extracted_at`, because CoinGecko can revise recent data. Ties are broken by preferring `daily` over `backfill`, then by `_source_uri`, so the result is deterministic. Keeping this step separate makes each model's grain easy to test.
4. **No joins in staging.** Staging is a one-to-one clean-up of the source. Coin attributes such as `asset_class` will be added later.
5. **Settings in vars, not in SQL.** `lookback_days` (3) and `drawdown_threshold` (-0.05) are in `dbt_project.yml`, so a robustness check can run with `--vars '{drawdown_threshold: -0.03}'`.

## Data quality

| Where | Check |
|---|---|
| Source | Freshness on `extracted_at`: warn after 26 hours (one missed daily run), error after 50 hours (two missed runs). `not_null` on `coin_id`, `extracted_at`, `run_type`; `accepted_values` on `run_type`. All source checks read only the last 3 days of partitions to limit scan cost. |
| Seed | `coin_id` unique and not null; `asset_class` in (`risk`, `stablecoin`). |
| `stg_daily_coin_data` | `(_source_uri, observed_at_ts)` unique; `not_null` on the key and value columns; `coin_id` exists in `coin_list`; price > 0; volume >= 0. |
| `stg_daily_coin_data_dedup` | `(coin_id, observed_at_ts)` unique; `not_null` on `observed_at_ts` and `price_date`. |
| Singular test `assert_no_missing_coin_dates` | Lists every `(coin_id, missing_date)` from each coin's first date to yesterday (UTC). It catches gaps and coins that stopped updating. Failed rows are stored in `<BQ_DBT_DATASET>_dbt_test__audit`. |

`dbt_utils` (locked in `package-lock.yml`) provides the multi-column unique and range tests.

## Setup and run

- Connection: `profiles.yml` is in the project folder. It uses ADC (`gcloud auth application-default login`) and impersonates the service account in `DBT_IMPERSONATE_SA`. No key file is used.

Run from `dbt/flight_to_stability/`:

```
uv run dbt deps               # install dbt_utils
uv run dbt debug              # check connection
uv run dbt source freshness   # check raw data is recent
uv run dbt build              # seed, models and tests in dependency order
```
