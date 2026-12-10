-- VIEW 19: attributes for the deals in view18 (one row per deal): advertiser (Salesforce name when mapped), bucket, marketplace, holdco, product, platform = the value carrying the most revenue; gadv = global advertiser name (fwa_global_advertiser_nms);
-- dtyp..strm = deal type, sold type, sales group, direct AE, programmatic AE, buyer, agency, sector, distribution (entity 3), streamtype, each the value carrying the most revenue for the deal;
-- pbkt = pipeline bucket (pipeline_level_3_desc from the latest VCBS_pipeline_daily snapshot, joined on the programmatic deal id; 'Unmapped' when the deal is not in the pipeline);
-- fast / bet / mp = 1 when the deal is a Paramount FAST deal (deal name), a BET deal (deal name or deal id contains BET, same rule as the Outlook segments) or the MaxPreps split of a deal.
DECLARE data_thru DATE DEFAULT (SELECT MAX(fwa_event_dt) FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` WHERE revenue > 0);
DECLARE q_start DATE DEFAULT DATE_TRUNC(data_thru, QUARTER);
DECLARE q_end   DATE DEFAULT LAST_DAY(data_thru, QUARTER);
WITH sf AS (
  SELECT UPPER(TRIM(external_deal_id)) AS k, ANY_VALUE(advertiser_nm_sfdc) AS adv
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_QTD_fw_sf_pace` GROUP BY 1
),
pd AS (
  SELECT UPPER(TRIM(programmatic_deal_id)) AS k, ANY_VALUE(IFNULL(NULLIF(TRIM(pipeline_level_3_desc), ''), 'Unmapped')) AS pbkt
  FROM `i-dss-central-data.dw_yield.VCBS_pipeline_daily`
  WHERE day_dt = (SELECT MAX(day_dt) FROM `i-dss-central-data.dw_yield.VCBS_pipeline_daily`) AND programmatic_deal_id IS NOT NULL GROUP BY 1
),
base AS (
  SELECT CONCAT(UPPER(TRIM(t.external_deal_id)), IF(IFNULL(t.distribution_entity_3,'') = 'MaxPreps', '|MAXPREPS', '')) AS k,
    CASE WHEN UPPER(TRIM(COALESCE(sf.adv, t.account_nm, ''))) IN ('MULTI-ADVERTISER','PROGRAMMATIC - ANY ADVERTISER','MULTIPLE CLIENTS') THEN CONCAT('Multi: ', COALESCE(NULLIF(TRIM(t.agency_nm_sfdc),''), 'Unknown agency')) ELSE sf.adv END AS sfadv, NULLIF(TRIM(t.account_nm), '') AS acct, NULLIF(TRIM(t.fwa_global_advertiser_nms), '') AS gadv, t.deal_name,
    IFNULL(NULLIF(TRIM(t.deal_type),''),'Unknown') AS dtyp, IFNULL(NULLIF(TRIM(t.sold_type),''),'Unknown') AS sold, IFNULL(NULLIF(TRIM(t.sales_group_desc),''),'Unknown') AS sgrp,
    IFNULL(NULLIF(TRIM(t.direct_sales_ae_nm),''),'Unknown') AS dae, IFNULL(NULLIF(TRIM(t.programmatic_ae_nm),''),'Unknown') AS pae, IFNULL(NULLIF(TRIM(t.fwa_buyer_nm),''),'Unknown') AS buyer,
    IFNULL(NULLIF(TRIM(t.agency_nm_sfdc),''),'Unknown') AS agcy, IFNULL(NULLIF(TRIM(t.sector),''),'Unknown') AS sect, IFNULL(NULLIF(TRIM(t.distribution_entity_3),''),'Unknown') AS dist, IFNULL(NULLIF(TRIM(t.fws_s_streamtype),''),'Unknown') AS strm,
    IFNULL(pd.pbkt, 'Unmapped') AS pbkt,
    IF(LOWER(t.deal_name) LIKE '%paramount fast%', 1, 0) AS fast,
    IF(REGEXP_CONTAINS(IFNULL(t.deal_name,''), r'BET') OR REGEXP_CONTAINS(IFNULL(t.fwa_external_deal_id,''), r'BET'), 1, 0) AS bet,
    IF(IFNULL(t.distribution_entity_3,'') = 'MaxPreps', 1, 0) AS mp,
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
    IF(t.fwa_event_dt < q_start, 1, 0) AS py, t.revenue AS rev
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` t
  LEFT JOIN sf ON UPPER(TRIM(t.external_deal_id)) = sf.k
  LEFT JOIN pd ON UPPER(TRIM(t.programmatic_deal_id)) = pd.k
  WHERE t.revenue > 0 AND t.transaction_type IN ('PMP', 'PG', 'Direct IO') AND t.external_deal_id IS NOT NULL
    AND (t.fwa_event_dt BETWEEN q_start AND data_thru
         OR t.fwa_event_dt BETWEEN DATE_SUB(q_start, INTERVAL 1 YEAR) AND DATE_SUB(q_end, INTERVAL 1 YEAR))
),
g AS (SELECT k, ANY_VALUE(sfadv) AS sfadv, ANY_VALUE(acct) AS acct, ANY_VALUE(gadv) AS gadv, ANY_VALUE(deal_name) AS deal_name, ANY_VALUE(dtyp) AS dtyp0, bucket, mkt, holdco, product, platform, SUM(rev) AS r, SUM(IF(py = 0, rev, 0)) AS q FROM base GROUP BY k, bucket, mkt, holdco, product, platform),
dom AS (SELECT k,
  ARRAY_AGG(dtyp ORDER BY rev DESC LIMIT 1)[OFFSET(0)] AS dtyp, ARRAY_AGG(sold ORDER BY rev DESC LIMIT 1)[OFFSET(0)] AS sold, ARRAY_AGG(sgrp ORDER BY rev DESC LIMIT 1)[OFFSET(0)] AS sgrp,
  ARRAY_AGG(dae ORDER BY rev DESC LIMIT 1)[OFFSET(0)] AS dae, ARRAY_AGG(pae ORDER BY rev DESC LIMIT 1)[OFFSET(0)] AS pae, ARRAY_AGG(buyer ORDER BY rev DESC LIMIT 1)[OFFSET(0)] AS buyer,
  ARRAY_AGG(agcy ORDER BY rev DESC LIMIT 1)[OFFSET(0)] AS agcy, ARRAY_AGG(sect ORDER BY rev DESC LIMIT 1)[OFFSET(0)] AS sect, ARRAY_AGG(dist ORDER BY rev DESC LIMIT 1)[OFFSET(0)] AS dist, ARRAY_AGG(strm ORDER BY rev DESC LIMIT 1)[OFFSET(0)] AS strm,
  ARRAY_AGG(pbkt ORDER BY rev DESC LIMIT 1)[OFFSET(0)] AS pbkt, MAX(fast) AS fast, MAX(bet) AS bet, MAX(mp) AS mp
  FROM base GROUP BY k),
tot AS (SELECT k, SUM(r) AS tot, SUM(q) AS qtd FROM g GROUP BY k HAVING SUM(r) >= IF(ANY_VALUE(dtyp0) = 'PMP', 10000, 25000) OR ENDS_WITH(k, '|MAXPREPS') OR k IN (SELECT k FROM base WHERE STARTS_WITH(IFNULL(sfadv,''), 'Multi: ') OR STARTS_WITH(IFNULL(acct,''), 'Multi: ')))
SELECT k, ANY_VALUE(tot.tot) AS tot, ANY_VALUE(tot.qtd) AS qtd,
  ANY_VALUE(dom.dtyp) AS dtyp, ANY_VALUE(dom.sold) AS sold, ANY_VALUE(dom.sgrp) AS sgrp, ANY_VALUE(dom.dae) AS dae, ANY_VALUE(dom.pae) AS pae, ANY_VALUE(dom.buyer) AS buyer, ANY_VALUE(dom.agcy) AS agcy, ANY_VALUE(dom.sect) AS sect, ANY_VALUE(dom.dist) AS dist, ANY_VALUE(dom.strm) AS strm,
  ANY_VALUE(dom.pbkt) AS pbkt, ANY_VALUE(dom.fast) AS fast, ANY_VALUE(dom.bet) AS bet, ANY_VALUE(dom.mp) AS mp,
  ARRAY_AGG(STRUCT(IFNULL(sfadv, IFNULL(acct, 'Unmapped')) AS adv, deal_name AS nm, bucket, mkt, holdco, product, platform, gadv) ORDER BY r DESC LIMIT 1)[OFFSET(0)] AS a
FROM g JOIN tot USING (k) JOIN dom USING (k) GROUP BY k ORDER BY qtd DESC;
