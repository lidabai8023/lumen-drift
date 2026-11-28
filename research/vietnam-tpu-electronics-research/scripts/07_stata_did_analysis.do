*===============================================================================
* 连续型双重差分与事件研究法（Continuous DID + Event Study + 稳健与随机置换检验）
* 贸易政策不确定性对越南电子产品对美出口的动态影响（2023.01–2026.09）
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
log using "`scr'\07_stata_did_analysis.log", replace text

use "`proc'\panel_hs85_monthly.dta", clear

*-------------------------------------------------------------------------------
* 1. 构造政策阶段、连续型 DID 核心变量与异质性分组
*-------------------------------------------------------------------------------
* 基期平静期: 2023.01 - 2024.10
* 阶段1 (Threat): 2024.11 - 2025.03 (美国大选及高额关税威胁酝酿)
* 阶段2 (IEEPA_Peak): 2025.04 - 2025.12 (4.02对等关税 -> 4.09/4.11部分10%暂缓与电子Annex II豁免 -> 8-10月20%对越落地)
* 阶段3 (Post_2026): 2026.01 - 2026.09 (2.20/2.24最高法废止IEEPA -> 122临时10%税 -> 7.24第301条12.5%与Annex豁免落地)
gen byte post_2504 = (ym_dt >= tm(2025m4))
gen byte p_threat  = (ym_dt >= tm(2024m11) & ym_dt <= tm(2025m3))
gen byte p_ieepa   = (ym_dt >= tm(2025m4)  & ym_dt <= tm(2025m12))
gen byte p_2026    = (ym_dt >= tm(2026m1))

gen double did_post2504 = us_exposure_2023 * post_2504
gen double did_thr      = us_exposure_2023 * p_threat
gen double did_iee      = us_exposure_2023 * p_ieepa
gen double did_26       = us_exposure_2023 * p_2026

* IEEPA Annex II & 301 Annex 核心豁免电子品 (8517/8523/8542 实测有效税率 <0.7%)
gen byte is_exempt_core = inlist(hs4, "8517", "8523", "8542")
* 终端成品/整机类 vs 零部件与中间电气组件
gen byte is_finished_eq = inlist(hs4, "8517", "8528", "8525", "8518", "8508") | inlist(hs4, "8502", "8526", "8543", "8531", "8512")

* 2025.04后实际落地关税跃升幅度 (用于识别高关税冲击组 vs 低税负组)
bysort hs4_id: egen tar_pre_m  = mean(cond(ym_dt <= tm(2024m10), tariff_eff, .))
bysort hs4_id: egen tar_post_m = mean(cond(ym_dt >= tm(2025m4), tariff_eff, .))
gen double d_tar = tar_post_m - tar_pre_m
preserve
keep if core_top20 == 1
bysort hs4_id: keep if _n == 1
summarize d_tar, detail
local med_dtar = r(p50)
restore
gen byte high_tar_hit = (d_tar >= `med_dtar')

* 确保存有 Census 口径 Top20 标志 (若旧版 dta 未含则自动构造)
capture confirm variable core_cen20
if _rc != 0 {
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
    gen byte core_cen20 = (rk_cen23 <= 20 & excl_8541 == 1)
}

label var did_post2504 "Exposure x Post (2025.04+)"
label var did_thr      "Exposure x Threat (2024.11-2025.03)"
label var did_iee      "Exposure x IEEPA Shock (2025.04-2025.12)"
label var did_26       "Exposure x Transition/301 (2026.01-2026.09)"
label var tariff_eff   "Effective Tariff Rate"
capture label var ln_us_imp_china "ln(US Imports from China)"
capture label var ln_us_imp_row   "ln(US Imports from RoW)"

* 小聚类 t(G-1) p-value 辅助计算程序
capture program drop add_smallclust
program define add_smallclust, eclass
    args varname
    capture confirm scalar e(N_clust)
    if _rc == 0 {
        local G = e(N_clust)
        estadd scalar n_clust = `G'
        capture local b = _b[`varname']
        if _rc == 0 {
            local tval = abs(_b[`varname'] / _se[`varname'])
            local pt = 2 * ttail(`G' - 1, `tval')
            estadd scalar p_t_small = `pt'
        }
    }
end

*-------------------------------------------------------------------------------
* 2. 表 1：连续 DID 基准回归（6 列递进：揭露合并抵消、等权vsPPML、及8523/8517剥离）
*-------------------------------------------------------------------------------
eststo clear

* (1) 简单两阶段 DID（合并 2025.04+ 全部月份，展示动态对冲现象）
eststo d1: ppmlhdfe exp_musd did_post2504 tariff_eff ///
    if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
add_smallclust did_post2504

* (2) 分阶段连续 DID - 等权 OLS (Top 20 剔 8541，直接报告 t(18) 推断)
eststo d2: reghdfe ln_export did_thr did_iee did_26 tariff_eff ///
    if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
add_smallclust did_iee

* (3) 基准列：分阶段连续 DID - PPML (Top 20 剔 8541)
eststo d3: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ///
    if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
add_smallclust did_iee
display "Baseline PPML did_iee: z=" _b[did_iee]/_se[did_iee] ", t(18) p=" e(p_t_small)

* (4) 放宽样本：全活跃 HS85 (35 个产品剔 8541，PPML)
eststo d4: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ///
    if is_active_1m == 1 & excl_8541 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
add_smallclust did_iee

* (5) 剔除 AI 存储极端暴涨品 8523 (PPML) —— 剥离 2026 年 8523 单品干扰
eststo d5: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ///
    if core_top20 == 1 & hs4 != "8523", absorb(hs4_id ym_dt) vce(cluster hs4_id)
add_smallclust did_iee

* (6) 同时剔除两大超级单品 8517 与 8523 (其余 17 个一般电子品，PPML)
eststo d6: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ///
    if core_top20 == 1 & !inlist(hs4, "8517", "8523"), absorb(hs4_id ym_dt) vce(cluster hs4_id)
add_smallclust did_iee

esttab d1 d2 d3 d4 d5 d6 using "`tab'\did_table1_baseline.csv", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N n_clust p_t_small r2_a r2_p, fmt(0 0 4 4 4) labels("Observations" "Clusters (HS4)" "Small-Cluster t(G-1) p (IEEPA)" "Adj. R-sq" "Pseudo R-sq")) ///
    mtitles("SimpleDID_PPML" "StageDID_OLS" "Baseline_PPML" "ActiveHS85_PPML" "Excl8523_PPML" "Excl8517_8523_PPML") ///
    label replace csv

esttab d1 d2 d3 d4 d5 d6 using "`tab'\did_table1_baseline.rtf", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N n_clust p_t_small r2_a r2_p, fmt(0 0 4 4 4) labels("Observations" "Clusters (HS4)" "Small-Cluster t(G-1) p (IEEPA)" "Adj. R-sq" "Pseudo R-sq")) ///
    mtitles("(1) Simple DID PPML" "(2) Stage DID OLS" "(3) Baseline PPML" "(4) Active HS85 PPML" "(5) Excl. 8523 PPML" "(6) Excl. 8517 & 8523") ///
    title("Table 1: Continuous DID Baseline Regressions (Vietnam HS85 Exports to US)") label replace

*-------------------------------------------------------------------------------
* 3. 图 1A & 图 1B：季度与逐月事件研究法（保留基准期 0 值刻度；并对比剔除 8523）
*-------------------------------------------------------------------------------
* 3A. 季度事件研究图：严格以 2024Q3 (q=7) 为 0 基准，并对比全核心样本 (19品) 与剔除 8523 (18品)
preserve
keep if core_top20 == 1
gen yq = qofd(dofm(ym_dt))
gen byte q_idx = yq - yq(2023, 1) + 1
forvalues q = 1/15 {
    gen double exp_q`q' = us_exposure_2023 * (q_idx == `q')
}
drop exp_q7

eststo es_full: ppmlhdfe exp_musd exp_q* tariff_eff, absorb(hs4_id ym_dt) vce(cluster hs4_id)
eststo es_no23: ppmlhdfe exp_musd exp_q* tariff_eff if hs4 != "8523", absorb(hs4_id ym_dt) vce(cluster hs4_id)

tempfile q_plot
postfile pq int q double b1 lo1 hi1 b2 lo2 hi2 using `q_plot', replace
forvalues q = 1/15 {
    if `q' == 7 {
        post pq (`q') (0) (0) (0) (0) (0) (0)
    }
    else {
        estimates restore es_full
        local b1 = _b[exp_q`q']
        local se1 = _se[exp_q`q']
        estimates restore es_no23
        local b2 = _b[exp_q`q']
        local se2 = _se[exp_q`q']
        post pq (`q') (`b1') (`b1' - 1.96*`se1') (`b1' + 1.96*`se1') (`b2') (`b2' - 1.96*`se2') (`b2' + 1.96*`se2')
    }
}
postclose pq

use `q_plot', clear
gen double q_f = q - 0.12
gen double q_n = q + 0.12
twoway ///
    (rcap lo1 hi1 q_f, lcolor(navy) lwidth(medthin)) ///
    (connected b1 q_f, mcolor(navy) lcolor(navy) msymbol(O) msize(small) lwidth(medthin)) ///
    (rcap lo2 hi2 q_n, lcolor(cranberry) lwidth(medthin)) ///
    (connected b2 q_n, mcolor(cranberry) lcolor(cranberry) msymbol(D) msize(small) lpattern(dash) lwidth(medthin)), ///
    yline(0, lcolor(gs8) lpattern(dash)) ///
    xline(7.5, lcolor(cranberry) lpattern(shortdash)) ///
    xline(9.5, lcolor(navy) lpattern(shortdash)) ///
    xlabel(1 "23Q1" 2 "23Q2" 3 "23Q3" 4 "23Q4" 5 "24Q1" 6 "24Q2" 7 "24Q3*" ///
           8 "24Q4" 9 "25Q1" 10 "25Q2" 11 "25Q3" 12 "25Q4" 13 "26Q1" 14 "26Q2" 15 "26Q3", angle(45) labsize(small)) ///
    yscale(range(-6.2 3.5)) ylabel(-6(2)2, labsize(small)) ///
    ytitle("Event-Study Coef (PPML, Ref = 2024Q3)") ///
    xtitle("Quarter (*24Q3=0 Ref | Red: 2024.11 Threat | Blue: 2025.04 IEEPA)") ///
    title("Quarterly Event Study: Pre-Trends, Frontloading & 8523 Divergence", size(medsmall)) ///
    legend(order(2 "Core Top 20 (19 HS4)" 4 "Excl. AI Storage 8523 (18 HS4)") position(6) cols(2) size(small)) ///
    scheme(s2color)
graph export "`fig'\did_fig1_event_study.png", width(1900) replace
restore

* 3B. 逐月事件研究图（严格以 2024.10 [m=22] 为 0 基准，完全可复现，95% CI）
preserve
keep if core_top20 == 1
gen int m_idx = ym_dt - tm(2023m1) + 1
forvalues m = 1/45 {
    gen double mev_`m' = us_exposure_2023 * (m_idx == `m')
}
drop mev_22

eststo es_mon: ppmlhdfe exp_musd mev_1-mev_21 mev_23-mev_45 tariff_eff, absorb(hs4_id ym_dt) vce(cluster hs4_id)

tempfile m_plot
postfile pm int m double b lo hi pval using `m_plot', replace
forvalues m = 1/45 {
    if `m' == 22 {
        post pm (`m') (0) (0) (0) (.)
    }
    else {
        local b = _b[mev_`m']
        local se = _se[mev_`m']
        local pv = 2 * normal(-abs(`b'/`se'))
        post pm (`m') (`b') (`b' - 1.96*`se') (`b' + 1.96*`se') (`pv')
    }
}
postclose pm

use `m_plot', clear
display "=== Monthly Event-Study Key Coefficients (p < 0.10) ==="
list m b pval if pval < 0.10, noobs
twoway ///
    (rcap lo hi m, lcolor(navy%65) lwidth(thin)) ///
    (connected b m, mcolor(navy) lcolor(navy) msymbol(O) msize(vsmall) lwidth(medthin)), ///
    yline(0, lcolor(gs8) lpattern(dash)) ///
    xline(22.5, lcolor(cranberry) lpattern(shortdash)) ///
    xline(27.5, lcolor(navy) lpattern(shortdash)) ///
    xline(37.5, lcolor(forest_green) lpattern(shortdash)) ///
    xline(42.5, lcolor(dkorange) lpattern(shortdash)) ///
    xlabel(1 "23-01" 4 "23-04" 7 "23-07" 10 "23-10" 13 "24-01" 16 "24-04" 19 "24-07" 22 "24-10*" ///
           25 "25-01" 28 "25-04" 31 "25-07" 34 "25-10" 37 "26-01" 40 "26-04" 45 "26-09", angle(45) labsize(vsmall)) ///
    yscale(range(-7.5 3.8)) ylabel(-6(2)2, labsize(small)) ///
    ytitle("Monthly Event-Study Coef (PPML, Ref = 2024.10)") ///
    xtitle("Month (*24-10=0 Ref | Red 24.11 Threat | Navy 25.04 IEEPA | Green 26.02 Sec122 | Orange 26.07 Sec301)", size(vsmall)) ///
    title("Monthly DID Event Study: Vietnam Electronics Exports to US (PPML, 95% CI)", size(medsmall)) ///
    legend(off) scheme(s2color)
graph export "`fig'\did_fig1_event_study_monthly.png", width(2000) replace
restore

*-------------------------------------------------------------------------------
* 4. 表 2：机制与异质性检验（严谨设定：非豁免组 / 高关税冲击组 / 整机 / 零件剔8523）
*-------------------------------------------------------------------------------
* 附注先在日志中验证：补齐 Exempt x Period 低阶项后，3品豁免组三重交互不再显著
gen byte ex_p_thr = is_exempt_core * p_threat
gen byte ex_p_iee = is_exempt_core * p_ieepa
gen byte ex_p_26  = is_exempt_core * p_2026
gen double ex_thr = did_thr * is_exempt_core
gen double ex_iee = did_iee * is_exempt_core
gen double ex_26  = did_26  * is_exempt_core
display "=== Diagnostic: Properly specified DDD with Exempt x Period main interactions ==="
ppmlhdfe exp_musd did_thr did_iee did_26 ex_p_thr ex_p_iee ex_p_26 ex_thr ex_iee ex_26 tariff_eff ///
    if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)

eststo clear

* (1) 非完全豁免普通电气品 (剔除 8517/8523/8542 后的 16 品，PPML)
eststo h1: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ///
    if core_top20 == 1 & is_exempt_core == 0, absorb(hs4_id ym_dt) vce(cluster hs4_id)
add_smallclust did_iee

* (2) 高关税跃升组 (d_tar >= 中位数, 10 品，PPML)
eststo h2: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ///
    if core_top20 == 1 & high_tar_hit == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
add_smallclust did_iee

* (3) 整机成品 (10 品，PPML)
eststo h3: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ///
    if core_top20 == 1 & is_finished_eq == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
add_smallclust did_iee

* (4) 整机成品剔除 8517 (9 品，PPML)
eststo h4: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ///
    if core_top20 == 1 & is_finished_eq == 1 & hs4 != "8517", absorb(hs4_id ym_dt) vce(cluster hs4_id)
add_smallclust did_iee

* (5) 零部件与组件剔除 AI 存储 8523 (8 品，PPML)
eststo h5: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ///
    if core_top20 == 1 & is_finished_eq == 0 & hs4 != "8523", absorb(hs4_id ym_dt) vce(cluster hs4_id)
add_smallclust did_iee

* (6) 非完全豁免普通电气品 - 等权 OLS 稳健对照 (16 品)
eststo h6: reghdfe ln_export did_thr did_iee did_26 tariff_eff ///
    if core_top20 == 1 & is_exempt_core == 0, absorb(hs4_id ym_dt) vce(cluster hs4_id)
add_smallclust did_iee

esttab h1 h2 h3 h4 h5 h6 using "`tab'\did_table2_heterogeneity.csv", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N n_clust p_t_small r2_p r2_a, fmt(0 0 4 4 4) labels("Observations" "Clusters (HS4)" "Small-Cluster t(G-1) p (IEEPA)" "Pseudo R-sq" "Adj. R-sq")) ///
    mtitles("NonExempt_PPML" "HighTariffHit_PPML" "Finished_PPML" "Finished_Excl8517" "Parts_Excl8523" "NonExempt_OLS") ///
    label replace csv

esttab h1 h2 h3 h4 h5 h6 using "`tab'\did_table2_heterogeneity.rtf", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N n_clust p_t_small r2_p r2_a, fmt(0 0 4 4 4) labels("Observations" "Clusters (HS4)" "Small-Cluster t(G-1) p (IEEPA)" "Pseudo R-sq" "Adj. R-sq")) ///
    mtitles("(1) Non-Exempt (16)" "(2) High Tariff Hit (10)" "(3) Finished Goods (10)" "(4) Finished Excl. 8517" "(5) Parts Excl. 8523" "(6) Non-Exempt OLS") ///
    title("Table 2: DID Mechanism & Heterogeneity Analysis") label replace

*-------------------------------------------------------------------------------
* 5. 表 3A：DID 稳健性检验（留一法 / 剔春节 / Census Top20 / 缩尾 / 含光伏 8541 对比）
*-------------------------------------------------------------------------------
eststo clear

eststo r1: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ///
    if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
add_smallclust did_iee

eststo r2: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ///
    if core_top20 == 1 & hs4 != "8517", absorb(hs4_id ym_dt) vce(cluster hs4_id)
add_smallclust did_iee

eststo r3: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ///
    if core_top20 == 1 & is_tet == 0, absorb(hs4_id ym_dt) vce(cluster hs4_id)
add_smallclust did_iee

eststo r4: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ///
    if core_cen20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
add_smallclust did_iee

eststo r5: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff_w ///
    if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
add_smallclust did_iee

eststo r6: reghdfe ln_export_w did_thr did_iee did_26 tariff_eff_w ///
    if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
add_smallclust did_iee

eststo r7: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ///
    if is_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
add_smallclust did_iee

eststo r8: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row ///
    if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
add_smallclust did_iee

eststo r9: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row ///
    if core_top20 == 1 & hs4 != "8523", absorb(hs4_id ym_dt) vce(cluster hs4_id)
add_smallclust did_iee

esttab r1 r2 r3 r4 r5 r6 r7 r8 r9 using "`tab'\did_table3_robustness.csv", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    rename(tariff_eff_w tariff_eff) ///
    stats(N n_clust p_t_small r2_p r2_a, fmt(0 0 4 4 4) labels("Observations" "Clusters (HS4)" "Small-Cluster t(G-1) p (IEEPA)" "Pseudo R-sq" "Adj. R-sq")) ///
    mtitles("Baseline_PPML" "Excl8517_PPML" "ExclTet_PPML" "CensusTop20_PPML" "WinsorTar_PPML" "Winsor1pct_OLS" "Incl8541_PPML" "PartnerCtrl_Core20" "PartnerCtrl_Excl8523") ///
    label replace csv

esttab r1 r2 r3 r4 r5 r6 r7 r8 r9 using "`tab'\did_table3_robustness.rtf", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    rename(tariff_eff_w tariff_eff) ///
    stats(N n_clust p_t_small r2_p r2_a, fmt(0 0 4 4 4) labels("Observations" "Clusters (HS4)" "Small-Cluster t(G-1) p (IEEPA)" "Pseudo R-sq" "Adj. R-sq")) ///
    mtitles("(1) Baseline PPML" "(2) Excl. 8517" "(3) Excl. Tet" "(4) Census Top 20" "(5) Winsor Tariff PPML" "(6) 1% Winsor OLS" "(7) Incl. Solar 8541" "(8) +China/RoW Core20" "(9) +China/RoW Excl.8523") ///
    title("Table 3A: Continuous DID Robustness Checks") label replace

*-------------------------------------------------------------------------------
* 5B. 表 3B：连续型月度 TPU 指数分布滞后 PPML 稳健性（将 Iacoviello TPU 指数直接纳入回归）
*-------------------------------------------------------------------------------
eststo clear

eststo t1: ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ///
    if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
estadd scalar sum_tpu = r(estimate)
estadd scalar sum_p   = r(p)
estadd scalar n_clust = e(N_clust)

eststo t2: ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ///
    if core_top20 == 1 & hs4 != "8523", absorb(hs4_id ym_dt) vce(cluster hs4_id)
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
estadd scalar sum_tpu = r(estimate)
estadd scalar sum_p   = r(p)
estadd scalar n_clust = e(N_clust)

eststo t3: ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ///
    if core_top20 == 1 & !inlist(hs4, "8517", "8523"), absorb(hs4_id ym_dt) vce(cluster hs4_id)
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
estadd scalar sum_tpu = r(estimate)
estadd scalar sum_p   = r(p)
estadd scalar n_clust = e(N_clust)

eststo t4: ppmlhdfe exp_musd lntpu_x_exp_lag0 lntpu_x_exp_lag1 lntpu_x_exp_lag2 lntpu_x_exp_lag3 tariff_eff ///
    if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
lincom lntpu_x_exp_lag0 + lntpu_x_exp_lag1 + lntpu_x_exp_lag2 + lntpu_x_exp_lag3
estadd scalar sum_tpu = r(estimate)
estadd scalar sum_p   = r(p)
estadd scalar n_clust = e(N_clust)

esttab t1 t2 t3 t4 using "`tab'\did_table3b_continuous_tpu.csv", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N n_clust sum_tpu sum_p r2_p, fmt(0 0 4 4 4) labels("Observations" "Clusters (HS4)" "Sum TPU Lags (0-3)" "Sum Wald p-val" "Pseudo R-sq")) ///
    mtitles("TPU_z_Core20" "TPU_z_Excl8523" "TPU_z_Excl8517_8523" "lnTPU_Core20") ///
    label replace csv

esttab t1 t2 t3 t4 using "`tab'\did_table3b_continuous_tpu.rtf", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N n_clust sum_tpu sum_p r2_p, fmt(0 0 4 4 4) labels("Observations" "Clusters (HS4)" "Sum TPU Lags (0-3)" "Sum Wald p-val" "Pseudo R-sq")) ///
    mtitles("(1) TPU_z Core 20" "(2) TPU_z Excl. 8523" "(3) TPU_z Excl. 8517 & 8523" "(4) ln(TPU) Core 20") ///
    title("Table 3B: Continuous Monthly Iacoviello TPU Index Robustness (PPML)") label replace

*-------------------------------------------------------------------------------
* 6. 表 4：时间安慰剂检验（平静期 2023.01-2024.10 虚构 2024.01 政策冲击）
*-------------------------------------------------------------------------------
eststo clear
gen byte fake_post = (ym_dt >= tm(2024m1))
gen double did_fake = us_exposure_2023 * fake_post
label var did_fake "Exposure x Fake Post (2024.01+)"

eststo p1: reghdfe ln_export did_fake tariff_eff ///
    if core_top20 == 1 & ym_dt <= tm(2024m10), absorb(hs4_id ym_dt) vce(cluster hs4_id)
eststo p2: reghdfe ln_export did_fake tariff_eff [aw=vn_export_usa_2023] ///
    if core_top20 == 1 & ym_dt <= tm(2024m10), absorb(hs4_id ym_dt) vce(cluster hs4_id)
eststo p3: ppmlhdfe exp_musd did_fake tariff_eff ///
    if core_top20 == 1 & ym_dt <= tm(2024m10), absorb(hs4_id ym_dt) vce(cluster hs4_id)

esttab p1 p2 p3 using "`tab'\did_table4_placebo.csv", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N r2_a r2_p, fmt(0 4 4)) ///
    mtitles("TimePlacebo_OLS" "TimePlacebo_WLS" "TimePlacebo_PPML") ///
    label replace csv

esttab p1 p2 p3 using "`tab'\did_table4_placebo.rtf", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N r2_a r2_p, fmt(0 4 4)) ///
    mtitles("(1) Time Placebo OLS" "(2) Time Placebo WLS" "(3) Time Placebo PPML") ///
    title("Table 4: DID Time Placebo Test (Pre-Period 2023.01-2024.10, Fake Cutoff 2024.01)") label replace

*-------------------------------------------------------------------------------
* 7. 图 2：500 次随机暴露度置换检验（直接针对基准模型核心系数 did_iee: 2025.04-2025.12）
*-------------------------------------------------------------------------------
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
local p_one = string(r(N)/`n_tot', "%5.3f")
count if abs(b_perm) >= abs(`true_b')
local p_two = string(r(N)/`n_tot', "%5.3f")
local b_str = string(`true_b', "%5.3f")
display "Baseline did_iee Permutation (`n_tot' shuffles): true_b=`b_str', one-sided p=`p_one', two-sided p=`p_two'"

twoway ///
    (kdensity b_perm, lcolor(navy) lwidth(medthick)), ///
    xline(`true_b', lcolor(cranberry) lpattern(dash) lwidth(medthick)) ///
    xline(0, lcolor(gs10) lpattern(dot)) ///
    yscale(range(0 1.18)) ylabel(0(0.2)1.0) ///
    xtitle("Placebo Baseline DID IEEPA Coefficient (2025.04-2025.12, PPML)") ///
    ytitle("Kernel Density") ///
    title("Permutation Placebo Test (`n_tot' Random Shuffles on Baseline did_iee)", size(medsmall)) ///
    subtitle("True Baseline Coef = `b_str' (One-sided p = `p_one', Two-sided p = `p_two')", size(small)) ///
    scheme(s2color)
graph export "`fig'\did_fig2_permutation.png", width(1600) replace

log close
