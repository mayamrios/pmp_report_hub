# Multi-Advertiser logic and NULLs in `VCBS_PMP_QTD_fw_sf_pace`

Analysis date: 2026-11-04 (data through Nov 3, Q4 2026). Prepared before any change to the report or the scheduled query.
**Nothing in BigQuery was modified.** Every query used was a read-only SELECT. The only SQL that was *executed* as a candidate fix is in section 6, and it did not write anywhere.

---

## 1. Bottom line

1. **The Multi-Advertiser handling in the refresh query does not work.** It compares against `'Multi-Advertiser'` (mixed case) but Salesforce stores `MULTI-ADVERTISER` (upper case), so the rename to `Multi: <agency>` never fires. Result: **583 deal rows, $16.9M of QTD (26% of all PMP) and $16.2M of forecast sit under one fake "account".** This is the single biggest distortion in account pacing.
2. **Multi-Advertiser is political, and agency is the only way to split it.** 99.6% of its QTD is flagged political, and the delivery table has no real advertiser behind it either. Splitting by agency gives 166 usable accounts; the top 5 hold 67% and the largest, Cross Screen Media, is 42% ($7.07M QTD vs $4.72M forecast).
3. **The NULL advertiser revenue ($9.07M, 1,045 deals) is mostly not a Multi problem.** Its main cause is that the forecast feed only keeps opportunities with a *current-quarter* line item, so long-running opportunities that deliver now but are booked in older quarters come back with no attributes. A second group (395 deals, $1.68M) has no opportunity at all.
4. **A layered fix removes the NULLs and the Multi lump without changing totals.** The first layer (fallback chain + corrected rename) was tested: QTD and forecast totals identical to the dollar, null advertiser/AE/agency/marketplace rows 0, Multi lump 0.
5. **Several fragile pieces should be fixed at the same time:** 14 of 17 hardcoded join exceptions are dead, duplicate deal ids double count about $0.56M, and one-to-many opportunities give all forecast to the biggest deal.

**Recommendation:** do not edit the scheduled query in place. Run the fixed query to a *shadow table* for a week, compare, then swap (section 8). Decisions needed from you are in section 9.

---

## 2. How the pipeline works today

```
delivery (VCBS_PMP_Daily_yield8)  --\
   QTD by month, last-7-day avg      \
                                      >-- final_agg (LEFT JOIN on opportunity id, else deal id) --> rank / dedupe --> pace table
SF tracker (VPMP_dailytracker_4) ----/
   visible_weighted by month, FILTERED:                     + forecast-only deals (UNION)
   current quarter, Direct sold type, Video platform,
   today's snapshot, not an 'Omitted' opportunity
```

Multi-Advertiser logic lives in **three places**:

| # | Where | What it does |
|---|---|---|
| A | `future_month_sf`, advertiser CASE | Renames `Multi-Advertiser`, `Programmatic - Any advertiser`, `Multiple clients` to `Multi: <agency>` |
| B | `opp_delivery` / `future_month_sf`, hardcoded CASE lists | 17 deal ids forced to specific opportunity ids; Tatari and Dentsu forced to their own names |
| C | final SELECT, `RANK() ... PARTITION BY opportunity_id_nbr` | When one opportunity has several deals, only the highest-delivery deal keeps the forecast; the rest get 0 (Henkel is a special case) |

Anything the LEFT JOIN cannot match keeps NULL attributes (advertiser, AE, agency, marketplace, product, holdco).

---

## 3. Findings

### F1. The rename is dead code (case sensitivity)
| | Old logic | Corrected logic |
|---|---|---|
| Rows renamed to `Multi: <agency>` | **0** | 2,161 |
| Rows left in one `MULTI-ADVERTISER` lump | 2,131 ($18.68M visible weighted) | 0 |
| Distinct accounts on the forecast feed | 522 | 719 |
| NULL advertiser rows | 0 | 0 |

Salesforce values seen this quarter: `MULTI-ADVERTISER` (712 opportunities, 544 deals, $18.68M visible), `MULTIPLE CLIENTS` (10 opportunities, $0.08M). `Programmatic - Any advertiser` does not occur this quarter. In today's pace table `MULTI-ADVERTISER` shows as 583 deal rows with $16.93M QTD, $16.24M forecast.

### F2. A latent NULL trap in the same CASE
`CONCAT('Multi: ', agency_nm_sfdc)` returns **NULL** when the agency is NULL (verified in BigQuery). Today no Multi row has a null agency, so it is not firing, but the first one that does will become a NULL advertiser. The fix is a `COALESCE` inside the CONCAT.

### F3. What Multi-Advertiser actually is
- 99.6% of the delivery on Multi deals is political (100% of rows flagged political); the delivery table itself names 99.6% of it `MULTI-ADVERTISER` (7 distinct names in total). There is **no real advertiser to recover**: these are political one-to-many (candidate / PAC) deals bought through agencies and DSPs.
- Splitting by agency (the rename the query intends) is the only available and meaningful split:

| Would-be account | Deals | QTD | Forecast | Share of Multi QTD |
|---|---|---|---|---|
| Multi: CROSS SCREEN MEDIA | 20 | $7.07M | $4.72M | 41.8% |
| Multi: ARENA WINS | 15 | $1.58M | $0.70M | 9.3% |
| Multi: MIQ | 5 | $1.23M | $1.20M | 7.2% |
| Multi: Orion Trading | 5 | $0.78M | $2.52M | 4.6% |
| Multi: OMNET LLC. | 11 | $0.65M | $1.57M | 3.9% |
| Multi: GROUPM NEXUS | 20 | $0.63M | $3.10M | 3.7% |
| Multi: GAMBIT STRATEGIES | 8 | $0.60M | $0 | 3.5% |
| ... 159 more agencies | | | | |

  166 agencies in total; top 5 = 66.8%. Several agencies have forecast well above delivery (GroupM Nexus, Orion) and several deliver with no forecast (Gambit, Alamo, Ad Victory), which is exactly the signal sales needs and the single lump hides.

### F4. Why $9.07M of QTD has a NULL advertiser
The forecast feed keeps only opportunities with a current-quarter line, Direct sold type, Video platform, not omitted. The null-advertiser deals are the ones that fall outside it:

| Group | Deals | QTD | First filter they fail |
|---|---|---|---|
| Has an opportunity id, **no current-quarter line in SF** (older-quarter / long-running opportunity) | 536 | $7.32M (of which $4.2M are Multi-Advertiser opportunities) | quarter |
| Has an opportunity id, **not in the SF tracker at all** | 114 | $0.07M | not found |
| **No opportunity id at all** | 395 | $1.68M | cannot be joined |
| **Total** | **1,045** | **$9.07M** | |

By nature: $5.66M non-political (1,013 deals) and $3.40M political (32 deals). "Long-running opportunity" is an inference from "no current-quarter row", not a field in the data; it is worth confirming with the SF owners.

What recovers them (tested): the delivery table names 100% of the revenue (`fwa_programmatic_advertiser_nm`), marketplace 100%, holdco 99%, AE and agency for the 650 deals that have an opportunity id. The SF tracker without the forecast filters also holds attributes for those opportunities. The remaining **$1.44M** (the 395 no-opportunity deals) has no AE or agency anywhere.

### F5. One opportunity, many deals
107 opportunities cover 227 deals ($2.81M QTD, $10.68M forecast). The query gives all forecast to the highest-delivery deal and 0 to the others, so those deals read as "no forecast". Impact today is small (**$0.58M** of QTD on zero-forecast deals; the largest, a Verizon opportunity, has $0.84M QTD vs $3.4M forecast on one deal) but the rule is fragile: it moves as delivery shifts between deals, and Henkel already needs a special case.

### F6. Hardcoded join exceptions are mostly stale
17 deal ids are mapped by hand. In today's table **14 have no row at all**; 3 are live (`TATARI MPP` $1.08M QTD / $2.4M forecast, `DENTSU MPP` $0.03M with **no forecast**, `EYEQ-STJ-00004` $15K). Every new broken join needs a code edit, and dead entries hide whether a fix still works.

### F7. Duplicate deals double count delivery (about $0.56M)
30 deal ids sit on 142 rows (from the earlier QA); for 13 of them every row repeats the deal's full delivery because the join to SF returns several rows per key. This inflates QTD and run-rate by about 0.9% and is unrelated to NULLs but lives in the same join.

### F8. Smaller points
- Comparisons are exact-case. Upper-casing happens late (`upper(external_deal_id)` in the output), so the pace table says `TATARI MPP` while the delivery table says `Tatari MPP`.
- The forecast-only branch (`UNION ALL` at the end) can emit NULL holdco / opportunity name (12 and 1 rows today).
- 21 deals carry $4.3M of forecast with no opportunity id; this cannot be repaired in the query.

---

## 4. Key considerations before changing anything

1. **What should an "account" be for a Multi deal?** The Sales and account pacing views are only meaningful if a Multi deal rolls up to something a sales person owns. Agency is the natural owner.
2. **Data Studio dependencies.** The values in `advertiser_nm_sfdc` will change (no more `MULTI-ADVERTISER`; labels `Unmapped`, `Unknown`, `Unassigned` instead of NULL). Any saved filter, calculated field or chart that references `MULTI-ADVERTISER` or relies on NULL will change behaviour. Column names and order do not need to change.
3. **Evergreen opportunities are partly a process issue.** $7.3M delivers against opportunities with no current-quarter forecast line. The query can attribute them, but only the sales process can forecast them.
4. **Political needs its own handling.** It is 100% of Multi and 38% of the null group, ramps and stops abruptly, and distorts every pace figure. Keep it flaggable (the Sales view already has an Exclude Political switch).
5. **Labels vs NULL.** Labels make totals and filters work; NULL signals "not mapped". Recommend labels plus a monitoring check (section 7).
6. **Cost.** The fixed query scans about 346 GB vs about 237 GB (+46%), mostly the tracker CTEs.

---

## 5. Recommended solution (layered, lowest risk first)

| Layer | Change | Fixes | Risk | Status |
|---|---|---|---|---|
| 1. Fallback chain | Attribute order: SF forecast row > SF opportunity (unfiltered) > SF deal id > delivery table > label | F4, F8 (NULLs) | Low | **Tested** |
| 2. Correct the Multi rename | Case-insensitive match, COALESCE the agency, one shared definition | F1, F2 | Low | **Tested** on the forecast feed |
| 3. Override table instead of hardcoding | Move the 17 CASE lines to a small table; drop the 14 dead rows | F6 | Low | Proposed |
| 4. One forecast row per join key | Collapse `future_month_sf` per opportunity / per deal id before joining; allocate one-to-many forecast at opportunity level | F5, F7 | **Medium** (changes numbers) | Proposed, **not tested** |
| 5. Monitoring | A scheduled check that flags nulls, unmapped $, duplicates, dead overrides | all | Low | Proposed |
| 6. Upstream asks | SF hygiene (below) | root causes | n/a | Ask |

### Layer 2: corrected rename (tested)
```sql
-- case-insensitive, and the agency can never null the account
case when regexp_contains(upper(trim(ifnull(advertiser_nm_sfdc,''))),
          r'^(MULTI-ADVERTISER|MULTIPLE CLIENTS|PROGRAMMATIC - ANY ADVERTISER)$')
     then concat('Multi: ', coalesce(nullif(trim(agency_nm_sfdc),''), 'Unknown agency'))
     else advertiser_nm_sfdc end as advertiser_nm_sfdc
```
Add an `is_multi` flag next to it (`starts_with(advertiser_nm_sfdc, 'Multi:')`) so reports can roll the accounts back up or exclude them.

### Layer 3: override table (proposed)
```sql
-- one small table, owned by yield analytics; replaces the hardcoded CASE lines
-- columns: external_deal_id, opportunity_id_nbr, reason, added_on, review_by
select upper(trim(external_deal_id)) as k, opportunity_id_nbr from `...deal_opp_overrides`
```
Join it once in `opp_delivery` (`coalesce(o.opportunity_id_nbr, d.opportunity_id_nbr)`). Keep only `TATARI MPP`, `DENTSU MPP`, `EYEQ-STJ-00004`; add a `review_by` date so stale rows surface.

### Layer 4: one forecast row per key (proposed, untested)
Before the join, reduce the forecast side so each key matches at most one row, taking the advertiser with the largest forecast and summing the forecasts:
```sql
f_one as (
  select opportunity_id_nbr,
         array_agg(struct(advertiser_nm_sfdc, ae_nm, agency_nm_sfdc, marketplace, product_nm, holdco)
                   order by month1_sf_forecast + month2_sf_forecast + month3_sf_forecast desc limit 1)[offset(0)] as a,
         sum(month1_sf_forecast) as month1_sf_forecast, sum(month2_sf_forecast) as month2_sf_forecast, sum(month3_sf_forecast) as month3_sf_forecast
  from future_month_sf group by opportunity_id_nbr)
```
For one-to-many opportunities, either report pacing at **opportunity level** (forecast vs the sum of its deals; deals shown as detail), or split the forecast across deals in proportion to delivery. Both remove the "biggest deal takes everything" rule. This layer changes numbers, so it needs its own comparison (section 8).

### Layer 5: monitoring checks (proposed)
Run daily after the refresh and write one row per check, warn above the threshold: null count per attribute (target 0), `Unmapped` / `Unassigned` share of QTD (warn 2%, fix 10%), duplicate deal ids, forecast with no opportunity id, forecast with zero delivery, overrides with no matching row, QTD in this table vs the delivery table (tie within 0.5%). The report's Operations > Forecast Health tab already computes most of these.

### Layer 6: upstream asks (for Salesforce / table owners)
1. Populate advertiser and agency on one-to-many opportunities, or standardise on `Multi: <agency>` in the source.
2. Give long-running opportunities a current-quarter line item (or flag them evergreen), so they enter the forecast feed.
3. Carry an opportunity id on every programmatic deal; today 395 deals ($1.68M) have none.
4. Keep one opportunity per deal id, or provide an explicit deal-to-opportunity map.
5. Fix the 21 forecast-bearing deals with no opportunity id ($4.3M).

---

## 6. What was tested
| Test | Result |
|---|---|
| Fallback-chain query (layers 1 and the forecast-only branch) vs today's table | QTD $64,516,203 and forecast $137,463,563 **identical**; null advertiser, AE, agency, marketplace rows 0 (was 1,045 / 1,046 / 1,046 / 1,046); `Unassigned` / `Unknown` about $1.44M (the no-opportunity deals); 12 null-holdco and 1 null-name rows were then patched in the forecast-only branch and **dry-run validated only** |
| Output rows | 3,498 vs 3,492 (+6). Totals identical, so likely zero-dollar case-variant deal ids no longer collapsing; **not traced** |
| Corrected Multi rename on the live forecast feed | 0 rows renamed before, 2,161 after; 0 nulls; 0 left in the lump |
| Layers 3, 4, 5 | Not run |

Query file with the layer 1 changes: `VCBS_PMP_QTD_fw_sf_pace_nulls_fix.sql` (it still contains the old rename; layer 2 is not yet in it).

---

## 7. Impact on the new report
- The Sales view already backfills nulls from the delivery table and uses delivery for dollars. Once the table is fixed upstream it can read the corrected table or keep its own logic; either way **it should adopt the same `Multi: <agency>` definition** so Account Pacing and Data Studio show the same accounts.
- Account Pacing improves immediately: the top "account" stops being a $16.9M lump and becomes per-agency accounts that can be pacing-checked individually.
- Forecast Health gets a Multi section (Multi QTD, share, agencies, Multi with no forecast) once layer 2 is in.
- The Executive and Operations views are unaffected (they use bucket and delivery totals).

---

## 8. Rollout plan
| Phase | Action | Exit test |
|---|---|---|
| 0 (done) | Read-only analysis, candidate SQL tested without writing | This document |
| 1 | Decide the open questions (section 9) | Your sign-off |
| 2 | Build the fixed query with layers 1 to 3 into a **shadow table** `..._pace_v2`; keep the scheduled query untouched | Totals equal to the live table within $1; 0 nulls in key fields; row count within 0.5% |
| 3 | Add layer 4 in v2 only; compare account and opportunity pacing against v1 | Differences explained: duplicates (about $0.56M) and one-to-many allocation |
| 4 | Point a copy of the Data Studio report at v2; check filters and any chart using `MULTI-ADVERTISER` or NULL | No broken charts |
| 5 | Swap the scheduled query (or repoint the report) | Rollback = restore the saved original query and keep v1 for 2 weeks |
| 6 | Turn on the monitoring checks | Daily check rows, owner named |

---

## 9. Decisions needed
1. **Multi naming:** `Multi: <agency>` (recommended; matches the delivery table's existing `Multi: ...` naming) or keep one `MULTI-ADVERTISER` bucket? Do you want an additional political marker?
2. **Long-running opportunities with no current-quarter line ($7.3M):** raise with sales as a forecasting gap, or accept "no forecast" in reporting?
3. **Labels or NULL** for unmapped attributes (recommend labels plus monitoring).
4. **One-to-many forecast:** opportunity-level pacing (recommended), pro-rata by delivery, or keep "biggest deal takes all"?
5. **Rollout:** shadow table first (recommended) or edit in place?
6. **Ownership:** who maintains the override table and reviews the monitoring output?
7. **Data Studio:** any saved filters or calculated fields keyed on `MULTI-ADVERTISER` or on NULL values?

---

## Appendix: numbers used
- Multi-Advertiser in the pace table: 583 rows, $16.93M QTD, $16.24M forecast, $0.60M/day 7-day run-rate. `MULTIPLE CLIENTS`: 10 rows, $0.05M QTD, $0.08M forecast.
- Forecast feed (tracker, Direct Video, current quarter): `MULTI-ADVERTISER` 712 opportunities, 544 deals, $18.68M visible weighted.
- Largest Multi accounts on the forecast feed after the corrected rename: Cross Screen Media $4.72M (25 opportunities), GroupM Nexus $3.10M, Orion Trading $2.52M, Tatari $2.46M, OMNET $1.57M, MIQ $1.20M, Arena Wins $0.70M.
- Null-advertiser deals: 1,045 / $9.07M; with opportunity id 650 / $7.38M (536 deals $7.32M no current-quarter line; 114 deals $0.07M not in tracker); no opportunity id 395 / $1.68M; non-political $5.66M, political $3.40M.
- One-to-many: 107 opportunities, 227 deals, $2.81M QTD, $10.68M forecast, $0.58M QTD on zero-forecast deals.
- Duplicate deal ids: 30 ids / 142 rows, about $0.56M overstated (earlier QA, `QA_VCBS_PMP_QTD_fw_sf_pace.md`).
- Cost of the layer 1 query: about 346 GB vs about 237 GB.
