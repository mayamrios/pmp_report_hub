-- VIEW 15: executive Overview account grain. QTD, same-dates PY, last-7-day average, yesterday and the day before, by advertiser x bucket x mkt x holdco x product x platform.
-- Small advertisers (< $25K QTD + PY) grouped as 'All other' within each combination.
DECLARE data_thru DATE DEFAULT (SELECT MAX(fwa_event_dt) FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` WHERE revenue > 0);
DECLARE q_start DATE DEFAULT DATE_TRUNC(data_thru, QUARTER);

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
    IFNULL(NULLIF(TRIM(t.marketplace), ''), 'Unknown') AS mkt,
    IFNULL(NULLIF(TRIM(t.HoldCoMajor), ''), 'Unknown') AS holdco,
    IFNULL(NULLIF(TRIM(t.opst_product_rotation_desc), ''), 'Unknown') AS product,
    CASE WHEN t.distribution_entity_1 IN ('PlutoTV','Paramount Plus','CBS','Viacom') THEN t.distribution_entity_1 ELSE 'Other' END AS platform,
    t.fwa_event_dt < q_start AS py,
    IF(t.fwa_event_dt < q_start, DATE_ADD(t.fwa_event_dt, INTERVAL 1 YEAR), t.fwa_event_dt) AS d_al,
    t.revenue AS rev
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` t
  LEFT JOIN sf ON UPPER(TRIM(t.external_deal_id)) = sf.external_deal_id
  WHERE t.revenue > 0 AND t.transaction_type = 'PMP' AND IFNULL(distribution_entity_3,'') <> 'MaxPreps'
    AND (t.fwa_event_dt BETWEEN q_start AND data_thru
         OR t.fwa_event_dt BETWEEN DATE_SUB(q_start, INTERVAL 1 YEAR) AND DATE_SUB(data_thru, INTERVAL 1 YEAR))
),
topp AS (SELECT product FROM base GROUP BY product ORDER BY SUM(rev) DESC LIMIT 9),
b2 AS (SELECT * EXCEPT(product), IF(product IN (SELECT product FROM topp), product, 'Other') AS product FROM base),
agg AS (
  SELECT adv, bucket, mkt, holdco, product, platform,
    SUM(IF(NOT py, rev, 0)) AS qtd, SUM(IF(py, rev, 0)) AS py_qtd,
    SUM(IF(NOT py AND d_al > DATE_SUB(data_thru, INTERVAL 7 DAY), rev, 0)) / 7.0 AS l7,
    SUM(IF(NOT py AND d_al = data_thru, rev, 0)) AS t0,
    SUM(IF(NOT py AND d_al = DATE_SUB(data_thru, INTERVAL 1 DAY), rev, 0)) AS t1
  FROM b2 GROUP BY adv, bucket, mkt, holdco, product, platform
)
SELECT IF(qtd + py_qtd >= 25000 OR STARTS_WITH(adv, 'Multi: '), adv, 'All other') AS adv, bucket, mkt, holdco, product, platform,
  ROUND(SUM(qtd)) AS qtd, ROUND(SUM(py_qtd)) AS py_qtd, ROUND(SUM(l7)) AS l7, ROUND(SUM(t0)) AS t0, ROUND(SUM(t1)) AS t1
FROM agg GROUP BY adv, bucket, mkt, holdco, product, platform
ORDER BY qtd DESC;
