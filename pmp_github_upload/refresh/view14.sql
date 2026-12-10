-- VIEW 14: executive Overview filter grain. Daily revenue + impressions, this quarter and same quarter last year (PY dates shifted +1 year),
-- by bucket x marketplace x holdco x product x platform. Product = opst_product_rotation_desc (top 9 by revenue, rest 'Other').
DECLARE data_thru DATE DEFAULT (SELECT MAX(fwa_event_dt) FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` WHERE revenue > 0);
DECLARE q_start DATE DEFAULT DATE_TRUNC(data_thru, QUARTER);
DECLARE q_end   DATE DEFAULT LAST_DAY(data_thru, QUARTER);

WITH base AS (
  SELECT
    CAST(IF(fwa_event_dt < q_start, DATE_ADD(fwa_event_dt, INTERVAL 1 YEAR), fwa_event_dt) AS STRING) AS d,
    IF(fwa_event_dt < q_start, 1, 0) AS py,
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
    revenue AS rev, impressions AS imps
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2`
  WHERE revenue > 0 AND transaction_type = 'PMP' AND IFNULL(distribution_entity_3,'') <> 'MaxPreps'
    AND (fwa_event_dt BETWEEN q_start AND data_thru
         OR fwa_event_dt BETWEEN DATE_SUB(q_start, INTERVAL 1 YEAR) AND DATE_SUB(q_end, INTERVAL 1 YEAR))
),
topp AS (SELECT product FROM base GROUP BY product ORDER BY SUM(rev) DESC LIMIT 9)
SELECT d, py, bucket, mkt, holdco, IF(product IN (SELECT product FROM topp), product, 'Other') AS product, platform,
  ROUND(SUM(rev)) AS rev, SUM(imps) AS imps
FROM base GROUP BY d, py, bucket, mkt, holdco, product, platform
ORDER BY d, py;
