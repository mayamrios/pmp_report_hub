-- VIEW 23: Executive Overview historic lookback, monthly grain. Revenue + impressions by month x bucket x marketplace x holdco x product x platform,
-- every month from Jan 2023 up to (not including) the current quarter. Quarters and years are whole months, so lookbacks are exact; last year = the same months 12 earlier.
-- Product = opst_product_rotation_desc (top 9 by revenue since Jan 2025, rest 'Other').
DECLARE data_thru DATE DEFAULT (SELECT MAX(fwa_event_dt) FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` WHERE revenue > 0);
DECLARE q_start DATE DEFAULT DATE_TRUNC(data_thru, QUARTER);

WITH base AS (
  SELECT
    FORMAT_DATE('%Y-%m', fwa_event_dt) AS mo,
    CASE
      WHEN (UPPER(fwa_global_advertiser_nms) LIKE '%PROCTER%' OR UPPER(account_nm) LIKE '%PROCTER%' OR UPPER(account_nm) LIKE '%P&G%')
           AND political_flag = FALSE THEN 'P&G'
      WHEN political_flag = TRUE THEN 'Political'
      WHEN LOWER(deal_name) LIKE '%paramount fast%' THEN 'FAST'
      WHEN marketplace = 'Scatter' THEN 'Scatter'
      WHEN marketplace LIKE 'Upfront%' OR UPPER(CAST(sfdc_pmp_endeavor_ind AS STRING)) = 'TRUE' THEN 'Upfront'
      ELSE 'Other'
    END AS bucket,
    IFNULL(NULLIF(TRIM(marketplace), ''), 'Unknown') AS mkt,
    IFNULL(NULLIF(TRIM(HoldCoMajor), ''), 'Unknown') AS holdco,
    IFNULL(NULLIF(TRIM(opst_product_rotation_desc), ''), 'Unknown') AS product,
    CASE WHEN distribution_entity_1 IN ('PlutoTV','Paramount Plus','CBS','Viacom') THEN distribution_entity_1 ELSE 'Other' END AS platform,
    fwa_event_dt, revenue AS rev, impressions AS imps
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2`
  WHERE revenue > 0 AND transaction_type = 'PMP' AND IFNULL(distribution_entity_3,'') <> 'MaxPreps'
    AND fwa_event_dt >= DATE '2023-01-01' AND fwa_event_dt < q_start
),
topp AS (SELECT product FROM base WHERE fwa_event_dt >= DATE '2025-01-01' GROUP BY product ORDER BY SUM(rev) DESC LIMIT 9)
SELECT mo, bucket, mkt, holdco, IF(product IN (SELECT product FROM topp), product, 'Other') AS product, platform,
  ROUND(SUM(rev)) AS rev, SUM(imps) AS imps
FROM base GROUP BY mo, bucket, mkt, holdco, product, platform
ORDER BY mo;
