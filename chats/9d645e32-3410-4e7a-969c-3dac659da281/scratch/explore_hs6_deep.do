* Deep HS6 exploration: product anatomy, controls sensitivity, heterogeneity, event study, placebo
clear all
set more off
set varabbrev off

local proc "C:\Users\Mayn\.gemini\antigravity\scratch\vietnam-tpu-electronics-research\data\processed"
import delimited using "`proc'\panel_hs85_hs6_monthly.csv", varnames(1) bindquotes(strict) stringcols(1 2 13 16) clear encoding(utf8)

gen byte is_top20 = (lower(top20_usa) == "true")
gen byte is_top30 = (lower(top30_usa) == "true")
gen byte is_top50 = (lower(top50_usa) == "true")
gen byte is_top20_cen = (lower(top20_census) == "true")
gen ym_dt = monthly(ym, "YM")
format ym_dt %tm
encode hs6, gen(id)
xtset id ym_dt

* Check zeros & missing tariff_eff
count
count if customs_value == 0
count if missing(tariff_eff)
count if missing(ln_us_imp_china)
count if missing(ln_us_imp_row)

* Active definitions & solar check
bysort id: egen mean_val_m = mean(customs_value / 1e6)
bysort id: egen n_zero = total(customs_value == 0)
gen byte is_solar = inlist(hs6, "854142", "854143")
gen byte active_1m = (mean_val_m >= 1.0 & !is_solar & !missing(us_exposure_2023))
gen byte active_05m = (mean_val_m >= 0.5 & !is_solar & !missing(us_exposure_2023))
gen byte active_nz1m = (mean_val_m >= 1.0 & n_zero == 0 & !is_solar & !missing(us_exposure_2023))

* Pre/post tariffs & growth per HS6
bysort id: egen tar_pre = mean(cond(ym_dt <= ym(2024, 10), tariff_eff, .))
bysort id: egen tar_25peak = mean(cond(ym_dt >= ym(2025, 4) & ym_dt <= ym(2025, 12), tariff_eff, .))
bysort id: egen tar_26 = mean(cond(ym_dt >= ym(2026, 1), tariff_eff, .))
bysort id: egen val_23 = mean(cond(ym_dt <= ym(2023, 12), customs_value / 1e6, .))
bysort id: egen val_25 = mean(cond(ym_dt >= ym(2025, 4) & ym_dt <= ym(2025, 12), customs_value / 1e6, .))
bysort id: egen val_26 = mean(cond(ym_dt >= ym(2026, 1), customs_value / 1e6, .))
gen double d_tar = tar_25peak - tar_pre
gen double g_25_23 = (val_25 / val_23 - 1) * 100
gen double g_26_23 = (val_26 / val_23 - 1) * 100

* Lagged controls
gen double L_ln_china = L.ln_us_imp_china
gen double L_ln_row   = L.ln_us_imp_row

* Period indicators & DID interactions (Exp = Comtrade us_exposure_2023; ExpSh = Census vn_share_us_imp_2023)
gen byte post_threat = (ym_dt >= ym(2024, 11) & ym_dt <= ym(2025, 3))
gen byte post_ieepa  = (ym_dt >= ym(2025, 4)  & ym_dt <= ym(2025, 12))
gen byte post_2026   = (ym_dt >= ym(2026, 1))
gen byte post_any    = (ym_dt >= ym(2024, 11))

gen double did_thr = us_exposure_2023 * post_threat
gen double did_iee = us_exposure_2023 * post_ieepa
gen double did_26  = us_exposure_2023 * post_2026
gen double did_any = us_exposure_2023 * post_any

gen double did_thr_sh = vn_share_us_imp_2023 * post_threat
gen double did_iee_sh = vn_share_us_imp_2023 * post_ieepa
gen double did_26_sh  = vn_share_us_imp_2023 * post_2026

* --- (a) Top 35 HS6 anatomy ---
preserve
keep if ym == "2024-01"
gsort -mean_val_m
gen str42 short_desc = substr(hs6_desc, 1, 42)
di as text "=== TOP 35 HS6 PRODUCTS BY 2023-2026 MONTHLY MEAN ==="
list hs6 hs4 rank_by_usa_2023 mean_val_m us_exposure_2023 vn_share_us_imp_2023 tar_pre tar_25peak d_tar g_25_23 g_26_23 n_zero short_desc in 1/35, clean noobs
di as text "=== KEY ACTIVE HS6 SUMMARY (G=98 vs G=116) ==="
count if active_1m
count if active_nz1m
count if active_05m
summ d_tar tar_pre tar_25peak us_exposure_2023 vn_share_us_imp_2023 if active_1m, detail
di as text "Check 854142, 854143, 852351, 851762, 851713, 850440:"
list hs6 rank_by_usa_2023 mean_val_m us_exposure_2023 vn_share_us_imp_2023 tar_pre tar_25peak d_tar g_25_23 g_26_23 if inlist(hs6,"854142","854143","852351","851762","851713","850440","854231","854141"), clean noobs
restore

* --- (b) Sample & Control sensitivity matrix ---
di as text "=== CONTROL SENSITIVITY: ACTIVE >= $1M/MO EXCL SOLAR (G=98) ==="
di as text "--- B1: No controls ---"
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
di as text "--- B2: + China only ---"
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet ln_us_imp_china if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
di as text "--- B3: + RoW only ---"
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet ln_us_imp_row if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
di as text "--- B4: + China + RoW ---"
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
di as text "--- B5: + L.China + L.RoW ---"
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet L_ln_china L_ln_row if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
di as text "--- B6: Poisson FE (no tariff_eff in case collinear, + China + RoW) on Excl 852351 (G=97) ---"
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet if active_1m & hs6!="852351", absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet ln_us_imp_china if active_1m & hs6!="852351", absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_1m & hs6!="852351", absorb(id#month_num ym_dt) vce(cluster id) nolog
di as text "--- B7: Active >= $1M/mo zero-free (G=87) + China + RoW ---"
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet if active_nz1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_nz1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
di as text "--- B8: Active >= $0.5M/mo excl solar (G=116) ---"
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet if active_05m, absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_05m, absorb(id#month_num ym_dt) vce(cluster id) nolog
di as text "--- B9: OLS ln(1+X) on G=98 & G=97 excl 852351 (+ China + RoW) ---"
gen double ln_exp1 = ln(1 + customs_value)
reghdfe ln_exp1 did_thr did_iee did_26 tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_1m, absorb(id#month_num ym_dt) vce(cluster id)
reghdfe ln_exp1 did_thr did_iee did_26 tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_1m & hs6!="852351", absorb(id#month_num ym_dt) vce(cluster id)
di as text "--- B10: Census Share Exposure (vn_share_us_imp_2023) on G=98 & G=97 ---"
ppmlhdfe customs_value did_thr_sh did_iee_sh did_26_sh tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_thr_sh did_iee_sh did_26_sh tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_1m & hs6!="852351", absorb(id#month_num ym_dt) vce(cluster id) nolog

* --- Continuous TPU_z lags 0..3 ---
di as text "=== CONTINUOUS TPU LAGS (G=98 & G=97, WITH & WITHOUT CONTROLS) ==="
ppmlhdfe customs_value tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff is_tet if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
ppmlhdfe customs_value tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
ppmlhdfe customs_value tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_1m & hs6!="852351", absorb(id#month_num ym_dt) vce(cluster id) nolog
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3

* --- (c) HS6 Heterogeneity Splits (on G=98 and G=97 excl 852351) ---
di as text "=== HETEROGENEITY SPLITS (ACTIVE >= $1M/MO EXCL SOLAR) ==="
* 1. Exempt/Low tariff jump (d_tar < 0.05) vs Non-Exempt/High tariff jump (d_tar >= 0.05)
di as text "--- C1a: Exempt / Low d_tar (< 5pp), no vs +controls ---"
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet if active_1m & d_tar < 0.05, absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_1m & d_tar < 0.05, absorb(id#month_num ym_dt) vce(cluster id) nolog
di as text "--- C1b: Exempt / Low d_tar (< 5pp) excl 852351, no vs +controls ---"
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_1m & d_tar < 0.05 & hs6!="852351", absorb(id#month_num ym_dt) vce(cluster id) nolog

di as text "--- C2: Non-Exempt (d_tar >= 5pp), no vs +controls ---"
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet if active_1m & d_tar >= 0.05, absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_1m & d_tar >= 0.05, absorb(id#month_num ym_dt) vce(cluster id) nolog

* Median d_tar split
quietly summ d_tar if active_1m & ym == "2024-01", detail
local med_dtar = r(p50)
di as text "Median d_tar in G=98: `med_dtar'"
di as text "--- C3: Above vs Below Median d_tar (+controls) ---"
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_1m & d_tar >= `med_dtar', absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_1m & d_tar < `med_dtar' & hs6!="852351", absorb(id#month_num ym_dt) vce(cluster id) nolog

* High vs Low vn_share_us_imp_2023 (buyer-side dependence)
quietly summ vn_share_us_imp_2023 if active_1m & ym == "2024-01", detail
local med_vnsh = r(p50)
di as text "Median vn_share_us_imp_2023 in G=98: `med_vnsh'"
di as text "--- C4: Above vs Below Median vn_share_us_imp_2023 (excl 852351, +controls) ---"
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_1m & hs6!="852351" & vn_share_us_imp_2023 >= `med_vnsh', absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_1m & hs6!="852351" & vn_share_us_imp_2023 < `med_vnsh', absorb(id#month_num ym_dt) vce(cluster id) nolog

* Pre-existing Trump 301 China tariff vs not (Chinese supply-chain hub HS4s vs consumer electronics)
* Check finished HS4 (8517, 8518, 8519, 8521, 8527, 8528, 8508, 8509, 8510, 8516, 8525) vs parts/industrial (rest)
gen byte is_finished = inlist(hs4, "8508","8509","8510","8516","8517","8518","8519","8521","8525","8527","8528")
di as text "--- C5: Finished vs Parts/Industrial (excl 852351, +controls) ---"
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_1m & hs6!="852351" & is_finished==1, absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_1m & hs6!="852351" & is_finished==0, absorb(id#month_num ym_dt) vce(cluster id) nolog

* --- (d) HS6 Quarterly Event Study (ref 2024Q3=0) & Placebo ---
gen int q_dt = qofd(dofm(ym_dt))
format q_dt %tq
quietly summ q_dt
local q_min = r(min)
local q_max = r(max)
local q_ref = yq(2024, 3)
local qvars ""
forvalues q = `q_min'/`q_max' {
    if `q' != `q_ref' {
        local qlab = "q_" + subinstr("`: display %tq `q''", "q", "_", .)
        qui gen double qev_`qlab' = us_exposure_2023 * (q_dt == `q')
        local qvars "`qvars' qev_`qlab'"
    }
}

di as text "=== QUARTERLY EVENT STUDY: G=98 WITH CHINA+ROW CONTROLS ==="
ppmlhdfe customs_value `qvars' tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
test qev_q_2023_1 qev_q_2023_2 qev_q_2023_3 qev_q_2023_4 qev_q_2024_1 qev_q_2024_2

di as text "=== QUARTERLY EVENT STUDY: G=97 EXCL 852351 WITH CHINA+ROW CONTROLS ==="
ppmlhdfe customs_value `qvars' tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_1m & hs6!="852351", absorb(id#month_num ym_dt) vce(cluster id) nolog
test qev_q_2023_1 qev_q_2023_2 qev_q_2023_3 qev_q_2023_4 qev_q_2024_1 qev_q_2024_2

di as text "=== QUARTERLY EVENT STUDY: G=98 WITHOUT PARTNER CONTROLS ==="
ppmlhdfe customs_value `qvars' tariff_eff is_tet if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
test qev_q_2023_1 qev_q_2023_2 qev_q_2023_3 qev_q_2023_4 qev_q_2024_1 qev_q_2024_2

di as text "=== TIME PLACEBO 2024M1 (PRE-PERIOD ONLY <= 2024M10) ==="
gen double did_p24m1 = us_exposure_2023 * (ym_dt >= ym(2024, 1))
ppmlhdfe customs_value did_p24m1 tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_1m & ym_dt <= ym(2024, 10), absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_p24m1 tariff_eff is_tet ln_us_imp_china ln_us_imp_row if active_1m & hs6!="852351" & ym_dt <= ym(2024, 10), absorb(id#month_num ym_dt) vce(cluster id) nolog
