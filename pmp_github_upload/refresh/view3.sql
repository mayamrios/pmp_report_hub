-- VIEW 3: Political daily revenue, quarter to date (feeds the slowdown scenario)
DECLARE data_thru DATE DEFAULT (
  SELECT MAX(fwa_event_dt)
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2`
  WHERE revenue > 0
);
DECLARE q_start DATE DEFAULT DATE_TRUNC(data_thru, QUARTER);

SELECT
  CAST(fwa_event_dt AS STRING)                  AS d,
  SUM(revenue)                                  AS r,
  CAST(q_start AS STRING)                       AS q_start,
  CAST(LAST_DAY(data_thru, QUARTER) AS STRING)  AS q_end,
  CAST(data_thru AS STRING)                     AS data_thru
FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2`
WHERE fwa_event_dt BETWEEN q_start AND data_thru
  AND revenue > 0
  AND transaction_type = 'PMP'
  AND political_flag = TRUE
GROUP BY d
ORDER BY d;
