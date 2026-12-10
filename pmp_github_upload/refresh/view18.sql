-- VIEW 18: Executive Overview deal-grain filters, daily grain. One row per deal x day (this quarter and same quarter last year, PY dates shifted +1 year).
-- Covers deal types PMP, PG and Direct IO (the Deal type filter defaults to PMP only). MaxPreps rows are split out as their own deal key (id || '|MAXPREPS') so the MaxPreps filter is exact.
-- o = day offset from quarter start * 2 + py (same encoding as view14). Deals under $10K (PMP) / $25K (PG, Direct IO) over QTD + PY are left out; MaxPreps keys are always kept.
DECLARE data_thru DATE DEFAULT (SELECT MAX(fwa_event_dt) FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` WHERE revenue > 0);
DECLARE q_start DATE DEFAULT DATE_TRUNC(data_thru, QUARTER);
DECLARE q_end   DATE DEFAULT LAST_DAY(data_thru, QUARTER);
WITH base AS (
  SELECT CONCAT(UPPER(TRIM(external_deal_id)), IF(IFNULL(distribution_entity_3,'') = 'MaxPreps', '|MAXPREPS', '')) AS k,
    IFNULL(NULLIF(TRIM(deal_type),''),'Unknown') AS dt,
    IF(fwa_event_dt < q_start, DATE_ADD(fwa_event_dt, INTERVAL 1 YEAR), fwa_event_dt) AS d_al,
    IF(fwa_event_dt < q_start, 1, 0) AS py, revenue AS rev, impressions AS imps, (STARTS_WITH(IFNULL(account_nm,''), 'Multi: ') OR UPPER(TRIM(IFNULL(account_nm,''))) IN ('MULTI-ADVERTISER','PROGRAMMATIC - ANY ADVERTISER','MULTIPLE CLIENTS')) AS mlt
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2`
  WHERE revenue > 0 AND transaction_type IN ('PMP', 'PG', 'Direct IO') AND external_deal_id IS NOT NULL
    AND (fwa_event_dt BETWEEN q_start AND data_thru
         OR fwa_event_dt BETWEEN DATE_SUB(q_start, INTERVAL 1 YEAR) AND DATE_SUB(q_end, INTERVAL 1 YEAR))
),
keep AS (SELECT k FROM base GROUP BY k HAVING SUM(rev) >= IF(ANY_VALUE(dt) = 'PMP', 10000, 25000) OR ENDS_WITH(k, '|MAXPREPS') OR LOGICAL_OR(mlt))
SELECT k, DATE_DIFF(d_al, q_start, DAY) * 2 + py AS o, ROUND(SUM(rev)) AS rev, ROUND(SUM(imps) / 1000) AS imps
FROM base WHERE k IN (SELECT k FROM keep) GROUP BY k, o ORDER BY k, o;
