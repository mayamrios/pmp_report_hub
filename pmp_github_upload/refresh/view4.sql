-- VIEW 4: daily revenue + impressions by bucket, this quarter and the same quarter last year (PY dates shifted +1 year)
DECLARE data_thru DATE DEFAULT (
  SELECT MAX(fwa_event_dt) FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` WHERE revenue > 0
);
DECLARE q_start DATE DEFAULT DATE_TRUNC(data_thru, QUARTER);
DECLARE q_end   DATE DEFAULT LAST_DAY(data_thru, QUARTER);

SELECT
  CAST(IF(py, DATE_ADD(dt, INTERVAL 1 YEAR), dt) AS STRING) AS d,
  IF(py, 1, 0) AS py,
  bucket,
  mkt,
  ROUND(SUM(rev), 2) AS rev,
  SUM(imps) AS imps
FROM (
  SELECT
    fwa_event_dt AS dt,
    fwa_event_dt < q_start AS py,
    CASE
      WHEN (UPPER(fwa_global_advertiser_nms) LIKE '%PROCTER%'
            OR UPPER(account_nm) LIKE '%PROCTER%'
            OR UPPER(account_nm) LIKE '%P&G%')
           AND political_flag = FALSE THEN 'P&G'
      WHEN political_flag = TRUE THEN 'Political'
      WHEN LOWER(deal_name) LIKE '%paramount fast%' THEN 'FAST'
      WHEN marketplace = 'Scatter' THEN 'Scatter'
      WHEN marketplace LIKE 'Upfront%'
           OR UPPER(CAST(sfdc_pmp_endeavor_ind AS STRING)) = 'TRUE' THEN 'Upfront'
      ELSE 'Other'
    END AS bucket,
    IFNULL(NULLIF(TRIM(marketplace), ''), 'Unknown') AS mkt,
    revenue AS rev,
    impressions AS imps
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2`
  WHERE revenue > 0
    AND transaction_type = 'PMP' AND IFNULL(distribution_entity_3,'') <> 'MaxPreps'
    AND (fwa_event_dt BETWEEN q_start AND data_thru
         OR fwa_event_dt BETWEEN DATE_SUB(q_start, INTERVAL 1 YEAR) AND DATE_SUB(q_end, INTERVAL 1 YEAR))
)
GROUP BY d, py, bucket, mkt
ORDER BY d, py, bucket, mkt;