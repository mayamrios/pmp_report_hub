-- VIEW 24: Executive Overview historic lookback, account grain. Revenue by month x advertiser x bucket, every month from Jan 2023 up to (not including) the current quarter.
-- Advertiser = Salesforce name when the deal is mapped, else the account name. Advertisers under $100K over the whole history are grouped as 'All other'.
DECLARE data_thru DATE DEFAULT (SELECT MAX(fwa_event_dt) FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` WHERE revenue > 0);
DECLARE q_start DATE DEFAULT DATE_TRUNC(data_thru, QUARTER);

WITH sf AS (
  SELECT UPPER(TRIM(external_deal_id)) AS k, ANY_VALUE(advertiser_nm_sfdc) AS adv
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_QTD_fw_sf_pace` GROUP BY 1
),
base AS (
  SELECT FORMAT_DATE('%Y-%m', t.fwa_event_dt) AS mo,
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
    t.revenue AS rev
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` t
  LEFT JOIN sf ON UPPER(TRIM(t.external_deal_id)) = sf.k
  WHERE t.revenue > 0 AND t.transaction_type = 'PMP' AND IFNULL(t.distribution_entity_3,'') <> 'MaxPreps'
    AND t.fwa_event_dt >= DATE '2023-01-01' AND t.fwa_event_dt < q_start
),
big AS (SELECT adv FROM base GROUP BY adv HAVING SUM(rev) >= 100000 OR STARTS_WITH(adv, 'Multi: '))
SELECT mo, IF(adv IN (SELECT adv FROM big), adv, 'All other') AS adv, bucket, ROUND(SUM(rev)) AS rev
FROM base GROUP BY mo, adv, bucket ORDER BY mo;
