-- VIEW 5: advertiser movers on the last data day vs the prior day and vs the prior 7-day average
DECLARE data_thru DATE DEFAULT (
  SELECT MAX(fwa_event_dt) FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` WHERE revenue > 0
);
DECLARE q_start DATE DEFAULT DATE_TRUNC(data_thru, QUARTER);
DECLARE q_end   DATE DEFAULT LAST_DAY(data_thru, QUARTER);
DECLARE t0 DATE DEFAULT data_thru;
DECLARE t1 DATE DEFAULT DATE_SUB(data_thru, INTERVAL 1 DAY);
DECLARE w0 DATE DEFAULT DATE_SUB(data_thru, INTERVAL 7 DAY);

WITH sf AS (
  SELECT external_deal_id, ANY_VALUE(advertiser_nm_sfdc) AS adv
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_QTD_fw_sf_pace`
  GROUP BY external_deal_id
),
d AS (
  SELECT
    CASE WHEN UPPER(TRIM(COALESCE(sf.adv, t.account_nm, ''))) IN ('MULTI-ADVERTISER','PROGRAMMATIC - ANY ADVERTISER','MULTIPLE CLIENTS') THEN CONCAT('Multi: ', COALESCE(NULLIF(TRIM(t.agency_nm_sfdc),''), 'Unknown agency')) ELSE COALESCE(sf.adv, NULLIF(TRIM(t.account_nm), ''), 'Unmapped') END AS adv,
    t.fwa_event_dt AS dt,
    t.revenue AS rev
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` t
  LEFT JOIN sf ON t.external_deal_id = sf.external_deal_id
  WHERE t.fwa_event_dt BETWEEN w0 AND t0
    AND t.revenue > 0
    AND t.transaction_type = 'PMP'
)
SELECT
  adv,
  ROUND(SUM(IF(dt = t0, rev, 0))) AS rev_t0,
  ROUND(SUM(IF(dt = t1, rev, 0))) AS rev_t1,
  ROUND(SUM(IF(dt < t0, rev, 0)) / 7.0) AS avg7
FROM d
GROUP BY adv
ORDER BY GREATEST(ABS(SUM(IF(dt = t0, rev, 0)) - SUM(IF(dt = t1, rev, 0))),
                  ABS(SUM(IF(dt = t0, rev, 0)) - SUM(IF(dt < t0, rev, 0)) / 7.0)) DESC
LIMIT 80;