version 19.5
clear all
set more off
capture which boottest
display "boottest rc=" _rc
capture which reghdfe
display "reghdfe rc=" _rc
capture which ppmlhdfe
display "ppmlhdfe rc=" _rc
capture which coefplot
display "coefplot rc=" _rc
capture which esttab
display "esttab rc=" _rc

use "C:\Users\Mayn\.gemini\antigravity\scratch\vietnam-tpu-electronics-research\data\processed\panel_hs85_monthly.dta", clear
gen byte p_threat  = (ym_dt >= tm(2024m11) & ym_dt <= tm(2025m3))
gen byte p_ieepa   = (ym_dt >= tm(2025m4)  & ym_dt <= tm(2025m12))
gen byte p_2026    = (ym_dt >= tm(2026m1))
gen double did_thr = us_exposure_2023 * p_threat
gen double did_iee = us_exposure_2023 * p_ieepa
gen double did_26  = us_exposure_2023 * p_2026
gen byte is_exempt_core = inlist(hs4, "8517", "8523", "8542")

display "=== TEST 1: Table 2 Col 1 WITH lower-order Exempt x Period terms ==="
gen byte ex_p_thr = is_exempt_core * p_threat
gen byte ex_p_iee = is_exempt_core * p_ieepa
gen byte ex_p_26  = is_exempt_core * p_2026
gen double ex_thr = did_thr * is_exempt_core
gen double ex_iee = did_iee * is_exempt_core
gen double ex_26  = did_26  * is_exempt_core
ppmlhdfe exp_musd did_thr did_iee did_26 ex_p_thr ex_p_iee ex_p_26 ex_thr ex_iee ex_26 tariff_eff if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)

display "=== TEST 2: Core Top 20 excl 8523 AND excl 8517 ==="
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff if core_top20 == 1 & hs4 != "8523" & hs4 != "8517", absorb(hs4_id ym_dt) vce(cluster hs4_id)

display "=== TEST 3: Unweighted OLS (reghdfe) on Core Top 20 and Excl 8523 ==="
reghdfe ln_export did_thr did_iee did_26 tariff_eff if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
reghdfe ln_export did_thr did_iee did_26 tariff_eff if core_top20 == 1 & hs4 != "8523", absorb(hs4_id ym_dt) vce(cluster hs4_id)

display "=== TEST 4: Quarterly Event Study EXCL 8523 ==="
preserve
keep if core_top20 == 1 & hs4 != "8523"
gen yq = qofd(dofm(ym_dt))
gen byte q_idx = yq - yq(2023, 1) + 1
forvalues q = 1/15 {
    gen double exp_q`q' = us_exposure_2023 * (q_idx == `q')
}
drop exp_q7
ppmlhdfe exp_musd exp_q* tariff_eff, absorb(hs4_id ym_dt) vce(cluster hs4_id)
restore

display "=== TEST 5: Quarterly Event Study EXCL 8523 AND 8517 ==="
preserve
keep if core_top20 == 1 & hs4 != "8523" & hs4 != "8517"
gen yq = qofd(dofm(ym_dt))
gen byte q_idx = yq - yq(2023, 1) + 1
forvalues q = 1/15 {
    gen double exp_q`q' = us_exposure_2023 * (q_idx == `q')
}
drop exp_q7
ppmlhdfe exp_musd exp_q* tariff_eff, absorb(hs4_id ym_dt) vce(cluster hs4_id)
restore

display "=== TEST 6: Permutation Test directly on baseline did_iee (300 shuffles) ==="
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
    forvalues i = 1/300 {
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
display "did_iee perm: true_b=" `true_b' " n=" `n_tot' " one-sided p=" `p1' " two-sided p=" `p2'
restore
