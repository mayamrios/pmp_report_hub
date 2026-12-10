-- VIEW 9 (v2 source): the SF pace logic is inlined from VCBS_PMP_QTD_fw_sf_pace_v2 (null-fix, Multi: <agency>, delivery de-duplicated); the old table is no longer read.
-- The v2 labels (Unmapped / Unassigned / Unknown) are turned back into NULL in the pace CTE so the delivery-table backfill and the src codes (0 SF, 1 backfill, 2 unknown) keep working.
-- VIEW 9: sales deal grain. Delivery table = QTD / run-rate (one row per deal, no double counting);
-- SF pace table = forecast; attributes from SF, backfilled from the delivery table; AM from the latest pipeline snapshot.
-- BET deals are kept (seg = 'BET') so the page can show the tie to the delivery table; the Sales views exclude them (the SF basis excludes BET and MaxPreps).
-- pqtd = the pace table's own QTD for the deal, used by the page to reconcile the two tables.
DECLARE data_thru DATE DEFAULT (
  SELECT MAX(fwa_event_dt) FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2` WHERE revenue > 0
);
DECLARE q_start DATE DEFAULT DATE_TRUNC(data_thru, QUARTER);
DECLARE q_id INT64 DEFAULT EXTRACT(YEAR FROM data_thru) * 100 + EXTRACT(QUARTER FROM data_thru);

WITH pace AS (
  SELECT UPPER(TRIM(external_deal_id)) AS k, COUNT(*) AS pace_rows,
    SUM(IFNULL(full_q_forecast, 0)) AS fc, SUM(IFNULL(full_q_delivery, 0)) AS pqtd,
    SUM(IFNULL(month1_sf_forecast, 0)) AS f1, SUM(IFNULL(month2_sf_forecast, 0)) AS f2, SUM(IFNULL(month3_sf_forecast, 0)) AS f3,
    ARRAY_AGG(STRUCT(external_deal_id, opportunity_id_nbr, opportunity_nm, NULLIF(advertiser_nm_sfdc, 'Unmapped') AS advertiser_nm_sfdc, NULLIF(ae_nm, 'Unassigned') AS ae_nm, NULLIF(agency_nm_sfdc, 'Unknown') AS agency_nm_sfdc, NULLIF(marketplace, 'Unknown') AS marketplace, NULLIF(holdco, 'Unknown') AS holdco)
              ORDER BY IFNULL(full_q_forecast, 0) DESC, IFNULL(full_q_delivery, 0) DESC LIMIT 1)[OFFSET(0)] AS a
  FROM (
    with
    opp_delivery
    as
    (
      select 
      max(case when external_deal_id = 'Tatari MPP' then 'Tatari MPP'
      when external_deal_id = 'Dentsu MPP' then 'Dentsu MPP'
      when external_deal_id = 'PARA-MAG-BK-01' then '006UV00000HPHDaYAP'
      when external_deal_id = 'PARA-158-00131' then '006UV00000KiXXqYAN'
      when external_deal_id = 'PARA-MAG-NOR-1615154' then '006UV00000GHHb8YAH'
      when external_deal_id = 'PARA-160-00014' then '006UV00000KiY0rYAF'
      when external_deal_id = 'PARA-MAG-WF-01' then '006UV00000GgCy2YAF'
      when external_deal_id = 'EYEQ-MED-00005' then '0064z000024skV0AAI'
      when external_deal_id = 'PARA-158-00071' then '006UV00000IybK5YAJ'
      when external_deal_id = 'EYEQ-POL-00002' then '0064z00002A5a7TAAR'
      when external_deal_id = 'PARA-MAG-ADTA-02' then '006UV00000ICRtJYAX'
      when external_deal_id = 'EYEQ-152-00218' then '006UV00000EexirYAB'
      when external_deal_id = 'EYEQ-152-00220' then '006UV00000EenI6YAJ'
      when external_deal_id = 'EYEQ-STJ-00004' then '0064z00002CnpEBAAZ'
      when external_deal_id = 'PARA-PUB-NIN-02' then '006UV00000LPH1ZYAX'
      when external_deal_id = 'PARA-MAG-TMOB-1619774_2' then 'PARA-MAG-TMOB-1619774'
      when external_deal_id = 'PARA-1627691' then '006UV00000NeRVhYAN'
      else opportunity_id_nbr end) as opportunity_id_nbr,
      max(opportunity_nm) as opportunity_nm,
      max(case when regexp_contains(upper(trim(coalesce(nullif(trim(opst_advertiser_override_nm),''), nullif(trim(fwa_programmatic_advertiser_nm),''), ''))), r'^(MULTI-ADVERTISER|MULTIPLE CLIENTS|PROGRAMMATIC - ANY ADVERTISER)$')
           then concat('Multi: ', coalesce(nullif(trim(agency_nm_sfdc),''), 'Unknown agency'))
           else coalesce(nullif(trim(opst_advertiser_override_nm),''), nullif(trim(fwa_programmatic_advertiser_nm),'')) end) as d_advertiser,
      max(coalesce(nullif(trim(programmatic_ae_nm),''), nullif(trim(direct_sales_ae_nm),''))) as d_ae,
      max(nullif(trim(agency_nm_sfdc),'')) as d_agency,
      max(nullif(trim(marketplace),'')) as d_marketplace,
      max(nullif(trim(HoldCoMajor),'')) as d_holdco,
      external_deal_id,
      case when external_deal_id LIKE ('%BET-%') then 'BET'
      else 'non BET' end as BET_flag,
      row_number() over (order by external_deal_id) as d_id,
      sum(case when extract(month from fwa_event_dt) = extract(month from date_trunc(current_date("America/Los_Angeles")-1,quarter)) then revenue else 0 end) as month1_delivery,
      sum(case when extract(month from fwa_event_dt) = extract(month from date_trunc(current_date("America/Los_Angeles")-1,quarter))+1 then revenue else 0 end) as month2_delivery,
      sum(case when extract(month from fwa_event_dt) = extract(month from date_trunc(current_date("America/Los_Angeles")-1,quarter))+2 then revenue else 0 end) as month3_delivery,
      sum(case when fwa_event_dt between current_date("America/Los_Angeles")-7 and current_date("America/Los_Angeles")-1 then revenue else 0 end)/7 as l7_day_rev,
      from `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8`
      where fwa_event_dt between date_trunc(current_date("America/Los_Angeles")-1,quarter) and date_sub(date_add(date_trunc(current_date("America/Los_Angeles")-1,quarter), INTERVAL 1 quarter), INTERVAL 1 day)
      and transaction_type = 'PMP'
      and distribution_entity_3 <> 'MaxPreps'
      group by all
      order by 4 desc),
    calc_dates
    as
    (
      select 
      extract(year from current_date("America/Los_Angeles"))*100+extract(quarter from current_date("America/Los_Angeles")-1) as current_quarter_id,
      extract(year from current_date("America/Los_Angeles"))*100+extract(month from date_trunc(current_date("America/Los_Angeles")-1, quarter)) as month1_id,
      extract(year from current_date("America/Los_Angeles"))*100+extract(month from date_trunc(current_date("America/Los_Angeles")-1, quarter)+1)+1 as month2_id,
      extract(year from current_date("America/Los_Angeles"))*100+extract(month from date_trunc(current_date("America/Los_Angeles")-1, quarter)+2)+2 as month3_id
    ),
    future_month_sf
    as(
      WITH exclude_canceled as (
        SELECT
        opportunity_id_nbr
        FROM `i-digital-adsales-prod.dw_vw.sfdc_opportunity`
        where true
        and fiscal_year >= 2025
        and transaction_type_desc = 'PMP'
        and current_ind = TRUE
        and probability_pct = 0
        and forecasted_amt > 0
        and forecast_catgry_desc = 'Omitted'
      )
      select 
      case when programmatic_deal_id = 'Tatari - MPP' then 'Tatari MPP'
      when t.opportunity_id_nbr IN ('006UV00000ItVNNYA3', '006UV00000Itdj7YAB') then 'Dentsu MPP'
      else programmatic_deal_id end as programmatic_deal_id,
      case when t.opportunity_id_nbr = '006UV00000HdpNSYAZ' then 'Tatari MPP'
      when t.opportunity_id_nbr IN ('006UV00000ItVNNYA3', '006UV00000Itdj7YAB') then 'Dentsu MPP'
      else t.opportunity_id_nbr end as opportunity_id_nbr,
      case when t.opportunity_id_nbr = '006UV00000HdpNSYAZ' then 'Tatari MPP'
      when t.opportunity_id_nbr IN ('006UV00000ItVNNYA3', '006UV00000Itdj7YAB') then 'Dentsu MPP'
      else t.opportunity_nm end as opportunity_nm,
      case when upper(trim(advertiser_nm_sfdc)) in ('MULTI-ADVERTISER','PROGRAMMATIC - ANY ADVERTISER','MULTIPLE CLIENTS') then concat('Multi: ',coalesce(agency_nm_sfdc,'Unknown agency'))
      else advertiser_nm_sfdc end as advertiser_nm_sfdc,
      max(programmatic_ae_nm) as ae_nm,
      max(agency_nm_sfdc) as agency_nm_sfdc,
      max(marketplace) as marketplace,
      max(product_nm) as product_nm,
      max(mapped_holding_company_level_5) as holdco,
      sum(case when year_month_id = (select month1_id from calc_dates) then visible_weighted else 0 end) as month1_sf_forecast,
      sum(case when year_month_id = (select month2_id from calc_dates) then visible_weighted else 0 end) as month2_sf_forecast,
      sum(case when year_month_id = (select month3_id from calc_dates) then visible_weighted else 0 end) as month3_sf_forecast
      from `i-dss-central-data.dw_yield.VPMP_dailytracker_4` t
      left join exclude_canceled e on t.opportunity_id_nbr = e.opportunity_id_nbr
      where
      year_quarter_id = (select current_quarter_id from calc_dates)
      and e.opportunity_id_nbr is null
      and snap_date = current_date("America/Los_Angeles")
      and transaction_type = 'PMP'
      and sold_type LIKE ('Direct%')
      and product_platform = 'Video'
      group by all
      order by 5 desc
    ),
    sf_latest
    as(
      select max(snap_date) as d
      from `i-dss-central-data.dw_yield.VPMP_dailytracker_4`
      where snap_date >= date_sub(current_date("America/Los_Angeles"), interval 7 day)
    ),
    tracker_rows
    as(
      select
      opportunity_id_nbr,
      upper(trim(programmatic_deal_id)) as deal_key,
      opportunity_nm,
      case when upper(trim(advertiser_nm_sfdc)) in ('MULTI-ADVERTISER','PROGRAMMATIC - ANY ADVERTISER','MULTIPLE CLIENTS') then concat('Multi: ',coalesce(agency_nm_sfdc,'Unknown agency'))
      else advertiser_nm_sfdc end as advertiser_nm_sfdc,
      coalesce(programmatic_ae_nm, direct_sales_ae_nm) as ae_nm,
      agency_nm_sfdc,
      marketplace,
      product_nm,
      mapped_holding_company_level_5 as holdco
      from `i-dss-central-data.dw_yield.VPMP_dailytracker_4`
      where snap_date = (select d from sf_latest)
      and transaction_type = 'PMP'
    ),
    opp_attrs
    as(
      select opportunity_id_nbr,
      max(opportunity_nm) as opportunity_nm, max(advertiser_nm_sfdc) as advertiser_nm_sfdc, max(ae_nm) as ae_nm,
      max(agency_nm_sfdc) as agency_nm_sfdc, max(marketplace) as marketplace, max(product_nm) as product_nm, max(holdco) as holdco
      from tracker_rows
      where opportunity_id_nbr is not null
      group by all
    ),
    deal_attrs
    as(
      select deal_key,
      max(opportunity_nm) as opportunity_nm, max(advertiser_nm_sfdc) as advertiser_nm_sfdc, max(ae_nm) as ae_nm,
      max(agency_nm_sfdc) as agency_nm_sfdc, max(marketplace) as marketplace, max(product_nm) as product_nm, max(holdco) as holdco
      from tracker_rows
      where deal_key is not null
      group by all
    ),
    dj
    as(
    select
    d.d_id, d.external_deal_id, d.opportunity_id_nbr, d.opportunity_nm as d_opp_nm,
    d.d_advertiser, d.d_ae, d.d_agency, d.d_marketplace, d.d_holdco,
    d.month1_delivery, d.month2_delivery, d.month3_delivery, d.l7_day_rev,
    f.opportunity_nm as f_opp_nm, f.advertiser_nm_sfdc as f_adv, f.ae_nm as f_ae, f.agency_nm_sfdc as f_agency, f.marketplace as f_mkt, f.product_nm as f_prod, f.holdco as f_holdco,
    f.month1_sf_forecast, f.month2_sf_forecast, f.month3_sf_forecast,
    oa.opportunity_nm as oa_opp_nm, oa.advertiser_nm_sfdc as oa_adv, oa.ae_nm as oa_ae, oa.agency_nm_sfdc as oa_agency, oa.marketplace as oa_mkt, oa.product_nm as oa_prod, oa.holdco as oa_holdco,
    da.opportunity_nm as da_opp_nm, da.advertiser_nm_sfdc as da_adv, da.ae_nm as da_ae, da.agency_nm_sfdc as da_agency, da.marketplace as da_mkt, da.product_nm as da_prod, da.holdco as da_holdco,
    row_number() over (partition by d.d_id order by coalesce(f.month1_sf_forecast,0)+coalesce(f.month2_sf_forecast,0)+coalesce(f.month3_sf_forecast,0) desc, f.advertiser_nm_sfdc) as rn
    from opp_delivery d
    left join future_month_sf f
    on 
    case 
    when d.opportunity_id_nbr is null then upper(d.external_deal_id) = upper(f.programmatic_deal_id)
    when d.external_deal_id = f.programmatic_deal_id then d.external_deal_id = f.programmatic_deal_id
    else d.opportunity_id_nbr = f.opportunity_id_nbr end
    left join opp_attrs oa on d.opportunity_id_nbr = oa.opportunity_id_nbr
    left join deal_attrs da on upper(trim(d.external_deal_id)) = da.deal_key
    where d.BET_flag = 'non BET'
    ),
    final_agg
    as(
    select 
    upper(external_deal_id) as external_deal_id,
    opportunity_id_nbr,
    coalesce(d_opp_nm, f_opp_nm, oa_opp_nm, da_opp_nm, external_deal_id) as opportunity_nm,
    case when external_deal_id = 'Tatari MPP' then 'Tatari MPP'
    when external_deal_id = 'Dentsu MPP' then 'Dentsu MPP'
    else coalesce(f_adv, oa_adv, da_adv, d_advertiser, 'Unmapped') end as advertiser_nm_sfdc,
    coalesce(f_ae, oa_ae, da_ae, d_ae, 'Unassigned') as ae_nm,
    coalesce(f_agency, oa_agency, da_agency, d_agency, 'Unknown') as agency_nm_sfdc,
    coalesce(f_mkt, oa_mkt, da_mkt, d_marketplace, 'Unknown') as marketplace,
    coalesce(f_prod, oa_prod, da_prod, 'Unknown') as product_nm,
    coalesce(f_holdco, oa_holdco, da_holdco, d_holdco, 'Unknown') as holdco,
    sum(if(rn = 1, month1_delivery, 0)) as month1_delivery,
    sum(if(rn = 1, month2_delivery, 0)) as month2_delivery,
    sum(if(rn = 1, month3_delivery, 0)) as month3_delivery,
    sum(if(rn = 1, month1_delivery + month2_delivery + month3_delivery, 0)) as full_q_delivery,
    sum(if(rn = 1, l7_day_rev, 0)) as l7_day_rev,
    sum(month1_sf_forecast) as month1_sf_forecast,
    sum(month2_sf_forecast) as month2_sf_forecast,
    sum(month3_sf_forecast) as month3_sf_forecast,
    sum(month1_sf_forecast) + sum(month2_sf_forecast) + sum(month3_sf_forecast) as full_q_forecast
    from dj
    group by all
    order by 9 desc),
    multiple_opps
    as(
      select opportunity_id_nbr,
      count(external_deal_id) as deal_count
      from final_agg
      where opportunity_id_nbr is not null
      group by all
      order by 2 desc
    )
    SELECT 
    external_deal_id,
    opportunity_id_nbr,
    opportunity_nm,
    advertiser_nm_sfdc,
    ae_nm,
    agency_nm_sfdc,
    marketplace,
    product_nm,
    holdco,
    sum(month1_delivery) as month1_delivery,
    sum(month2_delivery) as month2_delivery,
    sum(month3_delivery) as month3_delivery,
    sum(full_q_delivery) as full_q_delivery,
    sum(l7_day_rev) as l7_day_rev,
    sum(case when opp_rank=2 and advertiser_nm_sfdc = 'Henkel LTDA' then month1_sf_forecast when opp_rank >1 then 0 else month1_sf_forecast end) as month1_sf_forecast,
    sum(case when opp_rank=2 and advertiser_nm_sfdc = 'Henkel LTDA' then month2_sf_forecast when opp_rank >1 then 0 else month2_sf_forecast end) as month2_sf_forecast,
    sum(case when opp_rank=2 and advertiser_nm_sfdc = 'Henkel LTDA' then month3_sf_forecast when opp_rank >1 then 0 else month3_sf_forecast end) as month3_sf_forecast,
    sum(case when opp_rank=2 and advertiser_nm_sfdc = 'Henkel LTDA' then full_q_forecast when opp_rank >1 then 0 else full_q_forecast end) as full_q_forecast
    from(
      select *,
      RANK() OVER (PARTITION BY opportunity_id_nbr ORDER BY full_q_delivery DESC) AS opp_rank
      from final_agg
      where opportunity_id_nbr IN (select opportunity_id_nbr from multiple_opps where deal_count>1 group by all)
      group by all
      )
    group by all
    UNION ALL
    select *
    from final_agg
    where (opportunity_id_nbr NOT IN (select opportunity_id_nbr from multiple_opps where deal_count>1 group by all)
    OR opportunity_id_nbr is null)
    group by all
    UNION ALL
    select 
    upper(programmatic_deal_id) as external_deal_id,
    opportunity_id_nbr,
    coalesce(opportunity_nm, upper(programmatic_deal_id)) as opportunity_nm,
    coalesce(advertiser_nm_sfdc, 'Unmapped') as advertiser_nm_sfdc,
    coalesce(ae_nm, 'Unassigned') as ae_nm,
    coalesce(agency_nm_sfdc, 'Unknown') as agency_nm_sfdc,
    coalesce(marketplace, 'Unknown') as marketplace,
    coalesce(product_nm, 'Unknown') as product_nm,
    coalesce(holdco, 'Unknown') as holdco,
    0 as july_delivery,
    0 as aug_delivery,
    0 as sept_delivery,
    0 as q3_delivery,
    0 as l7_day_rev,
    sum(month1_sf_forecast) as month1_sf_forecast,
    sum(month2_sf_forecast) as month2_sf_forecast,
    sum(month3_sf_forecast) as month3_sf_forecast,
    sum(month1_sf_forecast) + sum(month2_sf_forecast) + sum(month3_sf_forecast) as full_q_forecast
    from future_month_sf
    where upper(programmatic_deal_id) NOT IN (select upper(external_deal_id) from final_agg where external_deal_id is not null group by all)
    and programmatic_deal_id != 'Tatari - MPP'
    and programmatic_deal_id != 'Dentsu MPP'
    group by all
  )
  WHERE external_deal_id IS NOT NULL
  GROUP BY k
),
del AS (
  SELECT UPPER(TRIM(external_deal_id)) AS k,
    ANY_VALUE(external_deal_id) AS deal_id, ANY_VALUE(deal_name) AS deal_name,
    ANY_VALUE(NULLIF(TRIM(account_nm), '')) AS account_nm,
    ANY_VALUE(NULLIF(TRIM(programmatic_ae_nm), '')) AS prog_ae,
    ANY_VALUE(NULLIF(TRIM(agency_nm_sfdc), '')) AS agency,
    ANY_VALUE(NULLIF(TRIM(HoldCoMajor), '')) AS holdco,
    ANY_VALUE(NULLIF(TRIM(marketplace), '')) AS mkt,
    ANY_VALUE(NULLIF(TRIM(sold_type), '')) AS sold_type,
    ANY_VALUE(CASE
      WHEN REGEXP_CONTAINS(account_nm, r'BetMGM') THEN
        CASE WHEN sold_type = 'Direct Response' THEN 'Performance' WHEN political_flag = TRUE THEN 'Political' WHEN local_flag = TRUE THEN 'Local' ELSE 'National' END
      WHEN REGEXP_CONTAINS(deal_name, r'BET') THEN 'BET'
      WHEN REGEXP_CONTAINS(fwa_external_deal_id, r'BET') THEN 'BET'
      WHEN sold_type = 'Direct Response' THEN 'Performance'
      WHEN political_flag = TRUE THEN 'Political'
      WHEN local_flag = TRUE THEN 'Local'
      ELSE 'National' END) AS seg,
    ANY_VALUE(CASE
      WHEN (UPPER(fwa_global_advertiser_nms) LIKE '%PROCTER%' OR UPPER(account_nm) LIKE '%PROCTER%' OR UPPER(account_nm) LIKE '%P&G%') AND political_flag = FALSE THEN 'P&G'
      WHEN political_flag = TRUE THEN 'Political'
      WHEN LOWER(deal_name) LIKE '%paramount fast%' THEN 'FAST'
      WHEN marketplace = 'Scatter' THEN 'Scatter'
      WHEN marketplace LIKE 'Upfront%' OR UPPER(CAST(sfdc_pmp_endeavor_ind AS STRING)) = 'TRUE' THEN 'Upfront'
      ELSE 'Other' END) AS bkt,
    SUM(revenue) AS qtd,
    SUM(IF(fwa_event_dt > DATE_SUB(data_thru, INTERVAL 7 DAY), revenue, 0)) / 7.0 AS l7,
    SUM(IF(DATE_DIFF(fwa_event_dt, q_start, MONTH) = 0, revenue, 0)) AS m1,
    SUM(IF(DATE_DIFF(fwa_event_dt, q_start, MONTH) = 1, revenue, 0)) AS m2,
    SUM(IF(DATE_DIFF(fwa_event_dt, q_start, MONTH) = 2, revenue, 0)) AS m3
  FROM `i-dss-central-data.dw_yield.VCBS_PMP_Daily_yield8_GDSversion2`
  WHERE fwa_event_dt BETWEEN q_start AND data_thru AND revenue > 0 AND transaction_type = 'PMP' AND external_deal_id IS NOT NULL
  GROUP BY k
),
am AS (
  SELECT opportunity_id_nbr, ANY_VALUE(NULLIF(TRIM(associated_am_nm), '')) AS am, ANY_VALUE(NULLIF(TRIM(opp_owner_nm), '')) AS owner
  FROM `i-dss-central-data.dw_yield.VCBS_pipeline_daily`
  WHERE day_dt = (SELECT MAX(day_dt) FROM `i-dss-central-data.dw_yield.VCBS_pipeline_daily` WHERE day_dt >= DATE_SUB(data_thru, INTERVAL 10 DAY)) AND year_quarter_id = q_id
  GROUP BY opportunity_id_nbr
)
SELECT
  COALESCE(NULLIF(TRIM(pa.a.advertiser_nm_sfdc), ''), d.account_nm, 'Unmapped') AS adv,
  COALESCE(NULLIF(TRIM(pa.a.ae_nm), ''), d.prog_ae, 'Unassigned') AS ae,
  COALESCE(am.am, 'Unassigned') AS am,
  COALESCE(am.owner, 'Unassigned') AS owner,
  COALESCE(NULLIF(TRIM(pa.a.agency_nm_sfdc), ''), d.agency, 'Unknown') AS agency,
  COALESCE(NULLIF(TRIM(pa.a.holdco), ''), d.holdco, 'Unknown') AS holdco,
  COALESCE(NULLIF(TRIM(pa.a.marketplace), ''), d.mkt, 'Unknown') AS mkt,
  COALESCE(d.sold_type, 'Unknown') AS sold,
  COALESCE(d.seg, 'Unclassified') AS seg,
  COALESCE(d.bkt, 'Unclassified') AS bkt,
  COALESCE(pa.a.external_deal_id, d.deal_id) AS deal,
  COALESCE(NULLIF(TRIM(pa.a.opportunity_nm), ''), d.deal_name) AS opp,
  IF(IFNULL(TRIM(pa.a.opportunity_id_nbr), '') = '', 0, 1) AS has_opp,
  -- where each attribute came from: 0 = Salesforce, 1 = delivery table backfill, 2 = still unknown (base-3 digits: adv, ae, agency, holdco, mkt)
  IF(IFNULL(TRIM(pa.a.advertiser_nm_sfdc), '') != '', 0, IF(d.account_nm IS NOT NULL, 1, 2))
  + 3 * IF(IFNULL(TRIM(pa.a.ae_nm), '') != '', 0, IF(d.prog_ae IS NOT NULL, 1, 2))
  + 9 * IF(IFNULL(TRIM(pa.a.agency_nm_sfdc), '') != '', 0, IF(d.agency IS NOT NULL, 1, 2))
  + 27 * IF(IFNULL(TRIM(pa.a.holdco), '') != '', 0, IF(d.holdco IS NOT NULL, 1, 2))
  + 81 * IF(IFNULL(TRIM(pa.a.marketplace), '') != '', 0, IF(d.mkt IS NOT NULL, 1, 2)) AS src,
  ROUND(IFNULL(d.qtd, 0)) AS qtd, ROUND(IFNULL(d.l7, 0)) AS l7,
  ROUND(IFNULL(d.m1, 0)) AS m1, ROUND(IFNULL(d.m2, 0)) AS m2, ROUND(IFNULL(d.m3, 0)) AS m3,
  ROUND(IFNULL(pa.pqtd, 0)) AS pqtd,
  ROUND(IFNULL(pa.fc, 0)) AS fc, ROUND(IFNULL(pa.f1, 0)) AS f1, ROUND(IFNULL(pa.f2, 0)) AS f2, ROUND(IFNULL(pa.f3, 0)) AS f3,
  IFNULL(pa.pace_rows, 0) AS pace_rows
FROM pace pa
FULL OUTER JOIN del d ON pa.k = d.k
LEFT JOIN am ON pa.a.opportunity_id_nbr = am.opportunity_id_nbr
WHERE IFNULL(d.qtd, 0) != 0 OR IFNULL(pa.fc, 0) != 0 OR IFNULL(d.l7, 0) != 0
ORDER BY IFNULL(pa.fc, 0) + IFNULL(d.qtd, 0) DESC;