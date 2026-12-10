-- VIEW 16: prior-quarter monthly revenue by bucket, this year and last year (PY months shifted +1 year). Feeds the QoQ seasonal forecast.
DECLARE data_thru DATE DEFAULT (SELECT MAX(fwa_event_dt) FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` WHERE revenue > 0);
DECLARE q_start DATE DEFAULT DATE_TRUNC(data_thru, QUARTER);
DECLARE pq_start DATE DEFAULT DATE_SUB(q_start, INTERVAL 3 MONTH);

WITH base AS (
  SELECT
    DATE_TRUNC(fwa_event_dt, MONTH) AS m,
    CASE
      WHEN (UPPER(fwa_global_advertiser_nms) LIKE '%PROCTER%' OR UPPER(account_nm) LIKE '%PROCTER%' OR UPPER(account_nm) LIKE '%P&G%')
           AND political_flag = FALSE THEN 'P&G'
      WHEN political_flag = TRUE THEN 'Political'
      WHEN LOWER(deal_name) LIKE '%paramount fast%' THEN 'FAST'
      WHEN marketplace = 'Scatter' THEN 'Scatter'
      WHEN marketplace LIKE 'Upfront%' OR UPPER(CAST(sfdc_pmp_endeavor_ind AS STRING)) = 'TRUE' THEN 'Upfront'
      ELSE 'Other'
    END AS bucket,
    revenue AS rev
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2`
  WHERE revenue > 0 AND transaction_type = 'PMP' AND IFNULL(distribution_entity_3,'') <> 'MaxPreps'
    AND (fwa_event_dt >= pq_start AND fwa_event_dt < q_start
         OR fwa_event_dt >= DATE_SUB(pq_start, INTERVAL 1 YEAR) AND fwa_event_dt < DATE_SUB(q_start, INTERVAL 1 YEAR))
)
SELECT CAST(IF(m < pq_start, DATE_ADD(m, INTERVAL 1 YEAR), m) AS STRING) AS d, IF(m < pq_start, 1, 0) AS py, bucket, ROUND(SUM(rev)) AS rev
FROM base GROUP BY d, py, bucket ORDER BY d, py, bucket;
