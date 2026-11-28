* Test clean YoY Season-Normalized Quarterly Event Study under id#month_num + subgroup checks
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

bysort id: egen tar_pre = mean(cond(ym_dt <= ym(2024, 10), tariff_eff, .))
bysort id: egen tar_25peak = mean(cond(ym_dt >= ym(2025, 4) & ym_dt <= ym(2025, 12), tariff_eff, .))
gen double d_tar = tar_25peak - tar_pre
quietly summ d_tar if active_1m & ym == "2024-01", detail
local med_dtar = r(p50)

* Year-over-Year Season-Normalized Quarterly Event Study under absorb(id#month_num ym_dt)
* Reference per calendar quarter: 2024Q1, 2024Q2, 2024Q3, 2023Q4 (all in calm pre-period!)
gen int q_dt = qofd(dofm(ym_dt))
quietly summ q_dt
local q_min = r(min)
local q_max = r(max)
local qvars ""
forvalues q = `q_min'/`q_max' {
    if !inlist(`q', yq(2024,1), yq(2024,2), yq(2024,3), yq(2023,4)) {
        local qlab = "q_" + subinstr("`: display %tq `q''", "q", "_", .)
        qui gen double qev_`qlab' = us_exposure_2023 * (q_dt == `q')
        local qvars "`qvars' qev_`qlab'"
    }
}

di as text "=== YOY-SEASON QES 1: G=98 No Controls, absorb(id#month_num ym_dt) ==="
ppmlhdfe customs_value `qvars' tariff_eff if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
test qev_q_2023_1 qev_q_2023_2 qev_q_2023_3

di as text "=== YOY-SEASON QES 2: G=98 + China + RoW, absorb(id#month_num ym_dt) ==="
ppmlhdfe customs_value `qvars' tariff_eff ln_us_imp_china ln_us_imp_row if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
test qev_q_2023_1 qev_q_2023_2 qev_q_2023_3

di as text "=== YOY-SEASON QES 3: G=97 Excl 852351 No Controls, absorb(id#month_num ym_dt) ==="
ppmlhdfe customs_value `qvars' tariff_eff if excl_ssd, absorb(id#month_num ym_dt) vce(cluster id) nolog
test qev_q_2023_1 qev_q_2023_2 qev_q_2023_3

di as text "=== YOY-SEASON QES 4: G=97 Excl 852351 + China + RoW, absorb(id#month_num ym_dt) ==="
ppmlhdfe customs_value `qvars' tariff_eff ln_us_imp_china ln_us_imp_row if excl_ssd, absorb(id#month_num ym_dt) vce(cluster id) nolog
test qev_q_2023_1 qev_q_2023_2 qev_q_2023_3

di as text "=== YOY-SEASON QES 5: High Tariff Hit (d_tar >= p50, G=49) + China + RoW ==="
ppmlhdfe customs_value `qvars' tariff_eff ln_us_imp_china ln_us_imp_row if active_1m & d_tar >= `med_dtar', absorb(id#month_num ym_dt) vce(cluster id) nolog
test qev_q_2023_1 qev_q_2023_2 qev_q_2023_3

di as text "=== CHECK: Also check China-only control for QES 1..2 and Table 2 NonExempt OLS ==="
gen byte post_threat = (ym_dt >= ym(2024, 11) & ym_dt <= ym(2025, 3))
gen byte post_ieepa  = (ym_dt >= ym(2025, 4)  & ym_dt <= ym(2025, 12))
gen byte post_2026   = (ym_dt >= ym(2026, 1))
gen double did_thr = us_exposure_2023 * post_threat
gen double did_iee = us_exposure_2023 * post_ieepa
gen double did_26  = us_exposure_2023 * post_2026

ppmlhdfe customs_value `qvars' tariff_eff ln_us_imp_china if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
test qev_q_2023_1 qev_q_2023_2 qev_q_2023_3

di as text "=== Check d_tar >= p50 continuous TPU lags 0..3 (+China+RoW) ==="
ppmlhdfe customs_value tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ln_us_imp_china ln_us_imp_row if active_1m & d_tar >= `med_dtar', absorb(id#month_num ym_dt) vce(cluster id) nolog
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
