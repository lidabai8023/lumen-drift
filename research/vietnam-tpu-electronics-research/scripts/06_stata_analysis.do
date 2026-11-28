*===============================================================================
* 贸易政策不确定性对越南电子产品对美出口的动态影响（2023–2026）
* Stata 19.5 MP 完整实证脚本（描述统计 + 基准回归 + 异质性 + 稳健性 + 安慰剂 + 作图）
*===============================================================================
version 19.5
clear all
set more off

local root "C:\Users\Mayn\.gemini\antigravity\scratch\vietnam-tpu-electronics-research"
local proc "`root'\data\processed"
local tab  "`root'\output\tables"
local fig  "`root'\output\figures"
local scr  "`root'\scripts"

capture log close
log using "`scr'\06_stata_analysis.log", replace text

*-------------------------------------------------------------------------------
* 1. 导入 TPU 辅表（含 2022 滞后原始值，用于构造 ln(TPU) 滞后稳健性）
*-------------------------------------------------------------------------------
import delimited using "`proc'\tpu_monthly.csv", varnames(1) clear encoding(utf8)
keep ym tpu tpu_lag1 tpu_lag2 tpu_lag3
gen ln_tpu_lag0 = ln(tpu)
gen ln_tpu_lag1 = ln(tpu_lag1)
gen ln_tpu_lag2 = ln(tpu_lag2)
gen ln_tpu_lag3 = ln(tpu_lag3)
tempfile tpu_extra
save `tpu_extra', replace

*-------------------------------------------------------------------------------
* 2. 导入并整理主面板数据
*-------------------------------------------------------------------------------
import delimited using "`proc'\panel_hs85_monthly.csv", varnames(1) bindquotes(strict) stringcols(1 2) clear encoding(utf8)

merge m:1 ym using `tpu_extra', nogen keep(match)

* 转换布尔标志与日期索引
gen byte is_top20 = (lower(top20_usa) == "true")
gen byte is_top15 = (lower(top15_usa) == "true")
capture confirm variable top20_census
if _rc == 0 {
    gen byte is_top20_cen = (lower(top20_census) == "true")
}
else {
    gen byte is_top20_cen = is_top20
}
gen ym_dt = monthly(ym, "YM")
format ym_dt %tm
encode hs4, gen(hs4_id)
xtset hs4_id ym_dt

* 样本标签与尺度调整
gen exp_musd = customs_value / 1e6
gen tariff_pct = tariff_eff * 100
bysort hs4_id: egen mean_mo_usd = mean(customs_value)
gen byte is_active_1m = (mean_mo_usd >= 1e6)
gen byte excl_8541 = (hs4 != "8541")
gen byte core_top20 = (is_top20 == 1 & excl_8541 == 1)
gen byte core_cen20 = (is_top20_cen == 1 & excl_8541 == 1)

* ln(TPU) x Exposure 交互项（用于稳健性）
forvalues k = 0/3 {
    gen lntpu_x_exp_lag`k' = ln_tpu_lag`k' * us_exposure_2023
}

* 缩尾变量（用于稳健性）
winsor2 ln_export tariff_eff, cuts(1 99) suffix(_w)

* 交互项与控制变量标签
label var ln_export       "ln(Exports + 1)"
label var exp_musd        "Exports (USD Millions)"
label var tariff_eff      "Effective Tariff Rate"
label var tariff_pct      "Effective Tariff Rate (%)"
label var us_exposure_2023 "US Exposure (2023)"
label var tpu_z           "TPU Index (Std.)"
label var tpu_x_exp_lag0  "TPU_t x Exposure"
label var tpu_x_exp_lag1  "TPU_{t-1} x Exposure"
label var tpu_x_exp_lag2  "TPU_{t-2} x Exposure"
label var tpu_x_exp_lag3  "TPU_{t-3} x Exposure"
label var lntpu_x_exp_lag0 "ln(TPU)_t x Exposure"
label var lntpu_x_exp_lag1 "ln(TPU)_{t-1} x Exposure"
label var lntpu_x_exp_lag2 "ln(TPU)_{t-2} x Exposure"
label var lntpu_x_exp_lag3 "ln(TPU)_{t-3} x Exposure"

save "`proc'\panel_hs85_monthly.dta", replace

*-------------------------------------------------------------------------------
* 3. Table 0: Descriptive Statistics (Top 20 excl. 8541)
*-------------------------------------------------------------------------------
preserve
keep if core_top20 == 1
estpost summarize ln_export exp_musd tariff_pct us_exposure_2023 tpu tpu_z, detail
esttab using "`tab'\stata_table0_desc.csv", ///
    cells("count mean sd min p50 max") noobs replace csv label
esttab using "`tab'\stata_table0_desc.rtf", ///
    cells("count(fmt(0)) mean(fmt(3)) sd(fmt(3)) min(fmt(3)) p50(fmt(3)) max(fmt(3))") ///
    noobs replace label title("Table 0: Summary Statistics (Top 20 HS85 excl. 8541, 2023.01-2026.09)")
restore

*-------------------------------------------------------------------------------
* 4. Figure 1: Stylized Facts Dual-Axis Plot
*-------------------------------------------------------------------------------
preserve
keep if excl_8541 == 1
collapse (sum) customs_value calc_duties (first) tpu, by(ym_dt)
gen exp_busd = customs_value / 1e9
gen eff_tar_pct = (calc_duties / customs_value) * 100
format ym_dt %tmCCYY-NN

local d_thr     = tm(2024m11)
local d_ieepa   = tm(2025m4)
local d_122     = tm(2026m2)
local d_301     = tm(2026m7)
local d_301_lbl = tm(2026m7) + 0.35
local t_start   = tm(2023m1)
local t_end     = tm(2026m9)

twoway ///
    (line exp_busd ym_dt, yaxis(1) lcolor(navy) lwidth(medthick)) ///
    (line tpu ym_dt, yaxis(2) lcolor(cranberry) lpattern(dash) lwidth(medthick)), ///
    xline(`d_thr' `d_ieepa' `d_122' `d_301', lcolor(gs10) lpattern(shortdash)) ///
    text(11.4 `d_thr'     "24.11 Threat", place(w) size(vsmall) color(gs6)) ///
    text(10.4 `d_ieepa'   "25.04 IEEPA",  place(e) size(vsmall) color(gs6)) ///
    text(11.4 `d_122'     "26.02 Sec122", place(w) size(vsmall) color(gs6)) ///
    text(11.4 `d_301_lbl' "26.07" "Sec301", place(e) size(vsmall) color(gs6)) ///
    yscale(range(2 12.3) axis(1)) ///
    ylabel(2(2)10, axis(1) angle(0) labsize(small)) ///
    ylabel(0(500)1500, axis(2) angle(0) labsize(small)) ///
    ytitle("Exports to US (USD Billions)", axis(1) margin(r=3) size(small)) ///
    ytitle("Iacoviello TPU Index", axis(2) margin(l=3) size(small)) ///
    xtitle("Month", size(small)) ///
    xscale(range(`t_start' 804)) ///
    xlabel(756(6)798, format(%tmCCYY-NN) angle(30) labsize(small)) ///
    legend(order(1 "HS85 Exports (USD B, excl. 8541)" 2 "TPU Index") position(6) cols(2) size(small) colgap(5) symxsize(6) region(margin(l=2 r=4))) ///
    title("Vietnam Electronics Exports to US vs. TPU (2023.01-2026.09)", size(medsmall) margin(b=2)) ///
    scheme(s2color)
graph export "`fig'\stata_fig1_facts.png", width(1800) replace
restore

*-------------------------------------------------------------------------------
* 5. Table 1: Baseline Regressions (Progressive 5 Columns)
*-------------------------------------------------------------------------------
eststo clear

* (1) Top 20 excl 8541 - OLS without tariff control
eststo m1: reghdfe ln_export tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 ///
    if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
estadd scalar sum_tpu = r(estimate)
estadd scalar sum_p   = r(p)

* (2) Top 20 excl 8541 - OLS with effective tariff control
eststo m2: reghdfe ln_export tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ///
    if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
estadd scalar sum_tpu = r(estimate)
estadd scalar sum_p   = r(p)

* (3) Baseline: Top 20 excl 8541 - WLS weighted by 2023 US exports
eststo m3: reghdfe ln_export tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ///
    [aw=vn_export_usa_2023] if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
estadd scalar sum_tpu = r(estimate)
estadd scalar sum_p   = r(p)

* (4) Active HS85 (>= $1M/mo, 35 products, excl 8541) - WLS
eststo m4: reghdfe ln_export tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ///
    [aw=vn_export_usa_2023] if is_active_1m == 1 & excl_8541 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
estadd scalar sum_tpu = r(estimate)
estadd scalar sum_p   = r(p)

* (5) PPML (Top 20 excl 8541, exports in $M)
eststo m5: ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ///
    if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
estadd scalar sum_tpu = r(estimate)
estadd scalar sum_p   = r(p)

esttab m1 m2 m3 m4 m5 using "`tab'\stata_table1_baseline.csv", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N r2_a sum_tpu sum_p, fmt(0 4 4 4) labels("Observations" "Adj. R-sq" "Sum TPU Lags" "Sum Wald p-val")) ///
    mtitles("OLS_NoTariff" "OLS_Tariff" "Baseline_WLS" "ActiveHS85_WLS" "PPML") ///
    label replace csv

esttab m1 m2 m3 m4 m5 using "`tab'\stata_table1_baseline.rtf", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N r2_a sum_tpu sum_p, fmt(0 4 4 4) labels("Observations" "Adj. R-sq" "Sum TPU Lags" "Sum Wald p-val")) ///
    mtitles("(1) OLS No Tariff" "(2) OLS Tariff" "(3) Baseline WLS" "(4) All HS85 WLS" "(5) PPML") ///
    title("Table 1: Baseline Regressions - Dynamic Effect of Pure TPU on Vietnam US Electronics Exports") label replace

*-------------------------------------------------------------------------------
* 6. Figure 2: Dynamic Coefficients Plot (WLS vs PPML)
*-------------------------------------------------------------------------------
coefplot ///
    (m3, label("Baseline WLS") mcolor(navy) ciopts(lcolor(navy))) ///
    (m5, label("PPML") mcolor(cranberry) ciopts(lcolor(cranberry))), ///
    keep(tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3) ///
    vertical yline(0, lcolor(gs8) lpattern(dash)) ///
    coeflabels(tpu_x_exp_lag0 = "t (Current)" ///
               tpu_x_exp_lag1 = "t-1" ///
               tpu_x_exp_lag2 = "t-2" ///
               tpu_x_exp_lag3 = "t-3") ///
    ytitle("Coefficient on TPU_z x US_Exposure") ///
    title("Dynamic Effects of Pure TPU (95% CI, Clustered by HS4)", size(medsmall)) ///
    legend(position(6) cols(2)) scheme(s2color)
graph export "`fig'\stata_fig2_dynamic_beta.png", width(1600) replace

*-------------------------------------------------------------------------------
* 7. Table 2: Heterogeneity Analysis (Unified PPML Specification)
*-------------------------------------------------------------------------------
eststo clear

preserve
keep if is_active_1m == 1 & excl_8541 == 1
bysort hs4_id: keep if _n == 1
summarize us_exposure_2023, detail
local med_exp = r(p50)
restore

gen byte high_exp = (us_exposure_2023 >= `med_exp')
gen byte is_exempt_core = inlist(hs4, "8517", "8523", "8542")
gen byte is_finished_eq = inlist(hs4, "8517", "8528", "8525", "8518", "8508") | inlist(hs4, "8502", "8526", "8543", "8531", "8512")

eststo h1: ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ///
    if is_active_1m == 1 & excl_8541 == 1 & high_exp == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
eststo h2: ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ///
    if is_active_1m == 1 & excl_8541 == 1 & high_exp == 0, absorb(hs4_id ym_dt) vce(cluster hs4_id)
eststo h3: ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ///
    if core_top20 == 1 & is_exempt_core == 0, absorb(hs4_id ym_dt) vce(cluster hs4_id)
eststo h4: ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ///
    if core_top20 == 1 & is_finished_eq == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
eststo h5: ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ///
    if core_top20 == 1 & is_finished_eq == 0, absorb(hs4_id ym_dt) vce(cluster hs4_id)

esttab h1 h2 h3 h4 h5 using "`tab'\stata_table2_heterogeneity.csv", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N r2_p, fmt(0 4) labels("Observations" "Pseudo R-sq")) ///
    mtitles("HighExposure_PPML" "LowExposure_PPML" "NonExempt_PPML" "Finished_PPML" "Parts_PPML") ///
    label replace csv

esttab h1 h2 h3 h4 h5 using "`tab'\stata_table2_heterogeneity.rtf", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N r2_p, fmt(0 4) labels("Observations" "Pseudo R-sq")) ///
    mtitles("(1) High Exposure" "(2) Low Exposure" "(3) Non-Exempt Goods" "(4) Finished Goods" "(5) Parts & Components") ///
    title("Table 2: Heterogeneity Analysis (Unified PPML)") label replace

*-------------------------------------------------------------------------------
* 8. Table 3: Robustness Checks (Incl. 8541 Comparison Column)
*-------------------------------------------------------------------------------
eststo clear

eststo r1: reghdfe ln_export tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ///
    [aw=vn_export_usa_2023] if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)

eststo r2: reghdfe ln_export lntpu_x_exp_lag0 lntpu_x_exp_lag1 lntpu_x_exp_lag2 lntpu_x_exp_lag3 tariff_eff ///
    [aw=vn_export_usa_2023] if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)

eststo r3: reghdfe ln_export_w tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff_w ///
    [aw=vn_export_usa_2023] if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)

eststo r4: reghdfe ln_export tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ///
    [aw=vn_export_usa_2023] if core_top20 == 1 & is_tet == 0, absorb(hs4_id ym_dt) vce(cluster hs4_id)

eststo r5: reghdfe ln_export tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ///
    if core_top20 == 1 & hs4 != "8523", absorb(hs4_id ym_dt) vce(cluster hs4_id)

eststo r6: ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ///
    if core_top20 == 1 & hs4 != "8517", absorb(hs4_id ym_dt) vce(cluster hs4_id)

eststo r7: reghdfe ln_export tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ///
    [aw=vn_export_usa_2023] if is_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)

esttab r1 r2 r3 r4 r5 r6 r7 using "`tab'\stata_table3_robustness.csv", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    rename(tariff_eff_w tariff_eff) ///
    stats(N r2_a, fmt(0 4)) ///
    mtitles("Baseline_WLS" "lnTPU_WLS" "Winsor1pct_WLS" "ExclTet_WLS" "Excl8523_OLS" "Excl8517_PPML" "Incl8541_WLS") ///
    label replace csv

esttab r1 r2 r3 r4 r5 r6 r7 using "`tab'\stata_table3_robustness.rtf", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    rename(tariff_eff_w tariff_eff) ///
    stats(N r2_a, fmt(0 4)) ///
    mtitles("(1) Baseline WLS" "(2) ln(TPU) WLS" "(3) 1% Winsor" "(4) Excl. Tet" "(5) Excl. 8523 OLS" "(6) Excl. 8517 PPML" "(7) Incl. Solar 8541") ///
    title("Table 3: Robustness Checks & Solar 8541 Sensitivity") label replace

*-------------------------------------------------------------------------------
* 9. Table 4: Time Placebo Test (Shift 2025-2026 Shock Back 24 Months to 2023.01-2024.09)
*-------------------------------------------------------------------------------
preserve
sort hs4_id ym_dt
by hs4_id: gen plac_tpu_lag0 = F24.tpu_z
by hs4_id: gen plac_tpu_lag1 = F23.tpu_z
by hs4_id: gen plac_tpu_lag2 = F22.tpu_z
by hs4_id: gen plac_tpu_lag3 = F21.tpu_z

forvalues k = 0/3 {
    gen plac_x_exp_lag`k' = plac_tpu_lag`k' * us_exposure_2023
}

eststo clear
eststo p1: reghdfe ln_export plac_x_exp_lag0 plac_x_exp_lag1 plac_x_exp_lag2 plac_x_exp_lag3 tariff_eff ///
    [aw=vn_export_usa_2023] if core_top20 == 1 & ym_dt <= tm(2024m9), absorb(hs4_id ym_dt) vce(cluster hs4_id)
eststo p2: ppmlhdfe exp_musd plac_x_exp_lag0 plac_x_exp_lag1 plac_x_exp_lag2 plac_x_exp_lag3 tariff_eff ///
    if core_top20 == 1 & ym_dt <= tm(2024m9), absorb(hs4_id ym_dt) vce(cluster hs4_id)

esttab p1 p2 using "`tab'\stata_table4_placebo.csv", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N r2_a, fmt(0 4)) ///
    mtitles("Placebo_WLS" "Placebo_PPML") ///
    label replace csv

esttab p1 p2 using "`tab'\stata_table4_placebo.rtf", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N r2_a, fmt(0 4)) ///
    mtitles("(1) Time Placebo WLS" "(2) Time Placebo PPML") ///
    title("Table 4: Time Placebo Test (24-Month Shifted Shock on Pre-Period 2023.01-2024.09)") label replace
restore

*-------------------------------------------------------------------------------
* 10. Figure 3: 500-Iteration Permutation Placebo Test (Shuffling US_Exposure)
*-------------------------------------------------------------------------------
set seed 20261127
keep if core_top20 == 1
quietly reghdfe ln_export tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ///
    [aw=vn_export_usa_2023], absorb(hs4_id ym_dt)
local true_b0 = _b[tpu_x_exp_lag0]

tempfile base_panel
save `base_panel', replace

bysort hs4_id: keep if _n == 1
keep hs4_id us_exposure_2023
rename us_exposure_2023 exp_orig
gen int prod_idx = _n
tempfile prod_map
save `prod_map', replace

tempfile perm_res
postfile pf int iter double b0_perm using `perm_res', replace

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

        merge 1:m hs4_id using `base_panel', nogen
        gen double p_lag0 = tpu_z_lag0 * exp_perm
        gen double p_lag1 = tpu_z_lag1 * exp_perm
        gen double p_lag2 = tpu_z_lag2 * exp_perm
        gen double p_lag3 = tpu_z_lag3 * exp_perm
        reghdfe ln_export p_lag0 p_lag1 p_lag2 p_lag3 tariff_eff [aw=vn_export_usa_2023], absorb(hs4_id ym_dt)
        post pf (`i') (_b[p_lag0])
    }
}
postclose pf

use `perm_res', clear
count if b0_perm >= `true_b0'
local p_one = string(r(N)/500, "%5.3f")
count if abs(b0_perm) >= abs(`true_b0')
local p_two = string(r(N)/500, "%5.3f")
local b0_str = string(`true_b0', "%5.3f")

twoway ///
    (kdensity b0_perm, lcolor(navy) lwidth(medthick)), ///
    xline(`true_b0', lcolor(cranberry) lpattern(dash) lwidth(medthick)) ///
    xline(0, lcolor(gs10) lpattern(dot)) ///
    xtitle("Placebo Contemporaneous Coefficient (beta_0)") ///
    ytitle("Kernel Density") ///
    title("500-Iteration Permutation Placebo Test (Baseline WLS)", size(medsmall)) ///
    subtitle("True beta_0 = `b0_str' (One-sided p = `p_one', Two-sided p = `p_two')", size(small)) ///
    scheme(s2color)
graph export "`fig'\stata_fig3_permutation_placebo.png", width(1600) replace

use "`proc'\panel_hs85_monthly.dta", clear

log close
