-- VIEW 22: Omnicom ad hoc. One row per deal: quarter to date, the same weekdays last year, last 7 days and the 7 days before, with impressions (for CPM).
DECLARE data_thru DATE DEFAULT (SELECT MAX(fwa_event_dt) FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` WHERE revenue > 0);
DECLARE q_start DATE DEFAULT DATE_TRUNC(data_thru, QUARTER);

WITH sf AS (
  SELECT UPPER(TRIM(external_deal_id)) AS external_deal_id, ANY_VALUE(advertiser_nm_sfdc) AS adv
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_QTD_fw_sf_pace` GROUP BY 1
),
base AS (
  SELECT
    UPPER(TRIM(t.external_deal_id)) AS deal, t.deal_name,
    CASE WHEN UPPER(TRIM(COALESCE(sf.adv, t.account_nm, ''))) IN ('MULTI-ADVERTISER','PROGRAMMATIC - ANY ADVERTISER','MULTIPLE CLIENTS') THEN CONCAT('Multi: ', COALESCE(NULLIF(TRIM(t.agency_nm_sfdc),''), 'Unknown agency')) ELSE COALESCE(sf.adv, NULLIF(TRIM(t.account_nm), ''), 'Unmapped') END AS adv,
    IFNULL(NULLIF(TRIM(t.agency_nm_sfdc), ''), 'Unknown') AS agency,
    CASE
      WHEN (UPPER(t.fwa_global_advertiser_nms) LIKE '%PROCTER%' OR UPPER(t.account_nm) LIKE '%PROCTER%' OR UPPER(t.account_nm) LIKE '%P&G%')
           AND t.political_flag = FALSE THEN 'P&G'
      WHEN t.political_flag = TRUE THEN 'Political'
      WHEN LOWER(t.deal_name) LIKE '%paramount fast%' THEN 'FAST'
      WHEN t.marketplace = 'Scatter' THEN 'Scatter'
      WHEN t.marketplace LIKE 'Upfront%' OR UPPER(CAST(t.sfdc_pmp_endeavor_ind AS STRING)) = 'TRUE' THEN 'Upfront'
      ELSE 'Other'
    END AS bucket,
    IFNULL(NULLIF(TRIM(t.marketplace), ''), 'Unknown') AS mkt,
    t.fwa_event_dt AS dt, t.revenue AS rev, t.impressions AS imps
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` t
  LEFT JOIN sf ON UPPER(TRIM(t.external_deal_id)) = sf.external_deal_id
  WHERE t.revenue > 0 AND t.transaction_type = 'PMP' AND IFNULL(t.distribution_entity_3,'') <> 'MaxPreps'
    AND ((t.fwa_event_dt >= q_start AND UPPER(TRIM(t.HoldCoMajor)) = 'OMNICOM') OR (t.fwa_event_dt < q_start AND UPPER(TRIM(t.HoldCoMajor)) IN ('OMNICOM','INTERPUBLIC GROUP')))
    AND (t.fwa_event_dt BETWEEN q_start AND data_thru
         OR t.fwa_event_dt BETWEEN DATE_SUB(q_start, INTERVAL 364 DAY) AND DATE_SUB(data_thru, INTERVAL 364 DAY))
)
SELECT deal, ANY_VALUE(deal_name) AS name, ANY_VALUE(adv) AS adv, ANY_VALUE(agency) AS agency, bucket, ANY_VALUE(mkt) AS mkt,
  ROUND(SUM(IF(dt >= q_start, rev, 0)), 2) AS qtd,  SUM(IF(dt >= q_start, imps, 0)) AS qi,
  ROUND(SUM(IF(dt <  q_start, rev, 0)), 2) AS pq,   SUM(IF(dt <  q_start, imps, 0)) AS pqi,
  ROUND(SUM(IF(dt > DATE_SUB(data_thru, INTERVAL 7 DAY) AND dt <= data_thru, rev, 0)), 2) AS l7,
  SUM(IF(dt > DATE_SUB(data_thru, INTERVAL 7 DAY) AND dt <= data_thru, imps, 0)) AS l7i,
  ROUND(SUM(IF(dt > DATE_SUB(data_thru, INTERVAL 14 DAY) AND dt <= DATE_SUB(data_thru, INTERVAL 7 DAY), rev, 0)), 2) AS p7,
  SUM(IF(dt > DATE_SUB(data_thru, INTERVAL 14 DAY) AND dt <= DATE_SUB(data_thru, INTERVAL 7 DAY), imps, 0)) AS p7i
FROM base
GROUP BY deal, bucket
HAVING qtd > 0 OR pq > 0
ORDER BY qtd DESC;
