*===============================================================================
* China Variable Deep Diagnostic:
*   1) Exogenous China-Vietnam Tariff Wedge (CAL_DUT_MO China 5700 - Vietnam 5520)
*   2) Exogenous China Predetermined Share Horse Race (cn_share_us_imp_2023 x Period)
*   3) Collider Bias Check (Dropping vs Keeping contemporaneous ln_us_imp_china)
*   4) High vs Low 2023 China US-Market-Share Subsample Splits
*   5) Reverse Test: China's Own Exports to US (cn_exp_musd) as Dependent Variable
* Across BOTH HS85 Electronics (G=98/97) and HS61+62 Apparel (G=101)
*===============================================================================
version 19.5
clear all
set more off
set varabbrev off

local scratch "C:\Users\Mayn\.gemini\antigravity\brain\9d645e32-3410-4e7a-969c-3dac659da281\scratch"

capture log close
log using "`scratch'\china_analysis_run.log", replace text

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

*===============================================================================
* PART I: HS 85 ELECTRONICS
*===============================================================================
import delimited using "`scratch'\panel_hs85_hs6_china_aug.csv", varnames(1) bindquotes(strict) stringcols(1 2 13 16) clear encoding(utf8)

gen ym_dt = monthly(ym, "YM")
format ym_dt %tm
encode hs6, gen(hs6_id)
xtset hs6_id ym_dt

gen double exp_musd    = customs_value / 1e6
gen double cn_exp_musd = cn_customs_value / 1e6

bysort hs6_id: egen double mean_val_m = mean(exp_musd)
gen byte is_solar  = inlist(hs6, "854142", "854143")
gen byte active_1m = (mean_val_m >= 1.0 & !is_solar & !missing(us_exposure_2023))
gen byte excl_ssd  = (active_1m == 1 & hs6 != "852351")

gen byte is_finished = inlist(hs4,"8508","8509","8510","8516","8517","8518") | inlist(hs4,"8519","8521","8525","8527","8528")

bysort hs6_id: egen double tar_pre    = mean(cond(ym_dt <= tm(2024m10), tariff_eff, .))
bysort hs6_id: egen double tar_25peak = mean(cond(ym_dt >= tm(2025m4) & ym_dt <= tm(2025m12), tariff_eff, .))
gen double d_tar = tar_25peak - tar_pre

preserve
keep if active_1m == 1 & ym_dt == tm(2024m1)
summarize d_tar, detail
local med_dtar = r(p50)
summarize cn_share_us_imp_2023, detail
local med_cnsh = r(p50)
local p25_cnsh = r(p25)
local p75_cnsh = r(p75)
restore

display as text "=== HS85 Active G=98 Cutoffs ==="
display "Median d_tar = `med_dtar' | China 2023 US Share: p25=`p25_cnsh', p50=`med_cnsh', p75=`p75_cnsh'"

gen byte high_tar_hit  = (d_tar >= `med_dtar')
gen byte high_cn_share = (cn_share_us_imp_2023 >= `med_cnsh')

* Check zero-China cells inside Active G=98
count if active_1m == 1 & cn_has_imp == 0
count if excl_ssd == 1  & cn_has_imp == 0

* Summarize tariff wedge & China share by subgroup
display as text "=== HS85 China Tariff Wedge & 2023 Share by Subgroup ==="
foreach grp in "active_1m==1" "excl_ssd==1" "active_1m==1 & high_tar_hit==1" "excl_ssd==1 & high_tar_hit==0" "active_1m==1 & is_finished==1" "excl_ssd==1 & is_finished==0" {
    display "--- Group: `grp' ---"
    summarize tariff_eff cn_tariff_eff cn_vn_tariff_wedge cn_share_us_imp_2023 if `grp' & ym_dt <= tm(2024m10)
    summarize tariff_eff cn_tariff_eff cn_vn_tariff_wedge if `grp' & ym_dt >= tm(2025m4) & ym_dt <= tm(2025m12)
    summarize tariff_eff cn_tariff_eff cn_vn_tariff_wedge if `grp' & ym_dt >= tm(2026m1)
}

* Export monthly China vs Vietnam effective tariff trajectory (HS85 Active G=98)
preserve
keep if active_1m == 1
collapse (sum) customs_value calc_duties cn_customs_value cn_calc_duties us_imp_world, by(ym ym_dt)
gen double vn_tar_pct   = (calc_duties / customs_value) * 100
gen double cn_tar_pct   = (cn_calc_duties / cn_customs_value) * 100
gen double wedge_pp     = cn_tar_pct - vn_tar_pct
gen double vn_us_sh_pct = (customs_value / us_imp_world) * 100
gen double cn_us_sh_pct = (cn_customs_value / us_imp_world) * 100
gen double vn_musd      = customs_value / 1e6
gen double cn_musd      = cn_customs_value / 1e6
list ym vn_musd cn_musd vn_tar_pct cn_tar_pct wedge_pp vn_us_sh_pct cn_us_sh_pct, clean noobs
export delimited using "`scratch'\hs85_cn_vn_monthly_tariffs.csv", replace
restore

* Policy phases & Horse Race terms
gen byte p_threat = (ym_dt >= tm(2024m11) & ym_dt <= tm(2025m3))
gen byte p_ieepa  = (ym_dt >= tm(2025m4)  & ym_dt <= tm(2025m12))
gen byte p_2026   = (ym_dt >= tm(2026m1))

gen double did_thr = us_exposure_2023 * p_threat
gen double did_iee = us_exposure_2023 * p_ieepa
gen double did_26  = us_exposure_2023 * p_2026

gen double cn_thr  = cn_share_us_imp_2023 * p_threat
gen double cn_iee  = cn_share_us_imp_2023 * p_ieepa
gen double cn_26   = cn_share_us_imp_2023 * p_2026

* Continuous TPU x China predetermined share lags
forvalues k = 0/3 {
    gen double cn_tpu_lag`k' = tpu_z_lag`k' * cn_share_us_imp_2023
}

*-------------------------------------------------------------------------------
* HS85 Table C1: Stepwise Collider vs Exogenous China Horse Race & Tariff Wedge
*-------------------------------------------------------------------------------
eststo clear

* (1) G=98 Base (No partner ctrl)
eststo c1: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ///
    if active_1m == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

* (2) G=98 Current Paper Spec (Endogenous ln_china + ln_row)
eststo c2: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row ///
    if active_1m == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

* (3) G=98 Exogenous Tariff Wedge ONLY (no collider)
eststo c3: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

* (4) G=98 Exogenous Predetermined China Horse Race ONLY (no collider)
eststo c4: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff ///
    if active_1m == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

* (5) G=98 Full Exogenous China Suite (Horse Race + Tariff Wedge, no collider)
eststo c5: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

* (6) G=98 Full Exogenous China + Contemporaneous RoW (US AI/demand shock without China collider)
eststo c6: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ln_us_imp_row ///
    if active_1m == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

* (7) G=97 Excl 852351: Full Exogenous China Suite
eststo c7: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if excl_ssd == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

* (8) G=97 Excl 852351: Full Exogenous China + ln_row + ln_china (Kitchen sink)
eststo c8: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ln_us_imp_china ln_us_imp_row ///
    if excl_ssd == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

esttab c1 c2 c3 c4 c5 c6 c7 c8 using "`scratch'\hs85_china_table1.csv", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N n_clust p_t_small r2_p, fmt(0 0 4 4) labels("Observations" "Clusters (HS6)" "Small-Cluster t(G-1) p (IEEPA)" "Pseudo R-sq")) ///
    mtitles("G98_Base" "G98_EndogCtrl" "G98_WedgeOnly" "G98_HorseRace" "G98_ExogFull" "G98_Exog_RoW" "G97_ExogFull" "G97_KitchenSink") ///
    replace csv

*-------------------------------------------------------------------------------
* HS85 Table C2: Heterogeneity & 2023 China Market-Share Subsample Splits (NO collider!)
*-------------------------------------------------------------------------------
eststo clear

eststo m1: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & high_tar_hit == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo m2: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if excl_ssd == 1 & high_tar_hit == 0, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo m3: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & is_finished == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo m4: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if excl_ssd == 1 & is_finished == 0, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo m5: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if excl_ssd == 1 & high_cn_share == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo m6: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if excl_ssd == 1 & high_cn_share == 0, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

* Within HighTariffHit: High China Share vs Low China Share!
eststo m7: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & high_tar_hit == 1 & high_cn_share == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

eststo m8: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & high_tar_hit == 1 & high_cn_share == 0, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
add_clust_stats did_iee

esttab m1 m2 m3 m4 m5 m6 m7 m8 using "`scratch'\hs85_china_table2_het.csv", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N n_clust p_t_small r2_p, fmt(0 0 4 4) labels("Observations" "Clusters (HS6)" "Small-Cluster t(G-1) p (IEEPA)" "Pseudo R-sq")) ///
    mtitles("HighTar_G49" "LowTar_Ex852351_G48" "Finished_G41" "Parts_Ex852351_G56" "HighCNShare_Ex852351" "LowCNShare_Ex852351" "HighTar_HighCN" "HighTar_LowCN") ///
    replace csv

*-------------------------------------------------------------------------------
* HS85 Table C3: Reverse Test (China Exports to US) + Continuous TPU Horse Race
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

esttab rev1 rev2 rev3 rev4 using "`scratch'\hs85_china_reverse.csv", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N n_clust p_t_small r2_p, fmt(0 0 4 4) labels("Observations" "Clusters (HS6)" "Small-Cluster t(G-1) p (IEEPA)" "Pseudo R-sq")) ///
    mtitles("CN_Exp_G98" "CN_Exp_G97" "CN_Exp_HighTar_G49" "CN_Exp_Parts_G56") ///
    replace csv

* Continuous TPU Horse Race (HS85)
display as text "=== HS85 CONTINUOUS TPU WITH EXOGENOUS CHINA HORSE RACE & TARIFF WEDGE ==="
ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 ///
    cn_tpu_lag0 cn_tpu_lag1 cn_tpu_lag2 cn_tpu_lag3 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
lincom cn_tpu_lag0 + cn_tpu_lag1 + cn_tpu_lag2 + cn_tpu_lag3

ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 ///
    cn_tpu_lag0 cn_tpu_lag1 cn_tpu_lag2 cn_tpu_lag3 tariff_eff cn_vn_tariff_wedge ///
    if excl_ssd == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
lincom cn_tpu_lag0 + cn_tpu_lag1 + cn_tpu_lag2 + cn_tpu_lag3

ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 ///
    cn_tpu_lag0 cn_tpu_lag1 cn_tpu_lag2 cn_tpu_lag3 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & high_tar_hit == 1, absorb(hs6_id#month_num ym_dt) vce(cluster hs6_id) nolog
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
lincom cn_tpu_lag0 + cn_tpu_lag1 + cn_tpu_lag2 + cn_tpu_lag3


*===============================================================================
* PART II: HS 61 + 62 APPAREL
*===============================================================================
import delimited using "`scratch'\panel_apparel_hs6_china_aug.csv", varnames(1) bindquotes(strict) stringcols(1 2 19 20 21) clear encoding(utf8)

gen ym_dt = monthly(ym, "YM")
format ym_dt %tm
encode hs6, gen(id)
xtset id ym_dt

gen double exp_musd    = customs_value / 1e6
gen double cn_exp_musd = cn_customs_value / 1e6
gen byte ch_num        = real(chapter)

bysort id: egen double mean_val_m = mean(exp_musd)
gen byte active_1m = (mean_val_m >= 1.0 & !missing(us_exposure_2023))

preserve
keep if active_1m == 1 & ym_dt == tm(2024m1)
summarize cn_share_us_imp_2023, detail
local app_med_cn = r(p50)
summarize vn_share_us_imp_2023, detail
local app_med_vn = r(p50)
restore
display as text "=== APPAREL Active G=101 Cutoffs: med_cn_share=`app_med_cn', med_vn_share=`app_med_vn' ==="

gen byte high_cn_share = (cn_share_us_imp_2023 >= `app_med_cn')
gen byte high_vn_share = (vn_share_us_imp_2023 >= `app_med_vn')

count if active_1m == 1 & cn_has_imp == 0

preserve
keep if active_1m == 1
collapse (sum) customs_value calc_duties cn_customs_value cn_calc_duties us_imp_world, by(ym ym_dt)
gen double vn_tar_pct   = (calc_duties / customs_value) * 100
gen double cn_tar_pct   = (cn_calc_duties / cn_customs_value) * 100
gen double wedge_pp     = cn_tar_pct - vn_tar_pct
gen double vn_us_sh_pct = (customs_value / us_imp_world) * 100
gen double cn_us_sh_pct = (cn_customs_value / us_imp_world) * 100
gen double vn_musd      = customs_value / 1e6
gen double cn_musd      = cn_customs_value / 1e6
list ym vn_musd cn_musd vn_tar_pct cn_tar_pct wedge_pp vn_us_sh_pct cn_us_sh_pct, clean noobs
export delimited using "`scratch'\apparel_cn_vn_monthly_tariffs.csv", replace
restore

gen byte p_threat = (ym_dt >= tm(2024m11) & ym_dt <= tm(2025m3))
gen byte p_ieepa  = (ym_dt >= tm(2025m4)  & ym_dt <= tm(2025m12))
gen byte p_2026   = (ym_dt >= tm(2026m1))

gen double did_thr = us_exposure_2023 * p_threat
gen double did_iee = us_exposure_2023 * p_ieepa
gen double did_26  = us_exposure_2023 * p_2026

gen double cn_thr  = cn_share_us_imp_2023 * p_threat
gen double cn_iee  = cn_share_us_imp_2023 * p_ieepa
gen double cn_26   = cn_share_us_imp_2023 * p_2026

eststo clear

eststo a1: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ///
    if active_1m == 1, absorb(id#month_num ym_dt) vce(cluster id) nolog
add_clust_stats did_iee

eststo a2: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row ///
    if active_1m == 1, absorb(id#month_num ym_dt) vce(cluster id) nolog
add_clust_stats did_iee

eststo a3: ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1, absorb(id#month_num ym_dt) vce(cluster id) nolog
add_clust_stats did_iee

eststo a4: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1, absorb(id#month_num ym_dt) vce(cluster id) nolog
add_clust_stats did_iee

eststo a5: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & high_cn_share == 1, absorb(id#month_num ym_dt) vce(cluster id) nolog
add_clust_stats did_iee

eststo a6: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & high_cn_share == 0, absorb(id#month_num ym_dt) vce(cluster id) nolog
add_clust_stats did_iee

eststo a7: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & ch_num == 61, absorb(id#month_num ym_dt) vce(cluster id) nolog
add_clust_stats did_iee

eststo a8: ppmlhdfe exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1 & ch_num == 62, absorb(id#month_num ym_dt) vce(cluster id) nolog
add_clust_stats did_iee

* Reverse test in Apparel: China Exports to US
eststo a9: ppmlhdfe cn_exp_musd did_thr did_iee did_26 cn_thr cn_iee cn_26 tariff_eff cn_vn_tariff_wedge ///
    if active_1m == 1, absorb(id#month_num ym_dt) vce(cluster id) nolog
add_clust_stats did_iee

esttab a1 a2 a3 a4 a5 a6 a7 a8 a9 using "`scratch'\apparel_china_table1.csv", ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    stats(N n_clust p_t_small r2_p, fmt(0 0 4 4) labels("Observations" "Clusters (HS6)" "Small-Cluster t(G-1) p (IEEPA)" "Pseudo R-sq")) ///
    mtitles("G101_Base" "G101_EndogCtrl" "G101_Wedge" "G101_ExogFull" "HighCNShare" "LowCNShare" "Ch61_Exog" "Ch62_Exog" "CN_Exp_Apparel") ///
    replace csv

log close
