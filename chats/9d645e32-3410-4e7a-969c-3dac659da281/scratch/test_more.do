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
gen byte is_exempt_core = inlist(hs4, "8517", "8523", "8542")
gen byte is_finished_eq = inlist(hs4, "8517", "8528", "8525", "8518", "8508") | inlist(hs4, "8502", "8526", "8543", "8531", "8512")

* Census 2023 Top 20
bysort hs4_id: egen cen_2023_sum = total(cond(year(dofm(ym_dt)) == 2023, customs_value, 0))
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

display "=== TEST 1: Census Top 20 (with Comtrade us_exposure_2023) PPML ==="
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff if core_cen20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)

display "=== TEST 2: Parts & Components excl 8523 PPML & OLS ==="
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff if core_top20 == 1 & is_finished_eq == 0 & hs4 != "8523", absorb(hs4_id ym_dt) vce(cluster hs4_id)
reghdfe ln_export did_thr did_iee did_26 tariff_eff if core_top20 == 1 & is_finished_eq == 0 & hs4 != "8523", absorb(hs4_id ym_dt) vce(cluster hs4_id)

display "=== TEST 3: Finished Goods excl 8517 PPML ==="
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff if core_top20 == 1 & is_finished_eq == 1 & hs4 != "8517", absorb(hs4_id ym_dt) vce(cluster hs4_id)

display "=== TEST 4: 1% Winsorized tariff_eff PPML & 1% Winsorized OLS ==="
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff_w if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
reghdfe ln_export_w did_thr did_iee did_26 tariff_eff_w if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)

display "=== TEST 5: Low Tariff Hit (< median d_tar) excl 8523 PPML ==="
bysort hs4_id: egen tar_pre = mean(cond(ym_dt <= tm(2024m10), tariff_eff, .))
bysort hs4_id: egen tar_post = mean(cond(ym_dt >= tm(2025m4), tariff_eff, .))
gen double d_tar = tar_post - tar_pre
preserve
keep if core_top20 == 1
bysort hs4_id: keep if _n == 1
summarize d_tar, detail
local med_dtar = r(p50)
restore
gen byte high_tar_hit = (d_tar >= `med_dtar')
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff if core_top20 == 1 & high_tar_hit == 0 & hs4 != "8523", absorb(hs4_id ym_dt) vce(cluster hs4_id)

display "=== TEST 6: 500-iter permutation directly on did_iee ==="
preserve
set seed 20261127
keep if core_top20 == 1
quietly ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff, absorb(hs4_id ym_dt)
local true_b = _b[did_iee]
tempfile base_did
save `base_did', replace
bysort hs4_id: keep if _n == 1
keep hs4_id us_exposure_2023
rename us_exposure_2023 exp_orig
gen int prod_idx = _n
tempfile prod_map
save `prod_map', replace
tempfile perm_did
postfile pf int iter double b_perm using `perm_did', replace
quietly {
    forvalues i = 1/500 {
        use `prod_map', clear
        gen double u = runiform()
        sort u
        gen int perm_idx = _n
        rename exp_orig exp_perm
        keep perm_idx exp_perm
        tempfile shuf
        save `shuf', replace
        use `prod_map', clear
        rename prod_idx perm_idx
        merge 1:1 perm_idx using `shuf', nogen
        keep hs4_id exp_perm
        merge 1:m hs4_id using `base_did', nogen
        gen double p_thr = exp_perm * p_threat
        gen double p_iee = exp_perm * p_ieepa
        gen double p_26  = exp_perm * p_2026
        capture ppmlhdfe exp_musd p_thr p_iee p_26 tariff_eff, absorb(hs4_id ym_dt)
        if _rc == 0 {
            post pf (`i') (_b[p_iee])
        }
    }
}
postclose pf
use `perm_did', clear
count
local n_tot = r(N)
count if b_perm >= `true_b'
local p1 = r(N)/`n_tot'
count if abs(b_perm) >= abs(`true_b')
local p2 = r(N)/`n_tot'
display "500-iter did_iee perm: true_b=" `true_b' " n=" `n_tot' " one-sided p=" `p1' " two-sided p=" `p2'
restore
