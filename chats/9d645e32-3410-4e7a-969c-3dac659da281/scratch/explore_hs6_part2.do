* Part 2 of deep HS6 exploration: finished vs parts, G=95 excl mega-tech, quarterly event studies, placebos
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
bysort id: egen n_zero = total(customs_value == 0)
gen byte is_solar = inlist(hs6, "854142", "854143")
gen byte active_1m = (mean_val_m >= 1.0 & !is_solar & !missing(us_exposure_2023))
gen byte excl_ssd  = (active_1m & hs6 != "852351")
gen byte excl_mega = (active_1m & !inlist(hs6, "852351", "851762", "851713"))

bysort id: egen tar_pre = mean(cond(ym_dt <= ym(2024, 10), tariff_eff, .))
bysort id: egen tar_25peak = mean(cond(ym_dt >= ym(2025, 4) & ym_dt <= ym(2025, 12), tariff_eff, .))
gen double d_tar = tar_25peak - tar_pre

gen byte post_threat = (ym_dt >= ym(2024, 11) & ym_dt <= ym(2025, 3))
gen byte post_ieepa  = (ym_dt >= ym(2025, 4)  & ym_dt <= ym(2025, 12))
gen byte post_2026   = (ym_dt >= ym(2026, 1))
gen double did_thr = us_exposure_2023 * post_threat
gen double did_iee = us_exposure_2023 * post_ieepa
gen double did_26  = us_exposure_2023 * post_2026

* --- C5: Finished vs Parts/Components (fix 10-arg inlist limit) ---
gen byte is_finished = inlist(hs4,"8508","8509","8510","8516","8517","8518") | inlist(hs4,"8519","8521","8525","8527","8528")
di as text "=== C5: FINISHED VS PARTS (ON G=98 AND G=97 EXCL 852351, WITH & WITHOUT CONTROLS) ==="
count if active_1m & ym=="2024-01" & is_finished==1
count if active_1m & ym=="2024-01" & is_finished==0

di as text "--- Finished (G=98 subset, no controls / +China+RoW) ---"
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff if active_1m & is_finished==1, absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if active_1m & is_finished==1, absorb(id#month_num ym_dt) vce(cluster id) nolog

di as text "--- Parts / Industrial (incl 852351 vs excl 852351, +China+RoW) ---"
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if active_1m & is_finished==0, absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff if excl_ssd & is_finished==0, absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if excl_ssd & is_finished==0, absorb(id#month_num ym_dt) vce(cluster id) nolog

* --- C6: Excl mega-tech (852351 + 851762 + 851713, G=95) ---
di as text "=== C6: EXCL MEGA-TECH (852351, 851762, 851713 -> G=95) ==="
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff if excl_mega, absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff ln_us_imp_china if excl_mega, absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if excl_mega, absorb(id#month_num ym_dt) vce(cluster id) nolog

* --- C7: d_tar >= p50 WITHOUT partner controls & Check which products have d_tar >= p50 ---
quietly summ d_tar if active_1m & ym == "2024-01", detail
local med_dtar = r(p50)
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff if active_1m & d_tar >= `med_dtar', absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff if active_1m & d_tar < `med_dtar' & hs6!="852351", absorb(id#month_num ym_dt) vce(cluster id) nolog

* --- C8: HS2023 China Section-301 overlap / pre-tariff == 0 vs > 0 (since Vietnam MFN=0 vs MFN>0 before 2025) ---
di as text "=== C8: MFN=0 (tar_pre < 0.005) VS MFN>0 (+China+RoW) ==="
count if active_1m & ym=="2024-01" & tar_pre < 0.005
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if excl_ssd & tar_pre < 0.005, absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if excl_ssd & tar_pre >= 0.005, absorb(id#month_num ym_dt) vce(cluster id) nolog

* --- (d) HS6 Quarterly Event Study (ref 2024Q3=0) & Placebos ---
gen int q_dt = qofd(dofm(ym_dt))
format q_dt %tq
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

di as text "=== D1: QUARTERLY EVENT STUDY G=98 WITHOUT PARTNER CONTROLS ==="
ppmlhdfe customs_value `qvars' tariff_eff if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
test qev_q_2023_1 qev_q_2023_2 qev_q_2023_3 qev_q_2023_4 qev_q_2024_1 qev_q_2024_2

di as text "=== D2: QUARTERLY EVENT STUDY G=98 + CHINA + ROW CONTROLS ==="
ppmlhdfe customs_value `qvars' tariff_eff ln_us_imp_china ln_us_imp_row if active_1m, absorb(id#month_num ym_dt) vce(cluster id) nolog
test qev_q_2023_1 qev_q_2023_2 qev_q_2023_3 qev_q_2023_4 qev_q_2024_1 qev_q_2024_2

di as text "=== D3: QUARTERLY EVENT STUDY G=97 EXCL 852351 + CHINA + ROW CONTROLS ==="
ppmlhdfe customs_value `qvars' tariff_eff ln_us_imp_china ln_us_imp_row if excl_ssd, absorb(id#month_num ym_dt) vce(cluster id) nolog
test qev_q_2023_1 qev_q_2023_2 qev_q_2023_3 qev_q_2023_4 qev_q_2024_1 qev_q_2024_2

di as text "=== D4: QUARTERLY EVENT STUDY G=97 EXCL 852351 NO PARTNER CONTROLS ==="
ppmlhdfe customs_value `qvars' tariff_eff if excl_ssd, absorb(id#month_num ym_dt) vce(cluster id) nolog
test qev_q_2023_1 qev_q_2023_2 qev_q_2023_3 qev_q_2023_4 qev_q_2024_1 qev_q_2024_2

di as text "=== D5: TIME PLACEBO 2024M1 (<= 2024M10) ==="
gen double did_p24m1 = us_exposure_2023 * (ym_dt >= ym(2024, 1))
ppmlhdfe customs_value did_p24m1 tariff_eff if active_1m & ym_dt <= ym(2024, 10), absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_p24m1 tariff_eff ln_us_imp_china ln_us_imp_row if active_1m & ym_dt <= ym(2024, 10), absorb(id#month_num ym_dt) vce(cluster id) nolog
ppmlhdfe customs_value did_p24m1 tariff_eff ln_us_imp_china ln_us_imp_row if excl_ssd & ym_dt <= ym(2024, 10), absorb(id#month_num ym_dt) vce(cluster id) nolog

di as text "=== D6: EXPOSURE DEFINITION CHECK - US_EXPOSURE VS LN(1+EXP) / BINARY TOP20 ==="
ppmlhdfe customs_value did_p24m1 tariff_eff ln_us_imp_china ln_us_imp_row if excl_mega & ym_dt <= ym(2024, 10), absorb(id#month_num ym_dt) vce(cluster id) nolog
