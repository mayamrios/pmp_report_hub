-- VIEW 21: Omnicom ad hoc (last year is pro forma: Omnicom + Interpublic, since IPG now rolls into OMNICOM). Daily revenue + impressions by account x bucket for the last 18 weeks, and the same weekday-aligned days a year earlier (364 days back).
-- Small accounts (< $25K in the window, this year + last) are grouped as 'All other'.
DECLARE data_thru DATE DEFAULT (SELECT MAX(fwa_event_dt) FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` WHERE revenue > 0);
DECLARE w0 DATE DEFAULT DATE_SUB(data_thru, INTERVAL 125 DAY);

WITH sf AS (
  SELECT UPPER(TRIM(external_deal_id)) AS external_deal_id, ANY_VALUE(advertiser_nm_sfdc) AS adv
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_QTD_fw_sf_pace` GROUP BY 1
),
base AS (
  SELECT
    CASE WHEN UPPER(TRIM(COALESCE(sf.adv, t.account_nm, ''))) IN ('MULTI-ADVERTISER','PROGRAMMATIC - ANY ADVERTISER','MULTIPLE CLIENTS') THEN CONCAT('Multi: ', COALESCE(NULLIF(TRIM(t.agency_nm_sfdc),''), 'Unknown agency')) ELSE COALESCE(sf.adv, NULLIF(TRIM(t.account_nm), ''), 'Unmapped') END AS adv,
    CASE
      WHEN (UPPER(t.fwa_global_advertiser_nms) LIKE '%PROCTER%' OR UPPER(t.account_nm) LIKE '%PROCTER%' OR UPPER(t.account_nm) LIKE '%P&G%')
           AND t.political_flag = FALSE THEN 'P&G'
      WHEN t.political_flag = TRUE THEN 'Political'
      WHEN LOWER(t.deal_name) LIKE '%paramount fast%' THEN 'FAST'
      WHEN t.marketplace = 'Scatter' THEN 'Scatter'
      WHEN t.marketplace LIKE 'Upfront%' OR UPPER(CAST(t.sfdc_pmp_endeavor_ind AS STRING)) = 'TRUE' THEN 'Upfront'
      ELSE 'Other'
    END AS bucket,
    t.fwa_event_dt > DATE_SUB(data_thru, INTERVAL 364 DAY) AS cur,
    IF(t.fwa_event_dt > DATE_SUB(data_thru, INTERVAL 364 DAY), t.fwa_event_dt, DATE_ADD(t.fwa_event_dt, INTERVAL 364 DAY)) AS d_al,
    t.revenue AS rev, t.impressions AS imps
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` t
  LEFT JOIN sf ON UPPER(TRIM(t.external_deal_id)) = sf.external_deal_id
  WHERE t.revenue > 0 AND t.transaction_type = 'PMP' AND IFNULL(t.distribution_entity_3,'') <> 'MaxPreps'
    AND ((t.fwa_event_dt > DATE_SUB(data_thru, INTERVAL 364 DAY) AND UPPER(TRIM(t.HoldCoMajor)) = 'OMNICOM') OR (t.fwa_event_dt <= DATE_SUB(data_thru, INTERVAL 364 DAY) AND UPPER(TRIM(t.HoldCoMajor)) IN ('OMNICOM','INTERPUBLIC GROUP')))
    AND (t.fwa_event_dt BETWEEN w0 AND data_thru
         OR t.fwa_event_dt BETWEEN DATE_SUB(w0, INTERVAL 364 DAY) AND DATE_SUB(data_thru, INTERVAL 364 DAY))
),
big AS (SELECT adv FROM base GROUP BY adv HAVING SUM(rev) >= 25000)
SELECT CAST(d_al AS STRING) AS d, IF(cur, 0, 1) AS py,
  IF(adv IN (SELECT adv FROM big), adv, 'All other') AS adv, bucket,
  ROUND(SUM(rev), 2) AS rev, SUM(imps) AS imps
FROM base
GROUP BY d, py, adv, bucket
ORDER BY d, py, adv, bucket;
