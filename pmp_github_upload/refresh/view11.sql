-- VIEW 11: pipeline visibility history, matching the original "SFDC, Pipeline Vis, Outlook Comp" chart.
--   vis_w   = "Pipeline Vis": VCBS_pipeline_daily visible_weighted (PMP, Direct sold types, VIDEO).
--   vis_unw = "SF" line: VPMP_dailytracker_4 visible_weighted where probability_pct > 10 (Video).
--   (column is still called vis_unw so the report's embedded data shape does not change; it is NOT an unweighted figure.)
DECLARE data_thru DATE DEFAULT (
  SELECT MAX(fwa_event_dt) FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` WHERE revenue > 0
);
DECLARE q_start DATE DEFAULT DATE_TRUNC(data_thru, QUARTER);
DECLARE q_id INT64 DEFAULT EXTRACT(YEAR FROM data_thru) * 100 + EXTRACT(QUARTER FROM data_thru);

WITH pv AS (
  SELECT day_dt AS d, SUM(visible_weighted) AS vis_w
  FROM `i-dss-central-data.dw_yield.VCBS_pipeline_daily`
  WHERE year_quarter_id = q_id AND transaction_type = 'PMP' AND sold_type LIKE 'Direct%'
    AND pipeline_level_1_desc = 'VIDEO'
    AND day_dt BETWEEN q_start AND DATE_ADD(data_thru, INTERVAL 1 DAY)
  GROUP BY day_dt
), sf AS (
  SELECT snap_date AS d, SUM(visible_weighted) AS vis_sf
  FROM `i-dss-central-data.dw_yield.VPMP_dailytracker_4`
  WHERE probability_pct > 10 AND year_quarter_id = q_id AND product_platform = 'Video'
    AND snap_date BETWEEN q_start AND DATE_ADD(data_thru, INTERVAL 1 DAY)
  GROUP BY snap_date
)
SELECT CAST(COALESCE(pv.d, sf.d) AS STRING) AS d,
  ROUND(pv.vis_w) AS vis_w,
  ROUND(sf.vis_sf) AS vis_unw
FROM pv FULL OUTER JOIN sf ON pv.d = sf.d
ORDER BY 1;
