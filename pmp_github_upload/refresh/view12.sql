-- VIEW 12: budget and forecast by year, PMP Direct Sales, from yield_analytics.fcst_sub (feeds Executive > Budget)
-- Same selection logic as the Data Studio budget table:
--   budget   = '<year> F1', else '<year> BUD', else '<year> B4'
--   forecast = the highest plain '<year> F<number>' snapshot (variants such as 'F2 UFC' or 'F3.5' are ignored); 'LATEST' if a year has none (2027)
WITH labels AS (
  SELECT DISTINCT Year, Snapshot FROM `i-dss-central-data.yield_analytics.fcst_sub`
  WHERE Transaction_Type = 'PMP' AND Sold_Type_Rollup = 'Direct Sales' AND Year BETWEEN 2024 AND 2027
),
pick AS (
  SELECT Year,
    CASE WHEN LOGICAL_OR(Snapshot = CONCAT(CAST(Year AS STRING), ' F1')) THEN CONCAT(CAST(Year AS STRING), ' F1')
         WHEN LOGICAL_OR(Snapshot = CONCAT(CAST(Year AS STRING), ' BUD')) THEN CONCAT(CAST(Year AS STRING), ' BUD')
         WHEN LOGICAL_OR(Snapshot = CONCAT(CAST(Year AS STRING), ' B4')) THEN CONCAT(CAST(Year AS STRING), ' B4') END AS bud,
    MAX(IF(REGEXP_CONTAINS(Snapshot, r'^\d{4} F\d+$') AND LEFT(Snapshot, 4) = CAST(Year AS STRING), SAFE_CAST(SUBSTR(Snapshot, 7) AS INT64), NULL)) AS fmax,
    LOGICAL_OR(Snapshot = 'LATEST') AS has_latest
  FROM labels GROUP BY Year
),
sel AS (
  SELECT Year, 'budget' AS kind, bud AS snap FROM pick WHERE bud IS NOT NULL
  UNION ALL
  SELECT Year, 'forecast', IF(fmax IS NOT NULL, CONCAT(CAST(Year AS STRING), ' F', CAST(fmax AS STRING)), 'LATEST') FROM pick WHERE fmax IS NOT NULL OR has_latest
)
SELECT s.Year AS year, s.kind, s.snap, f.Quarter AS quarter,
  ROUND(SUM(f.Delivered_Revenue)) AS rev, ROUND(SUM(f.Impressions)) AS imps
FROM sel s
JOIN `i-dss-central-data.yield_analytics.fcst_sub` f ON f.Year = s.Year AND f.Snapshot = s.snap AND f.Transaction_Type = 'PMP' AND f.Sold_Type_Rollup = 'Direct Sales'
GROUP BY year, s.kind, s.snap, quarter
ORDER BY year, s.kind, quarter;