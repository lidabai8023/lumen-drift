"""
Automated US Customs Value (Imports for Consumption) + Calculated Duties fetcher
using the official U.S. Census Bureau International Trade API (same underlying Census data as USITC DataWeb).

Supports both HS4 and HS6 granularity, plus optional partner controls (China & World/Total)
to absorb product-specific US demand (e.g., AI cycles) and US-China tariff-diversion shocks.

Usage:
  python scripts/02_fetch_census_api.py --key YOUR_CENSUS_API_KEY --level HS6 --with-controls
  (or set environment variable CENSUS_API_KEY)
"""

import argparse
import os
import time
from pathlib import Path
import requests
import pandas as pd

ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = ROOT / "data" / "raw"
RAW_DIR.mkdir(parents=True, exist_ok=True)
CENSUS_URL = "https://api.census.gov/data/timeseries/intltrade/imports/hs"


def _safe_json(r: requests.Response):
    if r.status_code == 204 or not r.text.strip():
        return None
    if "<title>Invalid Key</title>" in r.text or "<title>Missing Key</title>" in r.text:
        raise RuntimeError(
            "Census API returned 'Invalid Key' / 'Missing Key'. Please check your active Census API key."
        )
    return r.json()


def find_partner_cty_codes(api_key: str) -> dict:
    """Dynamically resolve US Census CTY_CODE values for Vietnam, China, and World Total."""
    params = {
        "get": "CTY_CODE,CTY_NAME,CON_VAL_MO",
        "I_COMMODITY": "85",
        "time": "2024-01",
        "key": api_key,
    }
    r = requests.get(CENSUS_URL, params=params, timeout=30)
    r.raise_for_status()
    rows = _safe_json(r)
    if not rows:
        raise RuntimeError("Empty response when looking up Census partner CTY_CODEs.")

    codes = {}
    for row in rows[1:]:
        code = str(row[0]).strip()
        name = str(row[1]).strip().upper()
        if "vietnam" not in codes and ("VIETNAM" in name or "VIET NAM" in name):
            codes["vietnam"] = code
        if "china" not in codes and name == "CHINA":
            codes["china"] = code
        if "world" not in codes and (code == "-" or "TOTAL FOR ALL COUNTRIES" in name):
            codes["world"] = code

    if "vietnam" not in codes:
        raise RuntimeError("Could not find Vietnam CTY_CODE from Census API.")
    print(f"[Census] Resolved partner CTY_CODEs: {codes}")
    return codes


def _fetch_partner_hs(
    api_key: str,
    cty_code: str,
    comm_lvl: str,
    start_ym: str,
    end_ym: str,
    include_duties: bool = True,
) -> pd.DataFrame:
    """Fetch monthly Chapter 85 US imports for a single Census partner code."""
    width = 4 if comm_lvl == "HS4" else 6
    pattern = r"^85\d{2}$" if comm_lvl == "HS4" else r"^85\d{4}$"
    get_vars = "I_COMMODITY,I_COMMODITY_SDESC,CON_VAL_MO,CAL_DUT_MO" if include_duties else "I_COMMODITY,CON_VAL_MO"

    start_year = int(start_ym[:4])
    end_year = int(end_ym[:4])
    all_rows = []
    header = None

    for yr in range(start_year, end_year + 1):
        t_from = start_ym if yr == start_year else f"{yr}-01"
        t_to = end_ym if yr == end_year else f"{yr}-12"
        params = {
            "get": get_vars,
            "COMM_LVL": comm_lvl,
            "CTY_CODE": cty_code,
            "time": f"from {t_from} to {t_to}",
            "key": api_key,
        }
        print(f"[Census] Fetching CTY_CODE={cty_code} {comm_lvl} ({t_from} to {t_to})...")
        r = requests.get(CENSUS_URL, params=params, timeout=60)
        if r.status_code == 400 and yr == end_year:
            for m in range(1, 13):
                ym_try = f"{yr}-{m:02d}"
                rm = requests.get(CENSUS_URL, params=dict(params, time=ym_try), timeout=30)
                if rm.status_code in (204, 400):
                    break
                rm.raise_for_status()
                dm = _safe_json(rm)
                if dm:
                    if header is None:
                        header = dm[0]
                    all_rows.extend(dm[1:])
            continue
        if r.status_code == 204:
            continue
        r.raise_for_status()
        data = _safe_json(r)
        if data:
            if header is None:
                header = data[0]
            all_rows.extend(data[1:])
        time.sleep(0.2)

    if not all_rows:
        raise RuntimeError(f"No rows returned from Census API for CTY_CODE={cty_code}, level={comm_lvl}.")

    df = pd.DataFrame(all_rows, columns=header)
    code_col = "hs4" if comm_lvl == "HS4" else "hs6"
    df[code_col] = df["I_COMMODITY"].astype(str).str.strip().str.zfill(width)
    df = df[df[code_col].str.match(pattern)].copy()
    df["ym"] = df["time"].astype(str).str.strip()
    df["customs_value"] = pd.to_numeric(df["CON_VAL_MO"], errors="coerce").fillna(0.0)
    if include_duties:
        df["calc_duties"] = pd.to_numeric(df["CAL_DUT_MO"], errors="coerce").fillna(0.0)
        if comm_lvl == "HS6":
            df["hs4"] = df["hs6"].str.slice(0, 4)
            cols = ["hs6", "hs4", "I_COMMODITY_SDESC", "ym", "customs_value", "calc_duties"]
        else:
            cols = ["hs4", "I_COMMODITY_SDESC", "ym", "customs_value", "calc_duties"]
        df = df[cols].sort_values([code_col, "ym"])
    else:
        df = df[[code_col, "ym", "customs_value"]].sort_values([code_col, "ym"])
    return df


def fetch_vietnam_and_controls(
    api_key: str,
    level: str = "HS4",
    start_ym: str = "2023-01",
    end_ym: str = "2026-11",
    with_controls: bool = False,
):
    level = level.upper()
    if level not in ("HS4", "HS6"):
        raise ValueError(f"Unsupported level: {level}")

    codes = find_partner_cty_codes(api_key)
    code_col = "hs4" if level == "HS4" else "hs6"

    vn_df = _fetch_partner_hs(api_key, codes["vietnam"], level, start_ym, end_ym, include_duties=True)
    out_vn = RAW_DIR / ("census_vn_hs85_monthly.csv" if level == "HS4" else "census_vn_hs85_hs6_monthly.csv")
    vn_df.to_csv(out_vn, index=False)
    print(f"[Census] Saved {len(vn_df)} Vietnam {level} rows ({vn_df[code_col].nunique()} codes) -> {out_vn}")

    if with_controls:
        ctrl = vn_df.groupby([code_col, "ym"], as_index=False)["customs_value"].sum().rename(
            columns={"customs_value": "us_imp_vn"}
        )
        if "china" in codes:
            cn_df = _fetch_partner_hs(api_key, codes["china"], level, start_ym, end_ym, include_duties=True)
            cn_agg = (
                cn_df.groupby([code_col, "ym"], as_index=False)[["customs_value", "calc_duties"]]
                .sum()
                .rename(columns={"customs_value": "us_imp_china", "calc_duties": "cn_calc_duties"})
            )
            ctrl = ctrl.merge(cn_agg, on=[code_col, "ym"], how="outer")
        if "world" in codes:
            wd_df = _fetch_partner_hs(api_key, codes["world"], level, start_ym, end_ym, include_duties=False)
            wd_agg = wd_df.groupby([code_col, "ym"], as_index=False)["customs_value"].sum().rename(
                columns={"customs_value": "us_imp_world"}
            )
            ctrl = ctrl.merge(wd_agg, on=[code_col, "ym"], how="outer")

        for col in ("us_imp_vn", "us_imp_china", "cn_calc_duties", "us_imp_world"):
            if col not in ctrl.columns:
                ctrl[col] = 0.0
            ctrl[col] = ctrl[col].fillna(0.0)
        ctrl["us_imp_row"] = (ctrl["us_imp_world"] - ctrl["us_imp_vn"]).clip(lower=0.0)
        out_ctrl = RAW_DIR / f"census_controls_hs85_{level.lower()}_monthly.csv"
        ctrl.sort_values([code_col, "ym"]).to_csv(out_ctrl, index=False)
        print(f"[Census] Saved partner control series ({len(ctrl)} rows) -> {out_ctrl}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--key", default=os.environ.get("CENSUS_API_KEY", ""), help="US Census API key")
    parser.add_argument("--level", choices=["HS4", "HS6"], default="HS4", help="HS4 or HS6 product granularity")
    parser.add_argument("--start-ym", default="2023-01")
    parser.add_argument("--end-ym", default="2026-11")
    parser.add_argument("--with-controls", action="store_true", help="Also fetch US imports from China & World")
    args = parser.parse_args()
    if not args.key:
        raise SystemExit("Please pass --key YOUR_CENSUS_API_KEY or set CENSUS_API_KEY env var.")
    fetch_vietnam_and_controls(
        args.key,
        level=args.level,
        start_ym=args.start_ym,
        end_ym=args.end_ym,
        with_controls=args.with_controls,
    )
