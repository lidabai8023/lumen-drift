* Compare absorb(id ym_dt) vs absorb(id#month_num ym_dt) for HS6 quarterly event study & baseline
clear all
set more off
set varabbrev off

local proc "C:\Users\Mayn\.gemini\antigravity\scratch\vietnam-tpu-electronics-research\data\processed"
import delimited using "`proc'\panel_hs85_hs6_monthly.csv", varnames(1) bindquotes(strict) stringcols(1 2 13 16) clear encoding(utf8)

gen ym_dt = monthly(ym, "YM")
format ym_dt %tm
encode hs6, gen(id)
xtset id ym_dt

bysort id: egen mean_val_m = mean(customs_value / 1e6)
gen byte is_solar = inlist(hs6, "854142", "854143")
gen byte active_1m = (mean_val_m >= 1.0 & !is_solar & !missing(us_exposure_2023))
gen byte excl_ssd  = (active_1m & hs6 != "852351")
gen byte excl_mega = (active_1m & !inlist(hs6, "852351", "851762", "851713"))

gen byte post_threat = (ym_dt >= ym(2024, 11) & ym_dt <= ym(2025, 3))
gen byte post_ieepa  = (ym_dt >= ym(2025, 4)  & ym_dt <= ym(2025, 12))
gen byte post_2026   = (ym_dt >= ym(2026, 1))
gen double did_thr = us_exposure_2023 * post_threat
gen double did_iee = us_exposure_2023 * post_ieepa
gen double did_26  = us_exposure_2023 * post_2026

di as text "=== BASELINE absorb(id ym_dt) ==="
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff if active_1m, absorb(id ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff ln_us_imp_china if active_1m, absorb(id ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if active_1m, absorb(id ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if excl_ssd, absorb(id ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if excl_mega, absorb(id ym_dt) vce(cluster id) nolog

di as text "=== QUARTERLY EVENT STUDY absorb(id ym_dt) ref 2024Q3 ==="
gen int q_dt = qofd(dofm(ym_dt))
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

di as text "--- QES 1: G=98 No Controls, absorb(id ym_dt) ---"
ppmlhdfe customs_value `qvars' tariff_eff if active_1m, absorb(id ym_dt) vce(cluster id) nolog
test qev_q_2023_1 qev_q_2023_2 qev_q_2023_3 qev_q_2023_4 qev_q_2024_1 qev_q_2024_2

di as text "--- QES 2: G=98 + China+RoW, absorb(id ym_dt) ---"
ppmlhdfe customs_value `qvars' tariff_eff ln_us_imp_china ln_us_imp_row if active_1m, absorb(id ym_dt) vce(cluster id) nolog
test qev_q_2023_1 qev_q_2023_2 qev_q_2023_3 qev_q_2023_4 qev_q_2024_1 qev_q_2024_2

di as text "--- QES 3: G=97 Excl 852351 No Controls, absorb(id ym_dt) ---"
ppmlhdfe customs_value `qvars' tariff_eff if excl_ssd, absorb(id ym_dt) vce(cluster id) nolog
test qev_q_2023_1 qev_q_2023_2 qev_q_2023_3 qev_q_2023_4 qev_q_2024_1 qev_q_2024_2

di as text "--- QES 4: G=97 Excl 852351 + China+RoW, absorb(id ym_dt) ---"
ppmlhdfe customs_value `qvars' tariff_eff ln_us_imp_china ln_us_imp_row if excl_ssd, absorb(id ym_dt) vce(cluster id) nolog
test qev_q_2023_1 qev_q_2023_2 qev_q_2023_3 qev_q_2023_4 qev_q_2024_1 qev_q_2024_2

di as text "--- QES 5: G=97 Excl 852351 + China+RoW, absorb(id#month_num ym_dt) with ref=(2024Q1,2024Q2,2024Q3,2024Q4) season-specific? Wait: just check 2024Q1..4 vs id ym_dt first! ---"
