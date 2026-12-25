COPY (
    SELECT *
    FROM mart.estimate_ladder
    ORDER BY step_no, campaign_type
)
TO 'results/estimate_ladder.csv' (FORMAT CSV, HEADER);

COPY (
    SELECT *
    FROM mart.campaign_did
    ORDER BY campaign_id, method_order
)
TO 'results/campaign_effects.csv' (FORMAT CSV, HEADER);

COPY (
    SELECT *
    FROM mart.campaign_economics
    ORDER BY campaign_id, gross_margin
)
TO 'results/campaign_economics.csv' (FORMAT CSV, HEADER);


COPY (
    SELECT *
    FROM mart.coupon_effectiveness
    ORDER BY campaign_id
)
TO 'results/coupon_effectiveness.csv' (FORMAT CSV, HEADER);

COPY (
    SELECT *
    FROM mart.group_balance
    ORDER BY campaign_id, group_name
)
TO 'results/group_balance.csv' (FORMAT CSV, HEADER);