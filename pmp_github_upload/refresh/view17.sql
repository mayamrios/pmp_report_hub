-- VIEW 17: daily revenue by deal for the current quarter (same deal key as view9: UPPER(TRIM(external_deal_id))). Feeds the Sales > Account Pacing daily chart and sparklines.
DECLARE data_thru DATE DEFAULT (SELECT MAX(fwa_event_dt) FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` WHERE revenue > 0);
DECLARE q_start DATE DEFAULT DATE_TRUNC(data_thru, QUARTER);
SELECT UPPER(TRIM(external_deal_id)) AS k, DATE_DIFF(fwa_event_dt, q_start, DAY) AS off, ROUND(SUM(revenue)) AS rev
FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2`
WHERE fwa_event_dt BETWEEN q_start AND data_thru AND revenue > 0 AND transaction_type = 'PMP' AND IFNULL(distribution_entity_3,'') <> 'MaxPreps' AND external_deal_id IS NOT NULL
GROUP BY k, off HAVING ROUND(SUM(revenue)) != 0
ORDER BY k, off;
