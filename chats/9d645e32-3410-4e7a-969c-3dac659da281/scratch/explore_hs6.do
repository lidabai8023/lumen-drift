version 19.5
clear all
set more off

*--- PART 1: Check HS4 with newly added ln_us_imp_china & ln_us_imp_row ---*
import delimited using "C:\Users\Mayn\.gemini\antigravity\scratch\vietnam-tpu-electronics-research\data\processed\panel_hs85_monthly.csv", varnames(1) bindquotes(strict) stringcols(1 2) clear encoding(utf8)
gen byte is_top20 = (lower(top20_usa) == "true")
gen ym_dt = monthly(ym, "YM")
format ym_dt %tm
encode hs4, gen(hs4_id)
gen exp_musd = customs_value / 1e6
gen byte core_top20 = (is_top20 == 1 & hs4 != "8541")
gen byte p_threat  = (ym_dt >= tm(2024m11) & ym_dt <= tm(2025m3))
gen byte p_ieepa   = (ym_dt >= tm(2025m4)  & ym_dt <= tm(2025m12))
gen byte p_2026    = (ym_dt >= tm(2026m1))
gen double did_thr = us_exposure_2023 * p_threat
gen double did_iee = us_exposure_2023 * p_ieepa
gen double did_26  = us_exposure_2023 * p_2026

display "=== HS4 Baseline PPML + China & RoW import controls ==="
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)
display "=== HS4 Excl 8523 PPML + China & RoW import controls ==="
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if core_top20 == 1 & hs4 != "8523", absorb(hs4_id ym_dt) vce(cluster hs4_id)
display "=== HS4 OLS + China & RoW import controls ==="
reghdfe ln_export did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if core_top20 == 1, absorb(hs4_id ym_dt) vce(cluster hs4_id)

*--- PART 2: Explore HS6 Panel ---*
import delimited using "C:\Users\Mayn\.gemini\antigravity\scratch\vietnam-tpu-electronics-research\data\processed\panel_hs85_hs6_monthly.csv", varnames(1) bindquotes(strict) stringcols(1 2) clear encoding(utf8)
gen byte is_top20 = (lower(top20_usa) == "true")
gen byte is_top30 = (lower(top30_usa) == "true")
gen byte is_top50 = (lower(top50_usa) == "true")
gen byte is_top20_cen = (lower(top20_census) == "true")
gen ym_dt = monthly(ym, "YM")
format ym_dt %tm
encode hs6, gen(hs6_id)
xtset hs6_id ym_dt
gen exp_musd = customs_value / 1e6
bysort hs6_id: egen mean_mo_usd = mean(customs_value)
bysort hs6_id: egen zero_months = total(customs_value == 0)
gen byte is_solar_hs6 = inlist(hs6, "854142", "854143")
gen byte is_solar_all = (substr(hs6, 1, 4) == "8541")

preserve
bysort hs6_id: keep if _n == 1
count if mean_mo_usd >= 1e6 & !is_solar_hs6
display "HS6 active >= $1M/mo (excl solar 854142/854143): " r(N)
count if mean_mo_usd >= 5e5 & !is_solar_hs6
display "HS6 active >= $0.5M/mo (excl solar 854142/854143): " r(N)
count if mean_mo_usd >= 1e5 & !is_solar_hs6
display "HS6 active >= $0.1M/mo (excl solar 854142/854143): " r(N)
count if mean_mo_usd >= 1e6 & zero_months == 0 & !is_solar_hs6
display "HS6 active >= $1M/mo & 0 zeros (excl solar): " r(N)
restore

gen byte p_threat  = (ym_dt >= tm(2024m11) & ym_dt <= tm(2025m3))
gen byte p_ieepa   = (ym_dt >= tm(2025m4)  & ym_dt <= tm(2025m12))
gen byte p_2026    = (ym_dt >= tm(2026m1))
gen double did_thr = us_exposure_2023 * p_threat
gen double did_iee = us_exposure_2023 * p_ieepa
gen double did_26  = us_exposure_2023 * p_2026

* Alternative exposure: vn_share_us_imp_2023 (pure US Census 2023 share of US imports)
gen double did_thr_sh = vn_share_us_imp_2023 * p_threat
gen double did_iee_sh = vn_share_us_imp_2023 * p_ieepa
gen double did_26_sh  = vn_share_us_imp_2023 * p_2026

display "=== HS6 Active >= $1M/mo (excl 854142/854143) PPML (no partner controls) ==="
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff if mean_mo_usd >= 1e6 & !is_solar_hs6, absorb(hs6_id ym_dt) vce(cluster hs6_id)

display "=== HS6 Active >= $1M/mo (excl 854142/854143) PPML + China & RoW controls ==="
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if mean_mo_usd >= 1e6 & !is_solar_hs6, absorb(hs6_id ym_dt) vce(cluster hs6_id)

display "=== HS6 Active >= $0.5M/mo (excl 854142/854143) PPML + China & RoW controls ==="
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if mean_mo_usd >= 5e5 & !is_solar_hs6, absorb(hs6_id ym_dt) vce(cluster hs6_id)

display "=== HS6 Top 50 by Comtrade 2023 (excl 854142/854143) PPML + Controls ==="
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if is_top50 == 1 & !is_solar_hs6, absorb(hs6_id ym_dt) vce(cluster hs6_id)

display "=== HS6 Active >= $1M/mo Excl 852351 (AI SSD) PPML + Controls ==="
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if mean_mo_usd >= 1e6 & !is_solar_hs6 & hs6 != "852351", absorb(hs6_id ym_dt) vce(cluster hs6_id)

display "=== HS6 Active >= $1M/mo Excl 851762 & 851713 & 852351 PPML + Controls ==="
ppmlhdfe exp_musd did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if mean_mo_usd >= 1e6 & !is_solar_hs6 & !inlist(hs6, "852351", "851762", "851713"), absorb(hs6_id ym_dt) vce(cluster hs6_id)

display "=== HS6 Active >= $1M/mo Equal-Weight OLS + Controls ==="
reghdfe ln_export did_thr did_iee did_26 tariff_eff ln_us_imp_china ln_us_imp_row if mean_mo_usd >= 1e6 & !is_solar_hs6, absorb(hs6_id ym_dt) vce(cluster hs6_id)

display "=== HS6 Active >= $1M/mo using Census vn_share_us_imp_2023 + Controls ==="
ppmlhdfe exp_musd did_thr_sh did_iee_sh did_26_sh tariff_eff ln_us_imp_china ln_us_imp_row if mean_mo_usd >= 1e6 & !is_solar_hs6, absorb(hs6_id ym_dt) vce(cluster hs6_id)

display "=== HS6 Active >= $1M/mo Continuous TPU_z lags 0-3 + Controls ==="
ppmlhdfe exp_musd tpu_x_exp_lag0 tpu_x_exp_lag1 tpu_x_exp_lag2 tpu_x_exp_lag3 tariff_eff ln_us_imp_china ln_us_imp_row if mean_mo_usd >= 1e6 & !is_solar_hs6, absorb(hs6_id ym_dt) vce(cluster hs6_id)
lincom tpu_x_exp_lag0 + tpu_x_exp_lag1 + tpu_x_exp_lag2 + tpu_x_exp_lag3
