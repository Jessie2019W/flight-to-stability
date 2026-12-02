-- To extract the market cap / total volume at the same timestamp as a price point:
-- returns the value of the [unix_ms, value] point in array_path whose timestamp equals time_point.
-- NULL if no point matches; errors if more than one point matches.
{% macro json_point_value(json_response,array_path,time_point) %}
    (
        SELECT CAST(JSON_VALUE(unnested_array, '$[1]') AS FLOAT64)
        FROM UNNEST(JSON_QUERY_ARRAY({{ json_response }}, '{{ array_path }}')) AS unnested_array
        WHERE JSON_VALUE(unnested_array, '$[0]') = {{ time_point }}
    )
{% endmacro %}
