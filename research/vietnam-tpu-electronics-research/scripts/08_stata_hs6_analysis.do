*===============================================================================
* HS6 细分产品维度实证分析：连续型 DID + 外生中国控制 + 机制检验 + 反向替代 + 事件研究
* 数据粒度：HS6 (Active >= $1M/mo 剔除双反光伏 854142/854143 后 G=98 / 97 聚类)
* 外生中国控制：前定 2023 中国占美进口份额赛马 (cn_share_us_imp_2023 x Period) + 实测中越关税楔子 (cn_vn_tariff_wedge)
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
log using "`scr'\08_stata_hs6_analysis.log", replace text

*-------------------------------------------------------------------------------
* 1. 导入 TPU 滞后对数并构建 HS6 面板 (.dta)
*-------------------------------------------------------------------------------
import delimited using "`proc'\tpu_monthly.csv", varnames(1) stringcols(1 2) clear encoding(utf8)
gen double ln_tpu_lag0 = ln(tpu)
forvalues k = 1/3 {
    gen double ln_tpu_lag`k' = ln(tpu_lag`k')
}
keep ym ln_tpu_lag0 ln_tpu_lag1 ln_tpu_lag2 ln_tpu_lag3
tempfile tpu_extra
save `tpu_extra', replace

import delimited using "`proc'\panel_hs85_hs6_monthly.csv", varnames(1) bindquotes(strict) stringcols(1 2 13 16) clear encoding(utf8)
merge m:1 ym using `tpu_extra', nogen keep(match)

gen ym_dt = monthly(ym, "YM")
format ym_dt %tm
encode hs6, gen(hs6_id)
xtset hs6_id ym_dt

* 基础尺度与外生/滞后控制变量
gen double exp_musd       = customs_value / 1e6
gen double cn_exp_musd    = us_imp_china / 1e6
gen double tariff_pct     = tariff_eff * 100
gen double cn_tariff_pct  = cn_tariff_eff * 100
gen double cn_vn_wedge_pp = cn_vn_tariff_wedge * 100
gen double ln_exp1        = ln(1 + customs_value)
gen double L_ln_china     = L.ln_us_imp_china
gen double L_ln_row       = L.ln_us_imp_row
forvalues k = 0/3 {
    gen double lntpu_x_exp_lag`k' = ln_tpu_lag`k' * us_exposure_2023
    gen double cn_lntpu_lag`k'    = ln_tpu_lag`k' * cn_share_us_imp_2023
}

* 样本过滤与离群产品识别
bysort hs6_id: egen double mean_val_m = mean(exp_musd)
bysort hs6_id: egen int    n_zero     = total(customs_value == 0)
gen byte is_solar    = inlist(hs6, "854142", "854143")
gen byte active_1m   = (mean_val_m >= 1.0 & !is_solar & !missing(us_exposure_2023))
gen byte active_05m  = (mean_val_m >= 0.5 & !is_solar & !missing(us_exposure_2023))
gen byte active_nz1m = (active_1m == 1 & n_zero == 0)
gen byte excl_ssd    = (active_1m == 1 & hs6 != "852351")
gen byte excl_mega   = (active_1m == 1 & !inlist(hs6, "852351", "851762", "851713"))
gen byte incl_solar  = (mean_val_m >= 1.0 & !missing(us_exposure_2023))

* 机制分组变量
gen byte is_finished = inlist(hs4,"8508","8509","8510","8516","8517","8518") | inlist(hs4,"8519","8521","8525","8527","8528")

bysort hs6_id: egen double tar_pre    = mean(cond(ym_dt <= tm(2024m10), tariff_eff, .))
bysort hs6_id: egen double tar_25peak = mean(cond(ym_dt >= tm(2025m4) & ym_dt <= tm(2025m12), tariff_eff, .))
bysort hs6_id: egen double tar_26     = mean(cond(ym_dt >= tm(2026m1), tariff_eff, .))
gen double d_tar = tar_25peak - tar_pre

bysort hs6_id: egen double cn_tar_25peak = mean(cond(ym_dt >= tm(2025m4) & ym_dt <= tm(2025m12), cn_tariff_eff, .))
bysort hs6_id: egen double wedge_25      = mean(cond(ym_dt >= tm(2025m4) & ym_dt <= tm(2025m12), cn_vn_tariff_wedge, .))

bysort hs6_id: egen double val_23 = mean(cond(ym_dt <= tm(2023m12), exp_musd, .))
bysort hs6_id: egen double val_25 = mean(cond(ym_dt >= tm(2025m4) & ym_dt <= tm(2025m12), exp_musd, .))
bysort hs6_id: egen double val_26 = mean(cond(ym_dt >= tm(2026m1), exp_musd, .))
gen double g_25_23 = (val_25 / val_23 - 1) * 100
gen double g_26_23 = (val_26 / val_23 - 1) * 100

preserve
keep if active_1m == 1 & ym_dt == tm(2024m1)
summarize d_tar, detail
local med_dtar = r(p50)
summarize vn_share_us_imp_2023, detail
local med_vnsh = r(p50)
summarize cn_share_us_imp_2023, detail
local med_cnsh = r(p50)
restore
display "HS6 Active (G=98) Cutoffs: med_dtar=`med_dtar' | med_vnsh=`med_vnsh' | med_cnsh=`med_cnsh'"

gen byte high_tar_hit  = (d_tar >= `med_dtar')
gen byte non_exempt    = (d_tar >= 0.05)
gen byte low_vn_share  = (vn_share_us_imp_2023 < `med_vnsh')
gen byte high_cn_share = (cn_share_us_imp_2023 >= `med_cnsh')

* 政策阶段与交互项（越南敞口 + 中国2023前定份额赛马）
gen byte post_2504 = (ym_dt >= tm(2025m4))
gen byte p_threat  = (ym_dt >= tm(2024m11) & ym_dt <= tm(2025m3))
gen byte p_ieepa   = (ym_dt >= tm(2025m4)  & ym_dt <= tm(2025m12))
gen byte p_2026    = (ym_dt >= tm(2026m1))

gen double did_post2504 = us_exposure_2023 * post_2504
gen double did_thr      = us_exposure_2023 * p_threat
gen double did_iee      = us_exposure_2023 * p_ieepa
gen double did_26       = us_exposure_2023 * p_2026

gen double did_thr_sh   = vn_share_us_imp_2023 * p_threat
gen double did_iee_sh   = vn_share_us_imp_2023 * p_ieepa
gen double did_26_sh    = vn_share_us_imp_2023 * p_2026

gen double cn_thr       = cn_share_us_imp_2023 * p_threat
gen double cn_iee       = cn_share_us_imp_2023 * p_ieepa
gen double cn_26        = cn_share_us_imp_2023 * p_2026

* 变量标签
label var exp_musd              "VN Exports (USD Millions)"
label var cn_exp_musd           "China Exports to US (USD Millions)"
label var ln_exp1               "ln(Exports + 1)"
label var tariff_eff            "VN Effective Tariff Rate"
label var tariff_pct            "VN Effective Tariff Rate (%)"
label var cn_tariff_eff         "China Effective Tariff Rate"
label var cn_tariff_pct         "China Effective Tariff Rate (%)"
label var cn_vn_tariff_wedge    "CN-VN Tariff Wedge (tau_CN - tau_VN)"
label var cn_vn_wedge_pp        "CN-VN Tariff Wedge (pp)"
label var us_exposure_2023      "VN US Exposure (2023 Comtrade)"
label var vn_share_us_imp_2023  "VN Share in US Imports (2023)"
label var cn_share_us_imp_2023  "China Share in US Imports (2023)"
label var ln_us_imp_china       "ln(US Imports from China)"
label var ln_us_imp_row         "ln(US Imports from RoW)"
label var tpu_z                 "TPU Index (Std.)"
label var did_post2504          "VN Exposure x Post (2025.04+)"
label var did_thr               "VN Exposure x Threat (2024.11-2025.03)"
label var did_iee               "VN Exposure x IEEPA Shock (2025.04-2025.12)"
label var did_26                "VN Exposure x Transition/301 (2026.01-2026.09)"
label var cn_thr                "China 2023 Share x Threat"
label var cn_iee                "China 2023 Share x IEEPA Shock"
label var cn_26                 "China 2023 Share x Transition/301"
label var tpu_x_exp_lag0        "TPU_t x VN Exposure"
label var tpu_x_exp_lag1        "TPU_{t-1} x VN Exposure"
label var tpu_x_exp_lag2        "TPU_{t-2} x VN Exposure"
label var tpu_x_exp_lag3        "TPU_{t-3} x VN Exposure"
label var cn_tpu_lag0           "TPU_t x China 2023 Share"
label var cn_tpu_lag1           "TPU_{t-1} x China 2023 Share"
label var cn_tpu_lag2           "TPU_{t-2} x China 2023 Share"
label var cn_tpu_lag3           "TPU_{t-3} x China 2023 Share"

save "`proc'\panel_hs85_hs6_monthly.dta", replace

* 聚类自由度与小样本 t(G-1) p 值辅助程序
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
* 2. 表 0 & 表 0B：HS6 描述性统计与核心 25 大 HS6 产品解剖表
*-------------------------------------------------------------------------------
preserve
keep if active_1m == 1
estpost summarize exp_musd cn_exp_musd tariff_pct cn_tariff_pct cn_vn_wedge_pp us_exposure_2023 vn_share_us_imp_2023 cn_share_us_imp_2023 ln_us_imp_china ln_us_imp_row tpu_z, detail
esttab using "`tab'\hs6_table0_desc.csv", ///
    cells("count mean sd min p50 max") noobs replace csv label
esttab using "`tab'\hs6_table0_desc.rtf", ///
    cells("count(fmt(0)) mean(fmt(3)) sd(fmt(3)) min(fmt(3)) p50(fmt(3)) max(fmt(3))") ///
    noobs replace label title("HS6 Table 0: Summary Statistics (Active HS6 >= $1M/mo Excl. Solar, N=4,410, G=98)")
restore

preserve
keep if ym_dt == tm(2024m1) & incl_solar == 1
gsort -mean_val_m
keep in 1/25
keep hs6 hs4 rank_by_usa_2023 mean_val_m us_exposure_2023 vn_share_us_imp_2023 cn_share_us_imp_2023 tar_pre tar_25peak tar_26 cn_tar_25peak wedge_25 d_tar g_25_23 g_26_23 is_solar is_finished hs6_desc
export delimited using "`tab'\hs6_table0b_top_products.csv", replace
restore

*-------------------------------------------------------------------------------
* 3. 表 1：HS6 基准回归（7 列递进：无控制 -> 关税楔子 -> 外生中国赛马 -> +RoW -> Excl.852351 -> 对撞诊断）
*-------------------------------------------------------------------------------
eststo clear

eststo b1: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ///
    if active_1m == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo b2: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo b3: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo b4: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ln_us_imp_row ///
    if active_1m == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo b5: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if excl_ssd == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo b6: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ln_us_imp_row ///
    if excl_ssd == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo b7: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row ///
    if active_1m == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

esttab b1 b2 b3 b4 b5 b6 b7 using "`tab'\hs6_table1_baseline.csv", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N n_clust p_t_small r2_p, fmt(0 0 4 4) labels("Observations" "Clusters (HS6)" "Small-Cluster t(G-1) p (IEEPA)" "Pseudo R-sq")) ///
    mtitles("Base_G98" "Wedge_G98" "ExogChina_G98" "ExogChina_RoW_G98" "ExogChina_G97" "ExogChina_RoW_G97" "EndogCollider_G98") ///
    label replace csv

esttab b1 b2 b3 b4 b5 b6 b7 using "`tab'\hs6_table1_baseline.rtf", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N n_clust p_t_small r2_p, fmt(0 0 4 4) labels("Observations" "Clusters (HS6)" "Small-Cluster t(G-1) p (IEEPA)" "Pseudo R-sq")) ///
    mtitles("(1) Base G98" "(2) +Tariff Wedge" "(3) +Exog China (Main G98)" "(4) +Exog China & RoW" "(5) Excl.852351 (Main G97)" "(6) Excl.852351 +RoW" "(7) Endog Collider Diag") ///
    title("HS6 Table 1: Baseline Regressions with Exogenous China Horse Race & Tariff Wedge (2023.01-2026.09)") label replace

*-------------------------------------------------------------------------------
* 4. 表 2：HS6 机制与异质性检验（全部纳入外生中国份额赛马 + 关税楔子，含高加税 x 高中国份额双重打击分解）
*-------------------------------------------------------------------------------
eststo clear

eststo h1: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & high_tar_hit == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo h2: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if excl_ssd == 1 & high_tar_hit == 0, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo h3: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & is_finished == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo h4: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if excl_ssd == 1 & is_finished == 0, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo h5: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if excl_ssd == 1 & high_cn_share == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo h6: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if excl_ssd == 1 & high_cn_share == 0, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo h7: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & high_tar_hit == 1 & high_cn_share == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo h8: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & high_tar_hit == 1 & high_cn_share == 0, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

esttab h1 h2 h3 h4 h5 h6 h7 h8 using "`tab'\hs6_table2_heterogeneity.csv", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N n_clust p_t_small r2_p, fmt(0 0 4 4) labels("Observations" "Clusters (HS6)" "Small-Cluster t(G-1) p (IEEPA)" "Pseudo R-sq")) ///
    mtitles("HighTarHit_G49" "LowTar_Ex852351_G48" "Finished_G41" "Parts_Ex852351_G56" "HighCNShare_G49" "LowCNShare_G48" "HighTar_HighCN_G23" "HighTar_LowCN_G26") ///
    label replace csv

esttab h1 h2 h3 h4 h5 h6 h7 h8 using "`tab'\hs6_table2_heterogeneity.rtf", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N n_clust p_t_small r2_p, fmt(0 0 4 4) labels("Observations" "Clusters (HS6)" "Small-Cluster t(G-1) p (IEEPA)" "Pseudo R-sq")) ///
    mtitles("(1) High Tariff (49)" "(2) Low Tariff Ex.852351 (48)" "(3) Finished (41)" "(4) Parts Ex.852351 (56)" "(5) High China Share (49)" "(6) Low China Share (48)" "(7) HighTar x HighCN (23)" "(8) HighTar x LowCN (26)") ///
    title("HS6 Table 2: Mechanism & Double-Hit Heterogeneity (PPML + Exogenous China Controls)") label replace

*-------------------------------------------------------------------------------
* 4B. 表 2B：镜像反向检验（被解释变量换为中国对美出口 cn_exp_musd）
*-------------------------------------------------------------------------------
eststo clear

eststo rev1: ppmlhdfe cn_exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo rev2: ppmlhdfe cn_exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if excl_ssd == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo rev3: ppmlhdfe cn_exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & high_tar_hit == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo rev4: ppmlhdfe cn_exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if excl_ssd == 1 & is_finished == 0, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo rev5: ppmlhdfe cn_exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if excl_ssd == 1 & high_cn_share == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

esttab rev1 rev2 rev3 rev4 rev5 using "`tab'\hs6_table2b_china_reverse.csv", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N n_clust p_t_small r2_p, fmt(0 0 4 4) labels("Observations" "Clusters (HS6)" "Small-Cluster t(G-1) p (IEEPA)" "Pseudo R-sq")) ///
    mtitles("CN_Exp_G98" "CN_Exp_G97_Ex852351" "CN_Exp_HighTar_G49" "CN_Exp_Parts_G56" "CN_Exp_HighCN_G49") ///
    label replace csv

esttab rev1 rev2 rev3 rev4 rev5 using "`tab'\hs6_table2b_china_reverse.rtf", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N n_clust p_t_small r2_p, fmt(0 0 4 4) labels("Observations" "Clusters (HS6)" "Small-Cluster t(G-1) p (IEEPA)" "Pseudo R-sq")) ///
    mtitles("(1) China Exp G98" "(2) China Exp G97" "(3) China Exp HighTar G49" "(4) China Exp Parts G56" "(5) China Exp HighCN G49") ///
    title("HS6 Table 2B: Reverse Substitution Test (Dependent Variable: US Imports from China)") label replace

*-------------------------------------------------------------------------------
* 5. 表 3A & 表 3B：HS6 稳健性矩阵与连续月度 Iacoviello TPU 滞后赛马回归
*-------------------------------------------------------------------------------
eststo clear

eststo r1: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if excl_ssd == 1, absorb(hs6_id ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo r2: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_nz1m == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo r3: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_05m == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo r4: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if excl_mega == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo r5: ppmlhdfe exp_musd did_thr_sh did_iee_sh did_26_sh cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee_sh

eststo r6: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if excl_ssd == 1 & is_tet == 0, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo r7: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if incl_solar == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo r8: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff cn_vn_tariff_wedge L_ln_china L_ln_row ///
    if excl_ssd == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

esttab r1 r2 r3 r4 r5 r6 r7 r8 using "`tab'\hs6_table3_robustness.csv", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    rename(did_thr_sh did_thr did_iee_sh did_iee did_26_sh did_26) ///
    stats(N n_clust p_t_small r2_p, fmt(0 0 4 4) labels("Observations" "Clusters (HS6)" "Small-Cluster t(G-1) p (IEEPA)" "Pseudo R-sq")) ///
    mtitles("SimpleFE_G97" "ZeroFree_G87" "Active05M_G116" "ExclMega3_G95" "CensusVNShare_G98" "ExclTet_G97" "InclSolar_G100" "LaggedCtrl_G97") ///
    label replace csv

esttab r1 r2 r3 r4 r5 r6 r7 r8 using "`tab'\hs6_table3_robustness.rtf", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    rename(did_thr_sh did_thr did_iee_sh did_iee did_26_sh did_26) ///
    stats(N n_clust p_t_small r2_p, fmt(0 0 4 4) labels("Observations" "Clusters (HS6)" "Small-Cluster t(G-1) p (IEEPA)" "Pseudo R-sq")) ///
    mtitles("(1) SimpleFE Ex.852351" "(2) Zero-Free G87" "(3) Active >=$0.5M G116" "(4) Excl. Mega-3 G95" "(5) Census US Share" "(6) Excl. Tet G97" "(7) Incl. Solar G100" "(8) Lagged Partner Ctrl") ///
    title("HS6 Table 3A: Robustness Checks (PPML + Exogenous China Controls)") label replace

* 表 3B：连续月度 TPU 指数分布滞后（越南敞口 vs 中国2023份额同台赛马）
eststo clear

eststo t1: ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ///
    if active_1m == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
estadd scalar sum_tpu = r(estimate)
estadd scalar sum_p   = r(p)
estadd scalar n_clust = e(N_clust)

eststo t2: ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 ///
    cn_tpu_lag0 cn_tpu_lag1 cn_tpu_lag2 cn_tpu_lag3 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
estadd scalar sum_tpu = r(estimate)
estadd scalar sum_p   = r(p)
lincom cn_tpu_lag0 + cn_tpu_lag1 + cn_tpu_lag2 + cn_tpu_lag3
estadd scalar sum_cntpu = r(estimate)
estadd scalar sum_cnp   = r(p)
estadd scalar n_clust   = e(N_clust)

eststo t3: ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 ///
    cn_tpu_lag0 cn_tpu_lag1 cn_tpu_lag2 cn_tpu_lag3 tariff_eff cn_vn_tariff_wedge ///
    if excl_ssd == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
estadd scalar sum_tpu = r(estimate)
estadd scalar sum_p   = r(p)
lincom cn_tpu_lag0 + cn_tpu_lag1 + cn_tpu_lag2 + cn_tpu_lag3
estadd scalar sum_cntpu = r(estimate)
estadd scalar sum_cnp   = r(p)
estadd scalar n_clust   = e(N_clust)

eststo t4: ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 ///
    cn_tpu_lag0 cn_tpu_lag1 cn_tpu_lag2 cn_tpu_lag3 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & high_tar_hit == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
estadd scalar sum_tpu = r(estimate)
estadd scalar sum_p   = r(p)
lincom cn_tpu_lag0 + cn_tpu_lag1 + cn_tpu_lag2 + cn_tpu_lag3
estadd scalar sum_cntpu = r(estimate)
estadd scalar sum_cnp   = r(p)
estadd scalar n_clust   = e(N_clust)

eststo t5: ppmlhdfe exp_musd lntpu_x_exp_lag0 lntpu_x_exp_lag1 lntpu_x_exp_lag2 lntpu_x_exp_lag3 ///
    cn_lntpu_lag0 cn_lntpu_lag1 cn_lntpu_lag2 cn_lntpu_lag3 tariff_eff cn_vn_tariff_wedge ///
    if excl_ssd == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
lincom lntpu_x_exp_lag0 + lntpu_x_exp_lag1 + lntpu_x_exp_lag2 + lntpu_x_exp_lag3
estadd scalar sum_tpu = r(estimate)
estadd scalar sum_p   = r(p)
lincom cn_lntpu_lag0 + cn_lntpu_lag1 + cn_lntpu_lag2 + cn_lntpu_lag3
estadd scalar sum_cntpu = r(estimate)
estadd scalar sum_cnp   = r(p)
estadd scalar n_clust   = e(N_clust)

esttab t1 t2 t3 t4 t5 using "`tab'\hs6_table3b_continuous_tpu.csv", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    rename(lntpu_x_exp_lag0 tpu_x_exp_lag0 lntpu_x_exp_lag1 tpu_x_exp_lag1 lntpu_x_exp_lag2 tpu_x_exp_lag2 lntpu_x_exp_lag3 tpu_x_exp_lag3 ///
           cn_lntpu_lag0 cn_tpu_lag0 cn_lntpu_lag1 cn_tpu_lag1 cn_lntpu_lag2 cn_tpu_lag2 cn_lntpu_lag3 cn_tpu_lag3) ///
    stats(N n_clust sum_tpu sum_p sum_cntpu sum_cnp r2_p, fmt(0 0 4 4 4 4 4) ///
          labels("Observations" "Clusters (HS6)" "Sum VN TPU Lags (0-3)" "VN Sum p-val" "Sum China TPU Lags (0-3)" "China Sum p-val" "Pseudo R-sq")) ///
    mtitles("TPUz_G98_Base" "TPUz_G98_ExogCN" "TPUz_G97_ExogCN" "TPUz_HighTar_G49" "lnTPU_G97_ExogCN") ///
    label replace csv

esttab t1 t2 t3 t4 t5 using "`tab'\hs6_table3b_continuous_tpu.rtf", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    rename(lntpu_x_exp_lag0 tpu_x_exp_lag0 lntpu_x_exp_lag1 tpu_x_exp_lag1 lntpu_x_exp_lag2 tpu_x_exp_lag2 lntpu_x_exp_lag3 tpu_x_exp_lag3 ///
           cn_lntpu_lag0 cn_tpu_lag0 cn_lntpu_lag1 cn_tpu_lag1 cn_lntpu_lag2 cn_tpu_lag2 cn_lntpu_lag3 cn_tpu_lag3) ///
    stats(N n_clust sum_tpu sum_p sum_cntpu sum_cnp r2_p, fmt(0 0 4 4 4 4 4) ///
          labels("Observations" "Clusters (HS6)" "Sum VN TPU Lags (0-3)" "VN Sum p-val" "Sum China TPU Lags (0-3)" "China Sum p-val" "Pseudo R-sq")) ///
    mtitles("(1) TPU_z Base G98" "(2) TPU_z G98 +ChinaRace" "(3) TPU_z G97 +ChinaRace" "(4) TPU_z HighTar G49" "(5) ln(TPU) G97 +ChinaRace") ///
    title("HS6 Table 3B: Continuous Monthly TPU Horse Race (PPML + China Share TPU & Tariff Wedge)") label replace

*-------------------------------------------------------------------------------
* 6. 表 4：HS6 时间安慰剂检验（2023.01-2024.10 平静期虚构 2024.01 冲击）
*-------------------------------------------------------------------------------
eststo clear
gen byte fake_post = (ym_dt >= tm(2024m1))
gen double did_fake = us_exposure_2023 * fake_post
gen double cn_fake  = cn_share_us_imp_2023 * fake_post
label var did_fake "VN Exposure x Fake Post (2024.01+)"
label var cn_fake  "China 2023 Share x Fake Post (2024.01+)"

eststo p1: ppmlhdfe exp_musd did_fake tariff_eff ///
    if active_1m == 1 & ym_dt <= tm(2024m10), absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_fake

eststo p2: ppmlhdfe exp_musd did_fake cn_fake tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & ym_dt <= tm(2024m10), absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_fake

eststo p3: ppmlhdfe exp_musd did_fake cn_fake tariff_eff cn_vn_tariff_wedge ///
    if excl_ssd == 1 & ym_dt <= tm(2024m10), absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_fake

eststo p4: ppmlhdfe exp_musd did_fake cn_fake tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & high_tar_hit == 1 & ym_dt <= tm(2024m10), absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_fake

esttab p1 p2 p3 p4 using "`tab'\hs6_table4_placebo.csv", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N n_clust r2_p, fmt(0 0 4) labels("Observations" "Clusters (HS6)" "Pseudo R-sq")) ///
    mtitles("Placebo_G98_Base" "Placebo_G98_ExogCN" "Placebo_G97_ExogCN" "Placebo_HighTar_G49") ///
    label replace csv

esttab p1 p2 p3 p4 using "`tab'\hs6_table4_placebo.rtf", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N n_clust r2_p, fmt(0 0 4) labels("Observations" "Clusters (HS6)" "Pseudo R-sq")) ///
    mtitles("(1) Placebo G98 Base" "(2) Placebo G98 +ExogCN" "(3) Placebo G97 +ExogCN" "(4) Placebo HighTar G49") ///
    title("HS6 Table 4: Time Placebo Tests (Pre-Period 2023.01-2024.10, Fake Cutoff 2024.01)") label replace

*-------------------------------------------------------------------------------
* 7. 图 1：HS6 季节标准化同比季度事件研究图（Ref = 23Q4, 24Q1-24Q3 + 外生中国赛马与关税楔子）
*-------------------------------------------------------------------------------
preserve
gen int q_dt = qofd(dofm(ym_dt))
gen byte q_idx = q_dt - yq(2023, 1) + 1
local qvars ""
forvalues q = 1/15 {
    if !inlist(`q', 4, 5, 6, 7) {
        gen double qev_`q' = us_exposure_2023 * (q_idx == `q')
        local qvars "`qvars' qev_`q'"
    }
}

eststo qes_ssd: ppmlhdfe exp_musd `qvars' cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if excl_ssd == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
test qev_1 qev_2 qev_3
local p_pre_ssd = string(r(p), "%4.3f")

eststo qes_hit: ppmlhdfe exp_musd `qvars' cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & high_tar_hit == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
test qev_1 qev_2 qev_3
local p_pre_hit = string(r(p), "%4.3f")
display "HS6 Event Study (ExogChina) Pre-trend chi2(3) p-vals: Excl852351=`p_pre_ssd', HighTariffHit=`p_pre_hit'"

tempfile q_plot
postfile pq int q double b1 lo1 hi1 b2 lo2 hi2 using `q_plot', replace
forvalues q = 1/15 {
    if inlist(`q', 4, 5, 6, 7) {
        post pq (`q') (0) (0) (0) (0) (0) (0)
    }
    else {
        estimates restore qes_ssd
        local b1 = _b[qev_`q']
        local se1 = _se[qev_`q']
        estimates restore qes_hit
        local b2 = _b[qev_`q']
        local se2 = _se[qev_`q']
        post pq (`q') (`b1') (`b1' - 1.96*`se1') (`b1' + 1.96*`se1') (`b2') (`b2' - 1.96*`se2') (`b2' + 1.96*`se2')
    }
}
postclose pq

use `q_plot', clear
gen double q_1 = q - 0.12
gen double q_2 = q + 0.12
twoway ///
    (rcap lo1 hi1 q_1, lcolor(navy) lwidth(medthin)) ///
    (connected b1 q_1, mcolor(navy) lcolor(navy) msymbol(O) msize(small) lwidth(medthin)) ///
    (rcap lo2 hi2 q_2, lcolor(cranberry) lwidth(medthin)) ///
    (connected b2 q_2, mcolor(cranberry) lcolor(cranberry) msymbol(D) msize(small) lpattern(dash) lwidth(medthin)), ///
    yline(0, lcolor(gs8) lpattern(dash)) ///
    xline(7.5, lcolor(cranberry) lpattern(shortdash)) ///
    xline(9.5, lcolor(navy) lpattern(shortdash)) ///
    xlabel(1 "23Q1" 2 "23Q2" 3 "23Q3" 4 "23Q4*" 5 "24Q1*" 6 "24Q2*" 7 "24Q3*" ///
           8 "24Q4" 9 "25Q1" 10 "25Q2" 11 "25Q3" 12 "25Q4" 13 "26Q1" 14 "26Q2" 15 "26Q3", angle(45) labsize(small)) ///
    yscale(range(-1.35 2.05)) ylabel(-1.0(0.5)2.0, angle(0) labsize(small)) ///
    ytitle("YoY Event-Study Coef (PPML)", size(medsmall) margin(r=2)) ///
    xtitle("Quarter (*Ref = Calm-Year Season | Red: 24.11 Threat | Blue: 25.04 IEEPA)", size(small)) ///
    title("HS6 Quarterly Event Study (Exog. China Race & Wedge, 95% CI)", size(medsmall)) ///
    subtitle("Pre-Trend Joint Wald chi2(3) p: Excl. 852351 = `p_pre_ssd' | High Tariff >=13pp = `p_pre_hit'", size(small)) ///
    legend(order(2 "Excl. 852351 (G=97)" 4 "High Tariff >=13pp (G=49)") position(6) cols(2) size(small) symxsize(6)) ///
    graphregion(margin(l=3 r=4 t=2 b=2)) ///
    scheme(s2color)
graph export "`fig'\hs6_fig1_event_study.png", width(1900) replace
restore

*-------------------------------------------------------------------------------
* 8. 图 2：500 次随机暴露度置换检验（针对 HS6 Excl. 852351 + 外生中国赛马与楔子 did_iee, G=97）
*-------------------------------------------------------------------------------
set seed 20261128
keep if excl_ssd == 1
quietly ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge, absorb(hs6_id#month_num ym_dt)
local true_b = _b[did_iee]
local true_b26 = _b[did_26]

tempfile base_hs6
save `base_hs6', replace

bysort hs6_id: keep if _n == 1
keep hs6_id us_exposure_2023
rename us_exposure_2023 exp_orig
gen int prod_idx = _n
tempfile prod_map
save `prod_map', replace

tempfile perm_hs6
postfile pf2 int iter double b_perm b26_perm using `perm_hs6', replace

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
        keep hs6_id exp_perm

        merge 1:m hs6_id using `base_hs6', nogen
        gen double p_thr = exp_perm * p_threat
        gen double p_iee = exp_perm * p_ieepa
        gen double p_26  = exp_perm * p_2026
        capture ppmlhdfe exp_musd p_thr p_iee p_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge, absorb(hs6_id#month_num ym_dt)
        if _rc == 0 {
            post pf2 (`i') (_b[p_iee]) (_b[p_26])
        }
    }
}
postclose pf2

use `perm_hs6', clear
count
local n_tot = r(N)
count if b_perm >= `true_b'
local p_one = string(r(N)/`n_tot', "%5.3f")
count if abs(b_perm) >= abs(`true_b')
local p_two = string(r(N)/`n_tot', "%5.3f")
count if b26_perm >= `true_b26'
local p26_one = string(r(N)/`n_tot', "%5.3f")
count if abs(b26_perm) >= abs(`true_b26')
local p26_two = string(r(N)/`n_tot', "%5.3f")
local b_str = string(`true_b', "%5.3f")
local b26_str = string(`true_b26', "%5.3f")
display "HS6 G=97 Excl852351 +ExogCN Perm (`n_tot' shuffles): did_iee=`b_str' (one-p=`p_one', two-p=`p_two'); did_26=`b26_str' (one-p=`p26_one', two-p=`p26_two')"

kdensity b_perm, generate(kx kd) nograph
quietly summarize kd, meanonly
local ymax = r(max) * 1.15

twoway ///
    (kdensity b_perm, lcolor(navy) lwidth(medthick)), ///
    xline(`true_b', lcolor(cranberry) lpattern(dash) lwidth(medthick)) ///
    xline(0, lcolor(gs10) lpattern(dot)) ///
    yscale(range(0 `ymax')) ylabel(, angle(0) labsize(small)) ///
    xtitle("Placebo DID IEEPA Coef (Excl. 852351 + Exog. China Race & Wedge)", size(medsmall)) ///
    ytitle("Kernel Density", size(medsmall) margin(r=2)) ///
    title("HS6 Permutation Placebo Test (`n_tot' Random Shuffles, G=97 Clusters)", size(medsmall)) ///
    subtitle("True did_iee = `b_str' (One-sided p = `p_one', Two-sided p = `p_two')", size(small)) ///
    graphregion(margin(l=3 r=4 t=2 b=2)) ///
    scheme(s2color)
graph export "`fig'\hs6_fig2_permutation.png", width(1600) replace

log close
