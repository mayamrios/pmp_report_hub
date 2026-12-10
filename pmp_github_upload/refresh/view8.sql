-- VIEW 8: drill-down cube. QTD, same-dates PY and last-7-day average by bucket x marketplace x holdco x advertiser.
-- Small advertisers (< $20K QTD+PY) are grouped as 'All other' within each bucket/marketplace/holdco.
DECLARE data_thru DATE DEFAULT (
  SELECT MAX(fwa_event_dt) FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` WHERE revenue > 0
);
DECLARE q_start DATE DEFAULT DATE_TRUNC(data_thru, QUARTER);

WITH sf AS (
  SELECT UPPER(TRIM(external_deal_id)) AS external_deal_id, ANY_VALUE(advertiser_nm_sfdc) AS adv
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_QTD_fw_sf_pace`
  GROUP BY 1
),
base AS (
  SELECT
    CASE
      WHEN (UPPER(t.fwa_global_advertiser_nms) LIKE '%PROCTER%'
            OR UPPER(t.account_nm) LIKE '%PROCTER%'
            OR UPPER(t.account_nm) LIKE '%P&G%')
           AND t.political_flag = FALSE THEN 'P&G'
      WHEN t.political_flag = TRUE THEN 'Political'
      WHEN LOWER(t.deal_name) LIKE '%paramount fast%' THEN 'FAST'
      WHEN t.marketplace = 'Scatter' THEN 'Scatter'
      WHEN t.marketplace LIKE 'Upfront%'
           OR UPPER(CAST(t.sfdc_pmp_endeavor_ind AS STRING)) = 'TRUE' THEN 'Upfront'
      ELSE 'Other'
    END AS bucket,
    IFNULL(NULLIF(TRIM(t.marketplace), ''), 'Unknown') AS mkt,
    IFNULL(NULLIF(TRIM(t.HoldCoMajor), ''), 'Unknown') AS holdco,
    CASE WHEN UPPER(TRIM(COALESCE(sf.adv, t.account_nm, ''))) IN ('MULTI-ADVERTISER','PROGRAMMATIC - ANY ADVERTISER','MULTIPLE CLIENTS') THEN CONCAT('Multi: ', COALESCE(NULLIF(TRIM(t.agency_nm_sfdc),''), 'Unknown agency')) ELSE COALESCE(sf.adv, NULLIF(TRIM(t.account_nm), ''), 'Unmapped') END AS adv,
    t.fwa_event_dt < q_start AS py,
    IF(t.fwa_event_dt < q_start, DATE_ADD(t.fwa_event_dt, INTERVAL 1 YEAR), t.fwa_event_dt) AS d_al,
    t.revenue AS rev
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` t
  LEFT JOIN sf ON UPPER(TRIM(t.external_deal_id)) = sf.external_deal_id
  WHERE t.revenue > 0
    AND t.transaction_type = 'PMP' AND IFNULL(distribution_entity_3,'') <> 'MaxPreps'
    AND (t.fwa_event_dt BETWEEN q_start AND data_thru
         OR t.fwa_event_dt BETWEEN DATE_SUB(q_start, INTERVAL 1 YEAR) AND DATE_SUB(data_thru, INTERVAL 1 YEAR))
),
agg AS (
  SELECT bucket, mkt, holdco, adv,
    SUM(IF(NOT py, rev, 0)) AS qtd,
    SUM(IF(py, rev, 0)) AS py_qtd,
    SUM(IF(NOT py AND d_al > DATE_SUB(data_thru, INTERVAL 7 DAY), rev, 0)) / 7.0 AS l7
  FROM base
  GROUP BY bucket, mkt, holdco, adv
)
SELECT bucket, mkt, holdco,
  IF(qtd + py_qtd >= 20000, adv, 'All other') AS adv,
  ROUND(SUM(qtd)) AS qtd, ROUND(SUM(py_qtd)) AS py_qtd, ROUND(SUM(l7)) AS l7
FROM agg
GROUP BY bucket, mkt, holdco, adv
ORDER BY qtd DESC;