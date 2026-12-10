-- VIEW 20: flight dates per deal. sf_s/sf_e = Salesforce start/end (start_dt or order_start_dt; sparse), f/l = first and last delivery date (observed flight). Same deal key as view17.
WITH d AS (
  SELECT UPPER(TRIM(external_deal_id)) AS k, MIN(fwa_event_dt) AS f, MAX(fwa_event_dt) AS l
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2`
  WHERE fwa_event_dt >= DATE_SUB(CURRENT_DATE(), INTERVAL 3 YEAR) AND revenue > 0 AND transaction_type = 'PMP' AND external_deal_id IS NOT NULL
  GROUP BY k),
s AS (
  SELECT UPPER(TRIM(programmatic_deal_id)) AS k, MIN(DATE(COALESCE(start_dt, order_start_dt))) AS sf_s, MAX(DATE(COALESCE(end_dt, order_end_dt))) AS sf_e
  FROM `i-digital-adsales-prod.dw_vw.sfdc_opportunity`
  WHERE current_ind = TRUE AND transaction_type_desc = 'PMP' AND programmatic_deal_id IS NOT NULL AND COALESCE(start_dt, order_start_dt) IS NOT NULL AND COALESCE(end_dt, order_end_dt) IS NOT NULL
  GROUP BY k),
o AS (
  -- Salesforce opportunity id per deal (largest forecast wins when a deal sits on several opportunities)
  SELECT UPPER(TRIM(programmatic_deal_id)) AS k, ARRAY_AGG(opportunity_id_nbr ORDER BY IFNULL(forecasted_amt, 0) DESC LIMIT 1)[OFFSET(0)] AS oid
  FROM `i-digital-adsales-prod.dw_vw.sfdc_opportunity`
  WHERE current_ind = TRUE AND transaction_type_desc = 'PMP' AND programmatic_deal_id IS NOT NULL AND REGEXP_CONTAINS(opportunity_id_nbr, r'^006')
  GROUP BY k)
SELECT d.k, CAST(s.sf_s AS STRING) AS sf_s, CAST(s.sf_e AS STRING) AS sf_e, CAST(d.f AS STRING) AS f, CAST(d.l AS STRING) AS l, o.oid
FROM d LEFT JOIN s USING (k) LEFT JOIN o USING (k);
