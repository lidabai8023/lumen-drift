"""
Standalone fetcher & balanced panel builder for the Apparel Cross-Sector Benchmark (HS 61 + HS 62).
Includes Vietnam & China monthly Census imports + calculated duties (CAL_DUT_MO), World totals,
2023 UN Comtrade Vietnam US exposure, predetermined 2023 China US import share, and China-Vietnam tariff wedge.

Usage:
  python scripts/02b_fetch_apparel_benchmark.py --key YOUR_CENSUS_API_KEY
  (or set CENSUS_API_KEY environment variable)
"""

import argparse
import os
import time
from pathlib import Path

import numpy as np
import pandas as pd
import requests

ROOT = Path(__file__).resolve().parent.parent
PROC_DIR = ROOT / "data" / "processed"
CENSUS_URL = "https://api.census.gov/data/timeseries/intltrade/imports/hs"
CHAPTERS = ("61", "62")
TET_MONTHS = {"2023-01", "2023-02", "2024-01", "2024-02", "2025-01", "2025-02", "2026-01", "2026-02"}


def fetch_comtrade_apparel(desc_map: dict) -> pd.DataFrame:
    codes = sorted(desc_map.keys())
    all_rows = []
    base_url = "https://comtradeapi.un.org/public/v1/preview/C/A/HS"
    for idx in range(0, len(codes), 50):
        chunk = codes[idx : idx + 50]
        params = {
            "reporterCode": "704",
            "period": "2023",
            "partnerCode": "0,842",
            "partner2Code": "0",
            "motCode": "0",
            "customsCode": "C00",
            "flowCode": "X",
            "cmdCode": ",".join(chunk),
        }
        for attempt in range(4):
            r = requests.get(base_url, params=params, timeout=45, headers={"User-Agent": "Mozilla/5.0"})
            if r.status_code == 429:
                time.sleep(2.0 * (attempt + 1))
                continue
            r.raise_for_status()
            all_rows.extend(r.json().get("data", []))
            break
        if idx + 50 < len(codes):
            time.sleep(0.4)

    df = pd.DataFrame(all_rows)[["cmdCode", "partnerCode", "primaryValue"]].copy()
    df["cmdCode"] = df["cmdCode"].astype(str).str.zfill(6)
    df["partnerCode"] = df["partnerCode"].astype(int)
    df["val"] = pd.to_numeric(df["primaryValue"], errors="coerce")
    piv = df.pivot_table(index="cmdCode", columns="partnerCode", values="val", aggfunc="sum").reset_index()
    piv = piv.rename(columns={0: "vn_export_world_2023", 842: "vn_export_usa_2023"})
    for col in ("vn_export_world_2023", "vn_export_usa_2023"):
        piv[col] = piv.get(col, 0.0).fillna(0.0)
    piv["us_exposure_2023"] = np.where(
        piv["vn_export_world_2023"] > 0, piv["vn_export_usa_2023"] / piv["vn_export_world_2023"], 0.0
    )
    piv = piv.sort_values("vn_export_usa_2023", ascending=False).reset_index(drop=True)
    piv["rank_by_usa_2023"] = piv.index + 1
    piv["hs6_desc"] = piv["cmdCode"].map(desc_map).fillna("")
    piv["chapter"] = piv["cmdCode"].str.slice(0, 2)
    piv["hs4"] = piv["cmdCode"].str.slice(0, 4)
    return piv


def fetch_census_partner(api_key: str, cty_code: str, include_duties: bool, end_ym: str = "2026-09") -> pd.DataFrame:
    get_vars = "I_COMMODITY,CON_VAL_MO,CAL_DUT_MO" if include_duties else "I_COMMODITY,CON_VAL_MO"
    all_rows = []
    header = None
    end_year = int(end_ym[:4])
    for yr in range(2023, end_year + 1):
        t_from = f"{yr}-01"
        t_to = end_ym if yr == end_year else f"{yr}-12"
        params = {
            "get": get_vars,
            "COMM_LVL": "HS6",
            "CTY_CODE": cty_code,
            "time": f"from {t_from} to {t_to}",
            "key": api_key,
        }
        r = requests.get(CENSUS_URL, params=params, timeout=60)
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
    df = df[df["hs6"].str.match(r"^6[12]\d{4}$")].copy()
    df["ym"] = df["time"].astype(str).str.strip()
    df["customs_value"] = pd.to_numeric(df["CON_VAL_MO"], errors="coerce").fillna(0.0)
    if include_duties:
        df["calc_duties"] = pd.to_numeric(df["CAL_DUT_MO"], errors="coerce").fillna(0.0)
        return df.groupby(["hs6", "ym"], as_index=False)[["customs_value", "calc_duties"]].sum()
    return df.groupby(["hs6", "ym"], as_index=False)[["customs_value"]].sum()


def build_apparel_panel(api_key: str, end_ym: str = "2026-09"):
    tpu = pd.read_csv(PROC_DIR / "tpu_monthly.csv")
    ref_items = (
        requests.get("https://comtradeapi.un.org/files/v1/app/reference/HS.json", timeout=45, headers={"User-Agent": "Mozilla/5.0"})
        .json()
        .get("results", [])
    )
    hs6_map = {str(it["id"]): it.get("text", "") for it in ref_items if len(str(it.get("id", ""))) == 6 and str(it["id"]).startswith(CHAPTERS)}
    exp = fetch_comtrade_apparel(hs6_map)

    vn = fetch_census_partner(api_key, "5520", include_duties=True, end_ym=end_ym)
    cn = fetch_census_partner(api_key, "5700", include_duties=True, end_ym=end_ym).rename(
        columns={"customs_value": "us_imp_china", "calc_duties": "cn_calc_duties"}
    )
    wd = fetch_census_partner(api_key, "-", include_duties=False, end_ym=end_ym).rename(
        columns={"customs_value": "us_imp_world"}
    )

    all_yms = sorted(m for m in vn["ym"].unique() if m <= end_ym)
    all_codes = sorted(set(vn["hs6"].unique()) | set(exp["cmdCode"].unique()))
    p = pd.MultiIndex.from_product([all_codes, all_yms], names=["hs6", "ym"]).to_frame(index=False)
    p = p.merge(vn, on=["hs6", "ym"], how="left").merge(cn, on=["hs6", "ym"], how="left").merge(wd, on=["hs6", "ym"], how="left")
    for c in ("customs_value", "calc_duties", "us_imp_china", "cn_calc_duties", "us_imp_world"):
        p[c] = p[c].fillna(0.0)
    p["cn_customs_value"] = p["us_imp_china"]
    p["tariff_eff"] = np.where(p["customs_value"] > 0, p["calc_duties"] / p["customs_value"], 0.0)
    p["ln_export"] = np.log1p(p["customs_value"])
    p["us_imp_row"] = (p["us_imp_world"] - p["customs_value"]).clip(lower=0.0)
    p["ln_us_imp_china"] = np.log1p(p["us_imp_china"])
    p["ln_us_imp_row"] = np.log1p(p["us_imp_row"])

    c23 = (
        p[p["ym"].str.startswith("2023-")]
        .groupby("hs6", as_index=False)[["customs_value", "us_imp_china", "us_imp_world"]]
        .sum()
        .rename(columns={"customs_value": "vn_census_usa_2023", "us_imp_china": "cn_census_usa_2023", "us_imp_world": "us_imp_world_2023"})
    )
    p = p.merge(c23, on="hs6", how="left")
    p["vn_share_us_imp_2023"] = np.where(p["us_imp_world_2023"] > 0, p["vn_census_usa_2023"] / p["us_imp_world_2023"], 0.0)
    p["cn_share_us_imp_2023"] = np.where(p["us_imp_world_2023"] > 0, p["cn_census_usa_2023"] / p["us_imp_world_2023"], 0.0)
    p["cn_has_imp"] = (p["us_imp_china"] > 0).astype(int)
    p["cn_tariff_eff_raw"] = np.where(p["us_imp_china"] > 0, p["cn_calc_duties"] / p["us_imp_china"], np.nan)
    p = p.sort_values(["hs6", "ym"]).reset_index(drop=True)
    p["cn_tariff_eff"] = p.groupby("hs6")["cn_tariff_eff_raw"].transform(lambda s: s.ffill().bfill()).fillna(0.0)
    p["cn_vn_tariff_wedge"] = p["cn_tariff_eff"] - p["tariff_eff"]

    p = p.merge(exp, left_on="hs6", right_on="cmdCode", how="left").drop(columns=["cmdCode"])
    p = p.merge(tpu[["ym", "tpu", "tpu_z", "tpu_z_lag0", "tpu_z_lag1", "tpu_z_lag2", "tpu_z_lag3"]], on="ym", how="left")
    for k in range(4):
        p[f"tpu_x_exp_lag{k}"] = p[f"tpu_z_lag{k}"] * p["us_exposure_2023"]
        p[f"cn_tpu_lag{k}"] = p[f"tpu_z_lag{k}"] * p["cn_share_us_imp_2023"]
    p["month_num"] = p["ym"].str.slice(5, 7).astype(int)
    p["is_tet"] = p["ym"].isin(TET_MONTHS).astype(int)

    out_csv = PROC_DIR / "panel_apparel_hs6_monthly.csv"
    p.to_csv(out_csv, index=False)
    print(f"[Apparel] Saved {len(p)} obs ({p['hs6'].nunique()} HS6) -> {out_csv}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--key", default=os.environ.get("CENSUS_API_KEY", ""))
    parser.add_argument("--end-ym", default="2026-09")
    args = parser.parse_args()
    if not args.key:
        raise SystemExit("Please pass --key YOUR_CENSUS_API_KEY or set CENSUS_API_KEY.")
    build_apparel_panel(args.key, args.end_ym)
