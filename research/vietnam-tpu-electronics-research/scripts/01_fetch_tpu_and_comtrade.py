import argparse
import json
import time
from pathlib import Path
import requests
import pandas as pd

ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = ROOT / "data" / "raw"
PROC_DIR = ROOT / "data" / "processed"
RAW_DIR.mkdir(parents=True, exist_ok=True)
PROC_DIR.mkdir(parents=True, exist_ok=True)


def fetch_and_clean_tpu():
    """Download Matteo Iacoviello's monthly TPU series and compute 2023+ z-scores and lags."""
    url = "https://www.matteoiacoviello.com/tpu_files/tpu_web_latest.xlsx"
    out_xlsx = RAW_DIR / "tpu_web_latest.xlsx"
    print(f"[TPU] Downloading {url} ...")
    r = requests.get(url, timeout=30, headers={"User-Agent": "Mozilla/5.0"})
    r.raise_for_status()
    out_xlsx.write_bytes(r.content)
    print(f"[TPU] Saved raw Excel ({len(r.content):,} bytes) -> {out_xlsx}")

    xl = pd.ExcelFile(out_xlsx)
    print("[TPU] Sheet names:", xl.sheet_names)

    df_clean = None
    for sheet in xl.sheet_names:
        df = pd.read_excel(out_xlsx, sheet_name=sheet)
        cols_lower = [str(c).strip().lower() for c in df.columns]
        if any("tpu" in c for c in cols_lower) and len(df) > 100:
            date_col = None
            tpu_col = None
            for c in df.columns:
                cl = str(c).strip().lower()
                if date_col is None and any(k in cl for k in ["date", "month", "ym", "period"]):
                    date_col = c
                if tpu_col is None and cl in ("tpu", "tpu_index", "tpu_monthly"):
                    tpu_col = c
            if tpu_col is None:
                tpu_col = next((c for c in df.columns if "tpu" in str(c).strip().lower()), None)
            if date_col is not None and tpu_col is not None:
                tmp = df[[date_col, tpu_col]].copy()
                tmp.columns = ["date_raw", "tpu"]
                tmp["date"] = pd.to_datetime(tmp["date_raw"], errors="coerce")
                tmp["tpu"] = pd.to_numeric(tmp["tpu"], errors="coerce")
                tmp = tmp.dropna(subset=["date", "tpu"]).sort_values("date")
                diffs = tmp["date"].diff().dt.days.dropna()
                if not diffs.empty and diffs.median() >= 25:
                    df_clean = tmp
                    print(
                        f"[TPU] Selected monthly sheet '{sheet}': "
                        f"{df_clean['date'].min().strftime('%Y-%m')} to {df_clean['date'].max().strftime('%Y-%m')} ({len(df_clean)} months)"
                    )
                    break

    if df_clean is None:
        raise RuntimeError("Could not auto-detect monthly TPU sheet/columns. Please inspect Excel output above.")

    df_clean["ym"] = df_clean["date"].dt.to_period("M").astype(str)
    sub = df_clean[df_clean["ym"] >= "2022-01"].copy().reset_index(drop=True)
    for k in range(0, 4):
        sub[f"tpu_lag{k}"] = sub["tpu"].shift(k)

    sample_mask = sub["ym"] >= "2023-01"
    mu = sub.loc[sample_mask, "tpu"].mean()
    sd = sub.loc[sample_mask, "tpu"].std(ddof=1)
    sub["tpu_z"] = (sub["tpu"] - mu) / sd
    for k in range(0, 4):
        sub[f"tpu_z_lag{k}"] = (sub[f"tpu_lag{k}"] - mu) / sd

    out_csv = PROC_DIR / "tpu_monthly.csv"
    sub[
        ["ym", "date", "tpu", "tpu_lag1", "tpu_lag2", "tpu_lag3", "tpu_z", "tpu_z_lag0", "tpu_z_lag1", "tpu_z_lag2", "tpu_z_lag3"]
    ].to_csv(out_csv, index=False)
    print(f"[TPU] Saved cleaned monthly TPU -> {out_csv}")
    return sub


def _load_hs_reference():
    """Fetch UN Comtrade HS code descriptions."""
    ref_url = "https://comtradeapi.un.org/files/v1/app/reference/HS.json"
    r = requests.get(ref_url, timeout=45, headers={"User-Agent": "Mozilla/5.0"})
    r.raise_for_status()
    return r.json().get("results", [])


def _fetch_comtrade_batches(codes, batch_size=50):
    """Query UN Comtrade public preview API in batches with retry/backoff."""
    all_rows = []
    base_url = "https://comtradeapi.un.org/public/v1/preview/C/A/HS"
    for idx in range(0, len(codes), batch_size):
        chunk = codes[idx : idx + batch_size]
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
                wait_s = 2.0 * (attempt + 1)
                print(f"[Comtrade] Rate-limited (429), waiting {wait_s:.0f}s ...")
                time.sleep(wait_s)
                continue
            r.raise_for_status()
            rows = r.json().get("data", [])
            all_rows.extend(rows)
            break
        if idx + batch_size < len(codes):
            time.sleep(0.5)
    return all_rows


def fetch_and_clean_comtrade(level: str = "HS4"):
    """Fetch 2023 Vietnam Chapter 85 exports to World (0) and USA (842) at HS4 or HS6 level."""
    level = level.upper()
    if level not in ("HS4", "HS6"):
        raise ValueError(f"Unsupported level: {level}")

    desc_map = {}
    try:
        ref_items = _load_hs_reference()
        width = 4 if level == "HS4" else 6
        desc_map = {
            str(it["id"]): it.get("text", "")
            for it in ref_items
            if str(it.get("id", "")).startswith("85") and len(str(it.get("id", ""))) == width
        }
    except Exception as e:
        print(f"[Comtrade] Could not fetch HS reference (non-fatal for HS4): {e}")

    if level == "HS4":
        codes = [f"85{i:02d}" for i in range(1, 50)]
        raw_json = RAW_DIR / "comtrade_vn_hs85_2023.json"
        out_csv = PROC_DIR / "comtrade_2023_us_exposure.csv"
        width = 4
    else:
        if not desc_map:
            raise RuntimeError("HS6 reference list required to enumerate Chapter 85 6-digit codes.")
        codes = sorted(desc_map.keys())
        raw_json = RAW_DIR / "comtrade_vn_hs85_hs6_2023.json"
        out_csv = PROC_DIR / "comtrade_2023_us_exposure_hs6.csv"
        width = 6

    print(f"\n[Comtrade] Fetching 2023 Vietnam {level} exports ({len(codes)} codes) to World (0) and USA (842)...")
    rows = _fetch_comtrade_batches(codes, batch_size=50)
    raw_json.write_text(json.dumps({"data": rows}, indent=2), encoding="utf-8")
    print(f"[Comtrade] Rows returned: {len(rows)} (saved -> {raw_json})")
    if not rows:
        raise RuntimeError("No Comtrade data returned.")

    df = pd.DataFrame(rows)
    df = df[["cmdCode", "partnerCode", "primaryValue", "fobvalue"]].copy()
    df["cmdCode"] = df["cmdCode"].astype(str).str.zfill(width)
    df["partnerCode"] = df["partnerCode"].astype(int)
    df["val"] = pd.to_numeric(df["primaryValue"], errors="coerce")

    piv = df.pivot_table(index="cmdCode", columns="partnerCode", values="val", aggfunc="sum").reset_index()
    piv = piv.rename(columns={0: "vn_export_world_2023", 842: "vn_export_usa_2023"})
    for col in ("vn_export_world_2023", "vn_export_usa_2023"):
        if col not in piv.columns:
            piv[col] = 0.0
        piv[col] = piv[col].fillna(0.0)

    piv["us_exposure_2023"] = piv.apply(
        lambda r: r["vn_export_usa_2023"] / r["vn_export_world_2023"] if r["vn_export_world_2023"] > 0 else 0.0,
        axis=1,
    )
    piv = piv.sort_values("vn_export_usa_2023", ascending=False).reset_index(drop=True)
    piv["rank_by_usa_2023"] = piv.index + 1
    piv["top15_usa"] = piv["rank_by_usa_2023"] <= 15
    piv["top20_usa"] = piv["rank_by_usa_2023"] <= 20
    piv["top30_usa"] = piv["rank_by_usa_2023"] <= 30
    piv["top50_usa"] = piv["rank_by_usa_2023"] <= 50
    piv["hs4_desc" if level == "HS4" else "hs6_desc"] = piv["cmdCode"].map(desc_map).fillna("")
    if level == "HS6":
        piv["hs4"] = piv["cmdCode"].str.slice(0, 4)

    piv.to_csv(out_csv, index=False)
    print(f"[Comtrade] Saved 2023 {level} US_Exposure table ({len(piv)} codes) -> {out_csv}")
    return piv


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--level", choices=["HS4", "HS6", "all"], default="HS4")
    parser.add_argument("--skip-tpu", action="store_true")
    args = parser.parse_args()

    if not args.skip_tpu:
        fetch_and_clean_tpu()
    if args.level in ("HS4", "all"):
        fetch_and_clean_comtrade("HS4")
    if args.level in ("HS6", "all"):
        fetch_and_clean_comtrade("HS6")
