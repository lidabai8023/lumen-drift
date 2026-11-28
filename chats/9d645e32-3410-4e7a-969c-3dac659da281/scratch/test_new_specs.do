version 19.5
clear all
set more off

use "C:\Users\Mayn\.gemini\antigravity\scratch\vietnam-tpu-electronics-research\data\processed\panel_hs85_monthly.dta", clear

gen byte p_threat  = (ym_dt >= tm(2024m11) & ym_dt <= tm(2025m3))
gen byte p_ieepa   = (ym_dt >= tm(2025m4)  & ym_dt <= tm(2025m12))
gen byte p_2026    = (ym_dt >= tm(2026m1))
gen double did_thr = us_exposure_2023 * p_threat
gen double did_iee = us_exposure_2023 * p_ieepa
gen double did_26  = us_exposure_2023 * p_2026

* 1. Check 1% Winsorized PPML (winsor2 on exp_musd and tariff_eff)
winsor2 exp_musd, cuts(1 99) suffix(_w)
display "=== TEST A: 1% Winsorized PPML ==="
ppmlhdfe exp_musd_w did_thr did_iee did_26 tariff_eff_w if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)

* 2. Check Census-aligned 2023 US export & Census Top 20
bysort hs4_id: egen cen_2023_sum = total(cond(year(dofm(ym_dt)) == 2023, customs_value, 0))
gen double exp_cen_2023 = cen_2023_sum / vn_export_world_2023 if vn_export_world_2023 > 0
replace exp_cen_2023 = 1 if exp_cen_2023 > 1 & !missing(exp_cen_2023)
replace exp_cen_2023 = 0 if missing(exp_cen_2023)
preserve
bysort hs4_id: keep if _n == 1
gsort -cen_2023_sum
gen int rk_cen23 = _n
keep hs4_id rk_cen23
tempfile rkmap
save `rkmap', replace
restore
merge m:1 hs4_id using `rkmap', nogen
gen byte core_cen20 = (rk_cen23 <= 20 & hs4 != "8541")

gen double did_thr_c = exp_cen_2023 * p_threat
gen double did_iee_c = exp_cen_2023 * p_ieepa
gen double did_26_c  = exp_cen_2023 * p_2026

display "=== TEST B1: Census-aligned Exposure on Comtrade Core Top 20 ==="
ppmlhdfe exp_musd did_thr_c did_iee_c did_26_c tariff_eff if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
display "=== TEST B2: Census-aligned Exposure on Census Core Top 20 ==="
ppmlhdfe exp_musd did_thr_c did_iee_c did_26_c tariff_eff if core_cen20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)

* 3. Check Heterogeneity by 2025-2026 Tariff Shock Intensity (delta tariff: avg 2025.04-2026.09 minus pre-period avg)
bysort hs4_id: egen tar_pre = mean(cond(ym_dt <= tm(2024m10), tariff_eff, .))
bysort hs4_id: egen tar_post = mean(cond(ym_dt >= tm(2025m4), tariff_eff, .))
gen double d_tar = tar_post - tar_pre
preserve
keep if core_top20 == 1
bysort hs4_id: keep if _n == 1
list hs4 us_exposure_2023 tar_pre tar_post d_tar cen_2023_sum
summarize d_tar, detail
local med_dtar = r(p50)
restore

gen byte high_tar_hit = (d_tar >= `med_dtar')
display "=== TEST C1: Low Tariff Hit (< median d_tar) PPML ==="
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff if core_top20 == 1 & high_tar_hit == 0, absorb(hs4_id ym_dt) vce(cluster hs4_id)
display "=== TEST C2: High Tariff Hit (>= median d_tar) PPML ==="
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff if core_top20 == 1 & high_tar_hit == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)

* 4. Check Active HS85 (35 products) Finished vs Parts, High vs Low Exposure
preserve
keep if is_active_1m == 1 & excl_8541 == 1
bysort hs4_id: keep if _n == 1
summarize us_exposure_2023, detail
local med_exp35 = r(p50)
restore
gen byte high_exp35 = (us_exposure_2023 >= `med_exp35')
display "=== TEST D1: Active 35 High Exposure ==="
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff if is_active_1m == 1 & excl_8541 == 1 & high_exp35 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
display "=== TEST D2: Active 35 Low Exposure ==="
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff if is_active_1m == 1 & excl_8541 == 1 & high_exp35 == 0, absorb(hs4_id ym_dt) vce(cluster hs4_id)

* 5. Check Non-Exempt Core Top 20 (16 products) with OLS & PPML, and Excl 8523 & 8517
display "=== TEST E1: Non-Exempt 16 OLS ==="
reghdfe ln_export did_thr did_iee did_26 tariff_eff if core_top20 == 1 & !inlist(hs4, "8517", "8523", "8542"), absorb(hs4_id ym_dt) vce(cluster hs4_id)
display "=== TEST E2: Non-Exempt 16 + 8542 (Excl 8517 & 8523) OLS ==="
reghdfe ln_export did_thr did_iee did_26 tariff_eff if core_top20 == 1 & !inlist(hs4, "8517", "8523"), absorb(hs4_id ym_dt) vce(cluster hs4_id)

* 6. Check Continuous TPU (z-score and ln(TPU)) on Core Top 20 & Excl 8523/8517 in PPML
display "=== TEST F1: Continuous TPU_z lags 0-3 PPML excl 8523 ==="
ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff if core_top20 == 1 & hs4 != "8523", absorb(hs4_id ym_dt) vce(cluster hs4_id)
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
display "=== TEST F2: Continuous ln(TPU) lags 0-3 PPML core_top20 ==="
ppmlhdfe exp_musd lntpu_x_exp_lag0 lntpu_x_exp_lag1 lntpu_x_exp_lag2 lntpu_x_exp_lag3 tariff_eff if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
lincom lntpu_x_exp_lag0 + lntpu_x_exp_lag1 + lntpu_x_exp_lag2 + lntpu_x_exp_lag3
