-- VIEW 7: marketplace and holdco cuts (delivery basis, split by Political), SF visibility by marketplace/holdco, and SF monthly delivery vs forecast
DECLARE data_thru DATE DEFAULT (
  SELECT MAX(fwa_event_dt) FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` WHERE revenue > 0
);
DECLARE q_start DATE DEFAULT DATE_TRUNC(data_thru, QUARTER);

WITH base AS (
  SELECT
    fwa_event_dt < q_start AS py,
    IF(fwa_event_dt < q_start, DATE_ADD(fwa_event_dt, INTERVAL 1 YEAR), fwa_event_dt) AS d_al,
    IFNULL(NULLIF(TRIM(marketplace), ''), 'Unknown') AS mkt,
    IFNULL(NULLIF(TRIM(HoldCoMajor), ''), 'Unknown') AS holdco,
    IF(political_flag, 1, 0) AS pol,
    revenue AS rev
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2`
  WHERE revenue > 0
    AND transaction_type = 'PMP' AND IFNULL(distribution_entity_3,'') <> 'MaxPreps'
    AND (fwa_event_dt BETWEEN q_start AND data_thru
         OR fwa_event_dt BETWEEN DATE_SUB(q_start, INTERVAL 1 YEAR) AND DATE_SUB(data_thru, INTERVAL 1 YEAR))
),
dims AS (
  SELECT 'marketplace' AS dim, mkt AS k, pol,
    SUM(IF(NOT py, rev, 0)) AS v1, SUM(IF(py, rev, 0)) AS v2,
    SUM(IF(NOT py AND d_al > DATE_SUB(data_thru, INTERVAL 7 DAY), rev, 0)) / 7.0 AS v3
  FROM base GROUP BY dim, k, pol
  UNION ALL
  SELECT 'holdco', holdco, pol,
    SUM(IF(NOT py, rev, 0)), SUM(IF(py, rev, 0)),
    SUM(IF(NOT py AND d_al > DATE_SUB(data_thru, INTERVAL 7 DAY), rev, 0)) / 7.0
  FROM base GROUP BY 1, 2, 3
),
sf AS (
  SELECT 'sf_marketplace' AS dim, IFNULL(NULLIF(TRIM(marketplace), ''), 'Unknown') AS k, CAST(NULL AS INT64) AS pol,
    CAST(SUM(full_q_delivery) AS FLOAT64) AS v1, CAST(SUM(l7_day_rev) AS FLOAT64) AS v2, CAST(SUM(full_q_forecast) AS FLOAT64) AS v3
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_QTD_fw_sf_pace` GROUP BY dim, k
  UNION ALL
  SELECT 'sf_holdco', IFNULL(NULLIF(TRIM(holdco), ''), 'Unknown'), CAST(NULL AS INT64),
    CAST(SUM(full_q_delivery) AS FLOAT64), CAST(SUM(l7_day_rev) AS FLOAT64), CAST(SUM(full_q_forecast) AS FLOAT64)
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_QTD_fw_sf_pace` GROUP BY 1, 2
  UNION ALL SELECT 'month', '1', CAST(NULL AS INT64), CAST(SUM(month1_delivery) AS FLOAT64), CAST(SUM(month1_sf_forecast) AS FLOAT64), CAST(NULL AS FLOAT64) FROM `i-dss-central-data.dw_yield.VCBS_PMP_QTD_fw_sf_pace`
  UNION ALL SELECT 'month', '2', CAST(NULL AS INT64), CAST(SUM(month2_delivery) AS FLOAT64), CAST(SUM(month2_sf_forecast) AS FLOAT64), CAST(NULL AS FLOAT64) FROM `i-dss-central-data.dw_yield.VCBS_PMP_QTD_fw_sf_pace`
  UNION ALL SELECT 'month', '3', CAST(NULL AS INT64), CAST(SUM(month3_delivery) AS FLOAT64), CAST(SUM(month3_sf_forecast) AS FLOAT64), CAST(NULL AS FLOAT64) FROM `i-dss-central-data.dw_yield.VCBS_PMP_QTD_fw_sf_pace`
)
SELECT dim, k, pol, ROUND(CAST(v1 AS FLOAT64), 2) AS v1, ROUND(CAST(v2 AS FLOAT64), 2) AS v2, ROUND(CAST(v3 AS FLOAT64), 2) AS v3 FROM dims
UNION ALL
SELECT dim, k, pol, ROUND(v1, 2), ROUND(v2, 2), ROUND(v3, 2) FROM sf
ORDER BY dim, k, pol;