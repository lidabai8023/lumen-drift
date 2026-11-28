"""
Fetch US Census monthly imports & calculated duties (CAL_DUT_MO) from China (CTY_CODE=5700)
for HS 85 (Electronics) and HS 61+62 (Apparel) for 2023-01..2026-09, then build augmented
HS6 panels in scratch/ with China effective tariff rates, China-Vietnam tariff wedges,
and predetermined 2023 China share in US imports.
"""

import os
import re
import sys
import time
from pathlib import Path

import numpy as np
import pandas as pd
import requests

SCRATCH = Path(r"C:\Users\Mayn\.gemini\antigravity\brain\9d645e32-3410-4e7a-969c-3dac659da281\scratch")
HS85_PANEL = Path(r"C:\Users\Mayn\.gemini\antigravity\scratch\vietnam-tpu-electronics-research\data\processed\panel_hs85_hs6_monthly.csv")
APPAREL_PANEL = SCRATCH / "panel_apparel_hs6_monthly.csv"
BRAIN_DIR = Path(r"C:\Users\Mayn\.gemini\antigravity\brain")
CENSUS_URL = "https://api.census.gov/data/timeseries/intltrade/imports/hs"


sys.path.insert(0, str(SCRATCH))
from fetch_apparel_data import find_census_key


def fetch_china_hs6(api_key: str, regex_pat: str, label: str) -> pd.DataFrame:
    all_rows = []
    header = None
    for yr in range(2023, 2027):
        t_from = f"{yr}-01"
        t_to = f"{yr}-12" if yr < 2026 else "2026-09"
        params = {
            "get": "I_COMMODITY,CON_VAL_MO,CAL_DUT_MO",
            "COMM_LVL": "HS6",
            "CTY_CODE": "5700",
            "time": f"from {t_from} to {t_to}",
        }
        if api_key:
            params["key"] = api_key
        print(f"[Census-{label}] Fetching China (5700) HS6 {t_from}..{t_to}...")
        r = requests.get(CENSUS_URL, params=params, timeout=60)
        if r.status_code == 400 and yr == 2026:
            for m in range(1, 10):
                rm = requests.get(CENSUS_URL, params=dict(params, time=f"2026-{m:02d}"), timeout=30)
                if rm.status_code in (204, 400):
                    break
                rm.raise_for_status()
                dm = rm.json()
                if dm:
                    if header is None:
                        header = dm[0]
                    all_rows.extend(dm[1:])
            continue
        if r.status_code == 204:
            continue
        r.raise_for_status()
        if "<title>Invalid Key</title>" in r.text or "<title>Missing Key</title>" in r.text:
            raise RuntimeError("Census API returned Invalid/Missing Key.")
        data = r.json()
        if data:
            if header is None:
                header = data[0]
            all_rows.extend(data[1:])
        time.sleep(0.15)

    df = pd.DataFrame(all_rows, columns=header)
    df["hs6"] = df["I_COMMODITY"].astype(str).str.strip().str.zfill(6)
    df = df[df["hs6"].str.match(regex_pat)].copy()
    df["ym"] = df["time"].astype(str).str.strip()
    df["cn_customs_value"] = pd.to_numeric(df["CON_VAL_MO"], errors="coerce").fillna(0.0)
    df["cn_calc_duties"] = pd.to_numeric(df["CAL_DUT_MO"], errors="coerce").fillna(0.0)
    out = df.groupby(["hs6", "ym"], as_index=False)[["cn_customs_value", "cn_calc_duties"]].sum()
    return out


def augment_panel(panel_path: Path, cn_df: pd.DataFrame, out_path: Path, label: str):
    p = pd.read_csv(panel_path, dtype={"hs6": str, "hs4": str, "ym": str})
    p["hs6"] = p["hs6"].str.zfill(6)

    m = p.merge(cn_df, on=["hs6", "ym"], how="left")
    m["cn_customs_value"] = m["cn_customs_value"].fillna(0.0)
    m["cn_calc_duties"] = m["cn_calc_duties"].fillna(0.0)

    # Check consistency with existing us_imp_china
    max_diff = (m["cn_customs_value"] - m["us_imp_china"]).abs().max()
    print(f"[{label}] Max abs diff between fresh cn_customs_value and existing us_imp_china: {max_diff:,.2f}")

    # China effective tariff (NaN when zero imports, plus carry-forward/0 sensitivity column)
    m["cn_has_imp"] = (m["cn_customs_value"] > 0).astype(int)
    m["cn_tariff_eff_raw"] = np.where(
        m["cn_customs_value"] > 0, m["cn_calc_duties"] / m["cn_customs_value"], np.nan
    )
    # Fill rare zero-China-import months within HS6 by nearest/ffill/bfill for continuous series, keep raw too
    m = m.sort_values(["hs6", "ym"]).reset_index(drop=True)
    m["cn_tariff_eff"] = (
        m.groupby("hs6")["cn_tariff_eff_raw"]
        .transform(lambda s: s.ffill().bfill())
        .fillna(0.0)
    )
    m["cn_vn_tariff_wedge"] = m["cn_tariff_eff"] - m["tariff_eff"]
    m["cn_vn_tariff_wedge_raw"] = m["cn_tariff_eff_raw"] - m["tariff_eff"]

    # Predetermined 2023 China share in US total imports
    cn23 = (
        m[m["ym"].str.startswith("2023-")]
        .groupby("hs6", as_index=False)["cn_customs_value"]
        .sum()
        .rename(columns={"cn_customs_value": "cn_census_usa_2023"})
    )
    m = m.merge(cn23, on="hs6", how="left")
    m["cn_share_us_imp_2023"] = np.where(
        m["us_imp_world_2023"] > 0, m["cn_census_usa_2023"] / m["us_imp_world_2023"], 0.0
    )

    m.to_csv(out_path, index=False)
    n_zero_cn = int((m["cn_has_imp"] == 0).sum())
    print(f"[{label}] Saved {len(m)} rows ({m['hs6'].nunique()} HS6) -> {out_path} | zero-CN cells: {n_zero_cn}/{len(m)}")


def main():
    api_key = find_census_key()
    if not api_key:
        r = requests.get(
            CENSUS_URL,
            params={"get": "CON_VAL_MO,CAL_DUT_MO", "CTY_CODE": "5700", "I_COMMODITY": "85", "time": "2024-01"},
            timeout=15,
        )
        print(f"[Auth-Anon] status={r.status_code}, len={len(r.text)}")
        if r.status_code != 200 or "<title>Invalid Key</title>" in r.text or "<title>Missing Key</title>" in r.text:
            raise SystemExit(f"NO_CENSUS_KEY: Census API access failed (status={r.status_code}).")
        print("[Auth] Using anonymous Census API access.")

    # One pass fetches all HS6 from China (5700), filter locally for 85 vs 61+62!
    # Wait: fetch_china_hs6 fetches ALL HS6 from CTY 5700 per year unless we filter by I_COMMODITY or locally.
    # Let's filter by chapter prefix or parse once! Wait: all HS6 for 1 year from China can be ~5000*12 = 60,000 rows, totally fine in 1 request,
    # OR we can pass I_COMMODITY=85*,61*,62* or fetch once and slice both! Let's test if single pass works cleanly.
    cn_all = fetch_china_hs6(api_key, r"^(85|61|62)\d{4}$", "ALL_85_61_62")
    cn85 = cn_all[cn_all["hs6"].str.startswith("85")].copy()
    cn_app = cn_all[cn_all["hs6"].str.startswith(("61", "62"))].copy()

    augment_panel(HS85_PANEL, cn85, SCRATCH / "panel_hs85_hs6_china_aug.csv", "HS85")
    augment_panel(APPAREL_PANEL, cn_app, SCRATCH / "panel_apparel_hs6_china_aug.csv", "APPAREL")


if __name__ == "__main__":
    main()
