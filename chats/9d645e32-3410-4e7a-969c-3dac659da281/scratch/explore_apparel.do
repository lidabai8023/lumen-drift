* Comprehensive exploratory econometrics on Vietnam HS 61 + HS 62 (Apparel) exports to US (2023-2026)
clear all
set more off
set varabbrev off

local scratch "C:\Users\Mayn\.gemini\antigravity\brain\9d645e32-3410-4e7a-969c-3dac659da281\scratch"

* ==============================================================================
* PART A: HS4 LEVEL (34 codes)
* ==============================================================================
import delimited using "`scratch'\panel_apparel_hs4_monthly.csv", varnames(1) bindquotes(strict) stringcols(1 2 19 20) clear encoding(utf8)
gen ym_dt = monthly(ym, "YM")
format ym_dt %tm
encode hs4, gen(id)
xtset id ym_dt

gen double exp_musd = customs_value / 1e6
bysort id: egen double mean_val_m = mean(exp_musd)
bysort id: egen int n_zero = total(customs_value == 0)

di as text "=== APPAREL CHAPTER 61+62 MACRO MONTHLY TREND & WEIGHTED TARIFF ==="
preserve
collapse (sum) customs_value calc_duties us_imp_china us_imp_world (first) tpu, by(ym ym_dt)
gen double vn_exp_musd = customs_value / 1e6
gen double tar_pct = (calc_duties / customs_value) * 100
gen double vn_us_share_pct = (customs_value / us_imp_world) * 100
gen double cn_us_share_pct = (us_imp_china / us_imp_world) * 100
list ym vn_exp_musd tar_pct vn_us_share_pct cn_us_share_pct tpu, clean noobs
restore

count if customs_value == 0
count if mean_val_m >= 1.0 & ym == "2024-01"
count if n_zero == 0 & ym == "2024-01"

gen byte p_thr = (ym_dt >= tm(2024m11) & ym_dt <= tm(2025m3))
gen byte p_iee = (ym_dt >= tm(2025m4)  & ym_dt <= tm(2025m12))
gen byte p_26  = (ym_dt >= tm(2026m1))
gen byte p_all = (ym_dt >= tm(2025m4))

gen double did_all = us_exposure_2023 * p_all
gen double did_thr = us_exposure_2023 * p_thr
gen double did_iee = us_exposure_2023 * p_iee
gen double did_26  = us_exposure_2023 * p_26

di as text "=== HS4 APPAREL (Active >= $1M/mo) REGRESSIONS ==="
reghdfe ln_export did_thr did_iee did_26 tariff_eff if mean_val_m >= 1.0, absorb(id#month_num ym_dt) vce(cluster id)
ppmlhdfe exp_musd did_all tariff_eff if mean_val_m >= 1.0, absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff if mean_val_m >= 1.0, absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china if mean_val_m >= 1.0, absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if mean_val_m >= 1.0, absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if mean_val_m >= 1.0, absorb(id ym_dt) vce(cluster id) nolog

di as text "=== HS4 APPAREL CONTINUOUS TPU LAGS 0..3 ==="
ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff if mean_val_m >= 1.0, absorb(id#month_num ym_dt) vce(cluster id) nolog
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ln_us_imp_china ln_us_imp_row if mean_val_m >= 1.0, absorb(id#month_num ym_dt) vce(cluster id) nolog
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3

* ==============================================================================
* PART B: HS6 LEVEL (210 codes)
* ==============================================================================
import delimited using "`scratch'\panel_apparel_hs6_monthly.csv", varnames(1) bindquotes(strict) stringcols(1 2 19 20 21) clear encoding(utf8)
gen ym_dt = monthly(ym, "YM")
format ym_dt %tm
encode hs6, gen(id)
xtset id ym_dt

gen double exp_musd   = customs_value / 1e6
gen double ln_exp1    = ln(1 + customs_value)
gen double L_ln_china = L.ln_us_imp_china
gen double L_ln_row   = L.ln_us_imp_row

bysort id: egen double mean_val_m = mean(exp_musd)
bysort id: egen int    n_zero     = total(customs_value == 0)

gen byte active_1m   = (mean_val_m >= 1.0 & !missing(us_exposure_2023))
gen byte active_05m  = (mean_val_m >= 0.5 & !missing(us_exposure_2023))
gen byte active_nz1m = (active_1m == 1 & n_zero == 0)

bysort id: egen double tar_pre    = mean(cond(ym_dt <= tm(2024m10), tariff_eff, .))
bysort id: egen double tar_25peak = mean(cond(ym_dt >= tm(2025m4) & ym_dt <= tm(2025m12), tariff_eff, .))
bysort id: egen double tar_26     = mean(cond(ym_dt >= tm(2026m1), tariff_eff, .))
gen double d_tar = tar_25peak - tar_pre

bysort id: egen double val_23 = mean(cond(ym_dt <= tm(2023m12), exp_musd, .))
bysort id: egen double val_25 = mean(cond(ym_dt >= tm(2025m4) & ym_dt <= tm(2025m12), exp_musd, .))
bysort id: egen double val_26 = mean(cond(ym_dt >= tm(2026m1), exp_musd, .))
gen double g_25_23 = (val_25 / val_23 - 1) * 100
gen double g_26_23 = (val_26 / val_23 - 1) * 100

di as text "=== HS6 APPAREL SAMPLE COUNTS & DESCRIPTIVE DISTRIBUTIONS ==="
preserve
keep if ym == "2024-01"
count if active_1m
count if active_nz1m
count if active_05m
summ mean_val_m tar_pre tar_25peak tar_26 d_tar us_exposure_2023 vn_share_us_imp_2023 g_25_23 g_26_23 if active_1m, detail
local med_pre  = r(p50)
gsort -mean_val_m
gen str40 short_desc = substr(hs6_desc, 1, 40)
di as text "=== TOP 25 HS6 APPAREL PRODUCTS ==="
list hs6 chapter rank_by_usa_2023 mean_val_m us_exposure_2023 vn_share_us_imp_2023 tar_pre tar_25peak tar_26 d_tar g_25_23 g_26_23 n_zero short_desc in 1/25, clean noobs
restore

preserve
keep if active_1m & ym == "2024-01"
summ tar_pre, detail
local p50_tar_pre = r(p50)
summ d_tar, detail
local p50_dtar = r(p50)
summ vn_share_us_imp_2023, detail
local p50_vnsh = r(p50)
restore

gen byte p_thr = (ym_dt >= tm(2024m11) & ym_dt <= tm(2025m3))
gen byte p_iee = (ym_dt >= tm(2025m4)  & ym_dt <= tm(2025m12))
gen byte p_26  = (ym_dt >= tm(2026m1))
gen byte p_all = (ym_dt >= tm(2025m4))

gen double did_all    = us_exposure_2023 * p_all
gen double did_thr    = us_exposure_2023 * p_thr
gen double did_iee    = us_exposure_2023 * p_iee
gen double did_26     = us_exposure_2023 * p_26
gen double did_thr_sh = vn_share_us_imp_2023 * p_thr
gen double did_iee_sh = vn_share_us_imp_2023 * p_iee
gen double did_26_sh  = vn_share_us_imp_2023 * p_26

di as text "=== HS6 APPAREL BASELINE PROGRESSION (active_1m) ==="
di as text "--- (1) Simple DID PPML ---"
ppmlhdfe exp_musd did_all tariff_eff if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
di as text "--- (2) Stage OLS (no partner ctrl) ---"
reghdfe ln_exp1 did_thr did_iee did_26 tariff_eff if active_1m, absorb(id#month_num ym_dt) vce(cluster id)
di as text "--- (3) Stage PPML (no partner ctrl) ---"
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
di as text "--- (4) Stage PPML + China only ---"
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
di as text "--- (5) Stage PPML + China + RoW ---"
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
di as text "--- (6) Stage PPML + Lagged China + RoW ---"
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff L_ln_china L_ln_row if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
di as text "--- (7) Simple Two-Way FE (id ym_dt) + China + RoW ---"
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if active_1m, absorb(id ym_dt) vce(cluster id) nolog
di as text "--- (8) Zero-Free active_nz1m + China + RoW ---"
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if active_nz1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
di as text "--- (9) Active >= $0.5M/mo + China + RoW ---"
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if active_05m, absorb(id#month_num ym_dt) vce(cluster id) nolog
di as text "--- (10) Census VN Share Exposure (vn_share_us_imp_2023) + China + RoW ---"
ppmlhdfe exp_musd did_thr_sh did_iee_sh did_26_sh tariff_eff ln_us_imp_china ln_us_imp_row if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog

di as text "=== HS6 APPAREL HETEROGENEITY (+ China + RoW) ==="
di as text "--- Chapter 61 (Knitted) vs 62 (Woven) ---"
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if active_1m & chapter=="61", absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if active_1m & chapter=="62", absorb(id#month_num ym_dt) vce(cluster id) nolog
di as text "--- High vs Low Pre-MFN Tariff (p50=`p50_tar_pre') ---"
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if active_1m & tar_pre >= `p50_tar_pre', absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if active_1m & tar_pre < `p50_tar_pre', absorb(id#month_num ym_dt) vce(cluster id) nolog
di as text "--- High vs Low Tariff Jump d_tar (p50=`p50_dtar') ---"
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if active_1m & d_tar >= `p50_dtar', absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if active_1m & d_tar < `p50_dtar', absorb(id#month_num ym_dt) vce(cluster id) nolog
di as text "--- High vs Low Census VN Share (p50=`p50_vnsh') ---"
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if active_1m & vn_share_us_imp_2023 >= `p50_vnsh', absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if active_1m & vn_share_us_imp_2023 < `p50_vnsh', absorb(id#month_num ym_dt) vce(cluster id) nolog

di as text "=== HS6 APPAREL CONTINUOUS TPU LAGS 0..3 ==="
ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ln_us_imp_china ln_us_imp_row if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3

di as text "=== HS6 APPAREL TIME PLACEBO 2024M1 (<=2024M10) ==="
gen double did_fake = us_exposure_2023 * (ym_dt >= tm(2024m1))
ppmlhdfe exp_musd did_fake tariff_eff if active_1m & ym_dt <= tm(2024m10), absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe exp_musd did_fake tariff_eff ln_us_imp_china ln_us_imp_row if active_1m & ym_dt <= tm(2024m10), absorb(id#month_num ym_dt) vce(cluster id) nolog

di as text "=== HS6 APPAREL YOY SEASON-NORMALIZED QUARTERLY EVENT STUDY (active_1m) ==="
gen int q_dt = qofd(dofm(ym_dt))
gen byte q_idx = q_dt - yq(2023, 1) + 1
local qvars ""
forvalues q = 1/15 {
    if !inlist(`q', 4, 5, 6, 7) {
        gen double qev_`q' = us_exposure_2023 * (q_idx == `q')
        local qvars "`qvars' qev_`q'"
    }
}
ppmlhdfe exp_musd `qvars' tariff_eff if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
test qev_1 qev_2 qev_3
ppmlhdfe exp_musd `qvars' tariff_eff ln_us_imp_china ln_us_imp_row if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
test qev_1 qev_2 qev_3
