-- VIEW 6: SF forecast vs delivery by deal (source of the account pacing page; BET and MaxPreps already excluded)
SELECT
  advertiser_nm_sfdc AS adv,
  external_deal_id   AS deal,
  opportunity_nm     AS opp,
  marketplace        AS mkt,
  ae_nm              AS ae,
  ROUND(IFNULL(full_q_delivery, 0), 2) AS qtd,
  ROUND(IFNULL(l7_day_rev, 0), 2)   AS l7,
  ROUND(IFNULL(full_q_forecast, 0), 2) AS fc
FROM `i-dss-central-data.dw_yield.VCBS_PMP_QTD_fw_sf_pace`
WHERE IFNULL(full_q_delivery, 0) <> 0 OR IFNULL(l7_day_rev, 0) <> 0 OR IFNULL(full_q_forecast, 0) <> 0;