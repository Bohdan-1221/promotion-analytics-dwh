CREATE OR REPLACE TABLE mart.params AS
SELECT
    10   AS matching_bins,
    56   AS already_buyer_lookback_days,
    223  AS baseline_end_day,
    30   AS min_segment_size;