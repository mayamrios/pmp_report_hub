-- Direct PMPs: Fixed vs Floor, with Q4 (quarter-to-date) spend and clearing CPM.
-- Spend/impressions: VCBS_PMP_Daily_yield8_GDSversion2 (same source as the report).
-- Pricing flag: fwa_deal_price_model_cd, which only exists on VCBS_PMP_Daily_yield8, joined by deal id.
-- Clearing CPM = revenue / impressions * 1000.
DECLARE q_start DATE DEFAULT DATE_TRUNC(CURRENT_DATE('America/Los_Angeles'), QUARTER);
DECLARE q_end   DATE DEFAULT LAST_DAY(q_start, QUARTER);

WITH price AS (
  SELECT UPPER(TRIM(external_deal_id)) AS deal_id,
         MAX(IF(fwa_deal_price_model_cd IN ('Fixed Price','1st Price Auction Floor','2nd Price Auction Floor'),
                fwa_deal_price_model_cd, NULL)) AS price_model
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8`
  GROUP BY 1
),
base AS (
  SELECT
    UPPER(TRIM(g.external_deal_id)) AS external_deal_id,
    ANY_VALUE(g.deal_name)          AS deal_name,
    ANY_VALUE(g.account_nm)         AS account,
    ANY_VALUE(g.agency_nm_sfdc)     AS agency,
    ANY_VALUE(g.sold_type)          AS sold_type,
    ANY_VALUE(p.price_model)        AS price_model_detail,
    SUM(g.revenue)                  AS q4_spend,
    SUM(g.impressions)              AS impressions
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` g
  LEFT JOIN price p ON p.deal_id = UPPER(TRIM(g.external_deal_id))
  WHERE g.fwa_event_dt BETWEEN q_start AND q_end
    AND g.revenue > 0
    AND g.transaction_type = 'PMP'
    AND g.sold_type LIKE 'Direct%'
    -- exclude WBD political (same rule as the report's default)
    AND NOT (g.political_flag AND IFNULL(g.distribution_entity_3, 'UNKNOWN') IN ('UNKNOWN', 'WBD'))
  GROUP BY 1
)
SELECT
  CASE WHEN price_model_detail = 'Fixed Price'        THEN 'Fixed'
       WHEN price_model_detail LIKE '%Auction Floor%' THEN 'Floor'
       ELSE 'Unmapped' END                             AS pricing,
  price_model_detail, external_deal_id, deal_name, account, agency, sold_type,
  ROUND(q4_spend)                                      AS q4_spend,
  ROUND(impressions)                                   AS impressions,
  ROUND(SAFE_DIVIDE(q4_spend, impressions) * 1000, 2)  AS clearing_cpm
FROM base
ORDER BY pricing, q4_spend DESC;

-- Summary rollup: wrap the SELECT above as a CTE `d`, then:
-- SELECT pricing, COUNT(*) deals, ROUND(SUM(q4_spend)) q4_spend, ROUND(SUM(impressions)) impressions,
--        ROUND(SAFE_DIVIDE(SUM(q4_spend), SUM(impressions))*1000, 2) clearing_cpm
-- FROM d GROUP BY pricing ORDER BY pricing;
