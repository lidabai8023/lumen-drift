*===============================================================================
* 跨行业机制对照与中越关税楔子专题分析：HS 85 电子 vs HS 61+62 服装（2023.01-2026.09）
* 检验核心机制：为何同一时期越南在 HS85 发生强力抢跑与持续替代，而 HS61+62 总体为零/负向？
*===============================================================================
version 19.5
clear all
set more off
set varabbrev off

local root "C:\Users\Mayn\.gemini\antigravity\scratch\vietnam-tpu-electronics-research"
local proc "`root'\data\processed"
local tab  "`root'\output\tables"
local fig  "`root'\output\figures"
local scr  "`root'\scripts"

capture log close
log using "`scr'\09_stata_cross_sector_china.log", replace text

capture program drop add_clust_stats
program define add_clust_stats, eclass
    args varname
    capture confirm scalar e(N_clust)
    if _rc == 0 {
        local G = e(N_clust)
        estadd scalar n_clust = `G'
        capture local b = _b[`varname']
        if _rc == 0 {
            local tval = abs(_b[`varname'] / _se[`varname'])
            estadd scalar p_t_small = 2 * ttail(`G' - 1, `tval')
        }
    }
end

*-------------------------------------------------------------------------------
* 1. 构建两大产业月度加权税率与美国市场份额对比数据（用于表 5 与图 3）
*-------------------------------------------------------------------------------
* (A) HS85 Electronics (Active G=98)
import delimited using "`proc'\panel_hs85_hs6_monthly.csv", varnames(1) bindquotes(strict) stringcols(1 2 13 16) clear encoding(utf8)
gen ym_dt = monthly(ym, "YM")
format ym_dt %tm
encode hs6, gen(hs6_id)
bysort hs6_id: egen double mean_val_m = mean(customs_value / 1e6)
gen byte is_solar  = inlist(hs6, "854142", "854143")
gen byte active_1m = (mean_val_m >= 1.0 & !is_solar & !missing(us_exposure_2023))

preserve
keep if active_1m == 1
collapse (sum) customs_value calc_duties us_imp_china cn_calc_duties us_imp_world, by(ym ym_dt)
gen str12 sector      = "HS85_Elec"
gen double vn_tar_85  = (calc_duties / customs_value) * 100
gen double cn_tar_85  = (cn_calc_duties / us_imp_china) * 100
gen double wedge_85   = cn_tar_85 - vn_tar_85
gen double vn_sh_85   = (customs_value / us_imp_world) * 100
gen double cn_sh_85   = (us_imp_china / us_imp_world) * 100
tempfile m_hs85
save `m_hs85', replace
restore

* Store HS85 Excl. 852351 ExogChina benchmark estimate for cross-sector Table 6 col (1)
gen byte excl_ssd  = (active_1m == 1 & hs6 != "852351")
gen byte p_threat  = (ym_dt >= tm(2024m11) & ym_dt <= tm(2025m3))
gen byte p_ieepa   = (ym_dt >= tm(2025m4)  & ym_dt <= tm(2025m12))
gen byte p_2026    = (ym_dt >= tm(2026m1))
gen double did_thr = us_exposure_2023 * p_threat
gen double did_iee = us_exposure_2023 * p_ieepa
gen double did_26  = us_exposure_2023 * p_2026
gen double cn_thr  = cn_share_us_imp_2023 * p_threat
gen double cn_iee  = cn_share_us_imp_2023 * p_ieepa
gen double cn_26   = cn_share_us_imp_2023 * p_2026
eststo clear
eststo cs_hs85: ppmlhdfe customs_value did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if excl_ssd == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

* (B) HS61+62 Apparel (Active G=101)
import delimited using "`proc'\panel_apparel_hs6_monthly.csv", varnames(1) bindquotes(strict) stringcols(1 2 19 20 21) clear encoding(utf8)
gen ym_dt = monthly(ym, "YM")
format ym_dt %tm
encode hs6, gen(id)
xtset id ym_dt

gen double exp_musd    = customs_value / 1e6
gen double cn_exp_musd = us_imp_china / 1e6
gen byte   ch_num      = real(chapter)
bysort id: egen double mean_val_m = mean(exp_musd)
gen byte active_1m = (mean_val_m >= 1.0 & !missing(us_exposure_2023))

preserve
keep if active_1m == 1
collapse (sum) customs_value calc_duties us_imp_china cn_calc_duties us_imp_world, by(ym ym_dt)
gen double vn_tar_app = (calc_duties / customs_value) * 100
gen double cn_tar_app = (cn_calc_duties / us_imp_china) * 100
gen double wedge_app  = cn_tar_app - vn_tar_app
gen double vn_sh_app  = (customs_value / us_imp_world) * 100
gen double cn_sh_app  = (us_imp_china / us_imp_world) * 100
merge 1:1 ym ym_dt using `m_hs85', nogen
sort ym_dt
export delimited ym vn_tar_85 cn_tar_85 wedge_85 vn_sh_85 cn_sh_85 vn_tar_app cn_tar_app wedge_app vn_sh_app cn_sh_app ///
    using "`tab'\hs6_table5_china_vn_tariffs.csv", replace

*-------------------------------------------------------------------------------
* 2. 图 3：HS85 vs Apparel 中越实收税率与美进口份额对比双图
*-------------------------------------------------------------------------------
twoway ///
    (line cn_tar_85 ym_dt, lcolor(cranberry) lwidth(medthick)) ///
    (line vn_tar_85 ym_dt, lcolor(navy) lwidth(medthick)) ///
    (line cn_tar_app ym_dt, lcolor(orange_red) lpattern(dash) lwidth(medthin)) ///
    (line vn_tar_app ym_dt, lcolor(teal) lpattern(dash) lwidth(medthin)), ///
    xline(`=tm(2025m4)', lcolor(gs8) lpattern(shortdash)) ///
    xline(`=tm(2026m1)', lcolor(gs10) lpattern(dot)) ///
    xlabel(`=tm(2023m1)' `=tm(2024m1)' `=tm(2025m1)' `=tm(2025m4)' `=tm(2026m1)' `=tm(2026m9)', format(%tmCY.m) angle(30) labsize(small)) ///
    ylabel(0(15)75, angle(0) labsize(small)) ///
    ytitle("Weighted Effective Tariff (%)", size(small) margin(r=2)) ///
    xtitle("") ///
    title("Panel A: US Effective Tariffs (China vs Vietnam)", size(small)) ///
    legend(order(1 "China HS85" 2 "Vietnam HS85" 3 "China Apparel" 4 "Vietnam Apparel") position(6) cols(2) size(vsmall) symxsize(5)) ///
    graphregion(margin(l=2 r=3 t=2 b=1)) scheme(s2color) name(pA, replace)

twoway ///
    (line cn_sh_85 ym_dt, lcolor(cranberry) lwidth(medthick)) ///
    (line vn_sh_85 ym_dt, lcolor(navy) lwidth(medthick)) ///
    (line cn_sh_app ym_dt, lcolor(orange_red) lpattern(dash) lwidth(medthin)) ///
    (line vn_sh_app ym_dt, lcolor(teal) lpattern(dash) lwidth(medthin)), ///
    xline(`=tm(2025m4)', lcolor(gs8) lpattern(shortdash)) ///
    xline(`=tm(2026m1)', lcolor(gs10) lpattern(dot)) ///
    xlabel(`=tm(2023m1)' `=tm(2024m1)' `=tm(2025m1)' `=tm(2025m4)' `=tm(2026m1)' `=tm(2026m9)', format(%tmCY.m) angle(30) labsize(small)) ///
    ylabel(0(10)40, angle(0) labsize(small)) ///
    ytitle("Share in US Imports (%)", size(small) margin(r=2)) ///
    xtitle("") ///
    title("Panel B: US Import Market Share (China vs Vietnam)", size(small)) ///
    legend(order(1 "China HS85" 2 "Vietnam HS85" 3 "China Apparel" 4 "Vietnam Apparel") position(6) cols(2) size(vsmall) symxsize(5)) ///
    graphregion(margin(l=2 r=3 t=2 b=1)) scheme(s2color) name(pB, replace)

graph combine pA pB, cols(2) xsize(10) ysize(4.5) ///
    title("Electronics (HS 85) vs Apparel (HS 61+62): Tariff Wedge & US Share Reallocation", size(medsmall)) ///
    subtitle("Vertical lines: 2025.04 IEEPA Shock & 2026.01 Post-SCOTUS Transition (Census Data)", size(small)) ///
    scheme(s2color)
graph export "`fig'\hs6_fig3_sector_tariff_wedge_share.png", width(2200) replace
restore

*-------------------------------------------------------------------------------
* 3. 表 6：跨行业（HS85 vs HS61+62 服装）与服装内部中国份额异质性对比表
*-------------------------------------------------------------------------------
preserve
keep if active_1m == 1 & ym_dt == tm(2024m1)
summarize cn_share_us_imp_2023, detail
local app_med_cn = r(p50)
restore

gen byte high_cn_share = (cn_share_us_imp_2023 >= `app_med_cn')
gen byte p_threat = (ym_dt >= tm(2024m11) & ym_dt <= tm(2025m3))
gen byte p_ieepa  = (ym_dt >= tm(2025m4)  & ym_dt <= tm(2025m12))
gen byte p_2026   = (ym_dt >= tm(2026m1))

gen double did_thr = us_exposure_2023 * p_threat
gen double did_iee = us_exposure_2023 * p_ieepa
gen double did_26  = us_exposure_2023 * p_2026
gen double cn_thr  = cn_share_us_imp_2023 * p_threat
gen double cn_iee  = cn_share_us_imp_2023 * p_ieepa
gen double cn_26   = cn_share_us_imp_2023 * p_2026

label var did_thr            "VN Exposure x Threat (2024.11-2025.03)"
label var did_iee            "VN Exposure x IEEPA Shock (2025.04-2025.12)"
label var did_26             "VN Exposure x Transition/301 (2026.01-2026.09)"
label var cn_thr             "China 2023 Share x Threat"
label var cn_iee             "China 2023 Share x IEEPA Shock"
label var cn_26              "China 2023 Share x Transition/301"
label var tariff_eff         "VN Effective Tariff Rate"
label var cn_vn_tariff_wedge "CN-VN Tariff Wedge (tau_CN - tau_VN)"
label var ln_us_imp_china    "ln(US Imports from China)"
label var ln_us_imp_row      "ln(US Imports from RoW)"

eststo a1: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ///
    if active_1m == 1, absorb(id#month_num ym_dt) vce(cluster id) nolog
add_clust_stats did_iee

eststo a2: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row ///
    if active_1m == 1, absorb(id#month_num ym_dt) vce(cluster id) nolog
add_clust_stats did_iee

eststo a3: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1, absorb(id#month_num ym_dt) vce(cluster id) nolog
add_clust_stats did_iee

eststo a4: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & high_cn_share == 1, absorb(id#month_num ym_dt) vce(cluster id) nolog
add_clust_stats did_iee

eststo a5: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & high_cn_share == 0, absorb(id#month_num ym_dt) vce(cluster id) nolog
add_clust_stats did_iee

eststo a6: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & ch_num == 61, absorb(id#month_num ym_dt) vce(cluster id) nolog
add_clust_stats did_iee

eststo a7: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & ch_num == 62, absorb(id#month_num ym_dt) vce(cluster id) nolog
add_clust_stats did_iee

eststo a8: ppmlhdfe cn_exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1, absorb(id#month_num ym_dt) vce(cluster id) nolog
add_clust_stats did_iee

esttab cs_hs85 a1 a2 a3 a4 a5 a6 a7 a8 using "`tab'\hs6_table6_apparel_contrast.csv", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N n_clust p_t_small r2_p, fmt(0 0 4 4) labels("Observations" "Clusters (HS6)" "Small-Cluster t(G-1) p (IEEPA)" "Pseudo R-sq")) ///
    mtitles("HS85_Ex852351_G97" "Apparel_Base_G101" "Apparel_EndogCtrl" "Apparel_ExogCN" "Apparel_HighCN_G50" "Apparel_LowCN_G51" "Apparel_Ch61_Knit" "Apparel_Ch62_Woven" "Apparel_CN_Exp") ///
    label replace csv

esttab cs_hs85 a1 a2 a3 a4 a5 a6 a7 a8 using "`tab'\hs6_table6_apparel_contrast.rtf", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N n_clust p_t_small r2_p, fmt(0 0 4 4) labels("Observations" "Clusters (HS6)" "Small-Cluster t(G-1) p (IEEPA)" "Pseudo R-sq")) ///
    mtitles("(1) HS85 Ex.852351" "(2) Apparel Base" "(3) Apparel EndogCtrl" "(4) Apparel ExogCN" "(5) Apparel HighCN" "(6) Apparel LowCN" "(7) Ch.61 Knitted" "(8) Ch.62 Woven" "(9) China Apparel Exp") ///
    title("Table 6: Cross-Sector Comparison (HS 85 Electronics vs HS 61+62 Apparel Benchmark)") label replace

log close
