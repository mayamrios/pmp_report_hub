-- VIEW 1: bucket pacing snapshot (Political / FAST / P&G / Scatter / UF)
DECLARE data_thru  DATE DEFAULT (
  SELECT MAX(fwa_event_dt)
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2`
  WHERE revenue > 0
);
DECLARE q_start    DATE  DEFAULT DATE_TRUNC(data_thru, QUARTER);
DECLARE q_end      DATE  DEFAULT LAST_DAY(data_thru, QUARTER);
DECLARE days_total INT64 DEFAULT DATE_DIFF(q_end, q_start, DAY) + 1;
DECLARE t0 DATE DEFAULT data_thru;
DECLARE t1 DATE DEFAULT DATE_SUB(data_thru, INTERVAL 1 DAY);
DECLARE t3 DATE DEFAULT DATE_SUB(data_thru, INTERVAL 3 DAY);

WITH outlook AS (
  SELECT * FROM UNNEST([
    STRUCT('Political' AS bucket, 6000000.00  AS outlook),
    STRUCT('FAST'      AS bucket, 10500000.00 AS outlook),
    STRUCT('P&G'       AS bucket, 15292175.00 AS outlook),
    STRUCT('Scatter'   AS bucket, 30700832.00 AS outlook),
    STRUCT('UF'        AS bucket, 68506993.00 AS outlook)
  ])
),
bucket_daily_agg AS (
  SELECT
    CASE
      WHEN (UPPER(fwa_global_advertiser_nms) LIKE '%PROCTER%'
            OR UPPER(fwa_global_advertiser_nms) LIKE '%PROCTER & GAMBLE%'
            OR UPPER(account_nm) LIKE '%PROCTER%'
            OR UPPER(account_nm) LIKE '%P&G%')
           AND political_flag = FALSE THEN 'P&G'
      WHEN political_flag = TRUE THEN 'Political'
      WHEN LOWER(deal_name) LIKE '%paramount fast%' THEN 'FAST'
      WHEN marketplace = 'Scatter' THEN 'Scatter'
      WHEN marketplace LIKE 'Upfront%'
           OR UPPER(CAST(sfdc_pmp_endeavor_ind AS STRING)) = 'TRUE' THEN 'UF'
      ELSE 'All Others'
    END AS bucket,
    fwa_event_dt AS report_date,
    SUM(revenue) AS daily_rev
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2`
  WHERE fwa_event_dt BETWEEN q_start AND data_thru
    AND revenue > 0
    AND transaction_type = 'PMP'
  GROUP BY bucket, report_date
),
bucket_daily_named AS (
  SELECT * FROM bucket_daily_agg WHERE bucket != 'All Others'
),
rr_t0 AS (
  SELECT bucket,
    SUM(IF(report_date <= t0, daily_rev, 0)) AS qtd,
    SUM(IF(report_date BETWEEN DATE_SUB(t0, INTERVAL 6 DAY) AND t0, daily_rev, 0)) / 7.0 AS l7avg
  FROM bucket_daily_named GROUP BY bucket
),
rr_t1 AS (
  SELECT bucket,
    SUM(IF(report_date <= t1, daily_rev, 0)) AS qtd,
    SUM(IF(report_date BETWEEN DATE_SUB(t1, INTERVAL 6 DAY) AND t1, daily_rev, 0)) / 7.0 AS l7avg
  FROM bucket_daily_named GROUP BY bucket
),
rr_t3 AS (
  SELECT bucket,
    SUM(IF(report_date <= t3, daily_rev, 0)) AS qtd,
    SUM(IF(report_date BETWEEN DATE_SUB(t3, INTERVAL 6 DAY) AND t3, daily_rev, 0)) / 7.0 AS l7avg
  FROM bucket_daily_named GROUP BY bucket
),
combined AS (
  SELECT
    o.bucket,
    o.outlook,
    COALESCE(r0.qtd,0) * days_total / (DATE_DIFF(t0, q_start, DAY)+1) AS pacing_sl,
    COALESCE(r0.qtd,0) + COALESCE(r0.l7avg,0) * (days_total - (DATE_DIFF(t0, q_start, DAY)+1)) AS rr_today,
    COALESCE(r1.qtd,0) + COALESCE(r1.l7avg,0) * (days_total - (DATE_DIFF(t1, q_start, DAY)+1)) AS rr_yesterday,
    COALESCE(r3.qtd,0) + COALESCE(r3.l7avg,0) * (days_total - (DATE_DIFF(t3, q_start, DAY)+1)) AS rr_3d_ago
  FROM outlook o
  LEFT JOIN rr_t0 r0 USING (bucket)
  LEFT JOIN rr_t1 r1 USING (bucket)
  LEFT JOIN rr_t3 r3 USING (bucket)
)
SELECT
  bucket AS name,
  ROUND(outlook)                 AS outlook,
  ROUND(pacing_sl)               AS pacing_sl,
  ROUND(rr_today)                AS pacing_l7,
  ROUND(rr_today - rr_yesterday) AS rr_vs_yesterday_dod,
  ROUND(rr_today - rr_3d_ago)    AS rr_vs_3d_ago,
  CAST(data_thru AS STRING)      AS data_thru
FROM combined
ORDER BY name;
