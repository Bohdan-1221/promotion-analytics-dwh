CREATE SCHEMA IF NOT EXISTS stg;

CREATE OR REPLACE TABLE stg.households AS
SELECT
    household_key,
    classification_1 AS age_group,
    TRY_CAST(REPLACE(classification_1, 'Age Group', '') AS INTEGER) AS age_group_num,
    classification_4 AS household_size,
    TRY_CAST(REPLACE(classification_4, '+', '') AS INTEGER) AS household_size_num,
    (classification_4 = '5+') AS household_size_is_5plus,
    NULLIF(KID_CATEGORY_DESC, 'None/Unknown') AS kids,
    TRY_CAST(REPLACE(KID_CATEGORY_DESC, '+', '') AS INTEGER) AS kids_num,
    (KID_CATEGORY_DESC = '3+') AS kids_is_3plus,
    NULLIF(HOMEOWNER_DESC, 'Unknown') AS homeowner,
    classification_2 AS segment_xyz,
    classification_3 AS level_code,
    TRY_CAST(REGEXP_EXTRACT(classification_3, '\d+') AS INTEGER) AS level_num,
    classification_5 AS group_code,
    TRY_CAST(REGEXP_EXTRACT(classification_5, '\d+') AS INTEGER) AS group_num

FROM raw.hh_demographic;