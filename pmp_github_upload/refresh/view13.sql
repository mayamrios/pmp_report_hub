-- VIEW 13: WBD political delivery (political_flag = TRUE and Distribution Entity UNKNOWN or WBD), daily by segment / marketplace / holdco / advertiser / deal, this quarter and the same dates last year.
-- The other views include this revenue; the report subtracts it by default (Paramount delivery only) and adds nothing back unless the WBD toggle is on.
-- Advertiser mapping matches view8 (SF advertiser by deal id, else account name).
DECLARE data_thru DATE DEFAULT (
  SELECT MAX(fwa_event_dt) FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` WHERE revenue > 0
);
DECLARE q_start DATE DEFAULT DATE_TRUNC(data_thru, QUARTER);

WITH sf AS (
  SELECT UPPER(TRIM(external_deal_id)) AS external_deal_id, ANY_VALUE(advertiser_nm_sfdc) AS adv
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_QTD_fw_sf_pace`
  GROUP BY 1
)
SELECT
  CAST(t.fwa_event_dt AS STRING) AS d,
  IF(t.fwa_event_dt < q_start, 1, 0) AS py,
  CASE
    WHEN REGEXP_CONTAINS(t.account_nm, r'BetMGM') THEN 'Political'
    WHEN REGEXP_CONTAINS(t.deal_name, r'BET') THEN 'BET'
    WHEN REGEXP_CONTAINS(t.fwa_external_deal_id, r'BET') THEN 'BET'
    WHEN t.sold_type = 'Direct Response' THEN 'Performance'
    ELSE 'Political'
  END AS seg,
  IFNULL(NULLIF(TRIM(t.marketplace), ''), 'Unknown') AS mkt,
  IFNULL(NULLIF(TRIM(t.HoldCoMajor), ''), 'Unknown') AS holdco,
  CASE WHEN UPPER(TRIM(COALESCE(sf.adv, t.account_nm, ''))) IN ('MULTI-ADVERTISER','PROGRAMMATIC - ANY ADVERTISER','MULTIPLE CLIENTS') THEN CONCAT('Multi: ', COALESCE(NULLIF(TRIM(t.agency_nm_sfdc),''), 'Unknown agency')) ELSE COALESCE(sf.adv, NULLIF(TRIM(t.account_nm), ''), 'Unmapped') END AS adv,
  IFNULL(t.external_deal_id, '') AS deal,
  ROUND(SUM(t.revenue), 2) AS rev,
  SUM(t.impressions) AS imps
FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` t
LEFT JOIN sf ON UPPER(TRIM(t.external_deal_id)) = sf.external_deal_id
WHERE t.revenue > 0
  AND t.transaction_type = 'PMP' AND IFNULL(distribution_entity_3,'') <> 'MaxPreps'
  AND t.political_flag = TRUE
  AND IFNULL(UPPER(TRIM(t.distribution_entity_3)), 'UNKNOWN') IN ('UNKNOWN', 'WBD')
  AND (t.fwa_event_dt BETWEEN q_start AND data_thru
       OR t.fwa_event_dt BETWEEN DATE_SUB(q_start, INTERVAL 1 YEAR) AND DATE_SUB(data_thru, INTERVAL 1 YEAR))
GROUP BY d, py, seg, mkt, holdco, adv, deal
ORDER BY d, deal
