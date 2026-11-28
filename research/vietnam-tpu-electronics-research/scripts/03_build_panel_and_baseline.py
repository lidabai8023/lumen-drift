"""
Build the HS85 (HS4 or HS6) x monthly panel and run the baseline TWFE distributed-lag regression.

Automatically detects US import trade data in data/raw/:
  - HS4: data/raw/census_vn_hs85_monthly.csv (or USITC DataWeb export)
  - HS6: data/raw/census_vn_hs85_hs6_monthly.csv
  - Optional controls: data/raw/census_controls_hs85_{hs4|hs6}_monthly.csv (US imports from China & World)
"""

import argparse
from pathlib import Path
import numpy as np
import pandas as pd
from linearmodels.panel import PanelOLS
import matplotlib.pyplot as plt

ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = ROOT / "data" / "raw"
PROC_DIR = ROOT / "data" / "processed"
OUT_TAB = ROOT / "output" / "tables"
OUT_FIG = ROOT / "output" / "figures"
OUT_TAB.mkdir(parents=True, exist_ok=True)
OUT_FIG.mkdir(parents=True, exist_ok=True)


def parse_usitc_export(path: Path) -> pd.DataFrame:
    if path.suffix.lower() in (".xlsx", ".xls"):
        df = pd.read_excel(path)
    else:
        lines = path.read_text(encoding="utf-8-sig", errors="ignore").splitlines()
        header_idx = 0
        for i, line in enumerate(lines[:15]):
            low = line.lower()
            if ("hts" in low or "commodity" in low or "hs" in low) and (
                "customs" in low or "value" in low or "month" in low or "year" in low
            ):
                header_idx = i
                break
        df = pd.read_csv(path, skiprows=header_idx)

    df.columns = [str(c).strip() for c in df.columns]
    cols_low = {c: c.lower() for c in df.columns}
    hs_col = next(
        (c for c, cl in cols_low.items() if any(k in cl for k in ["hts", "hs", "commodity", "code"]) and "desc" not in cl),
        None,
    )
    if hs_col is None:
        raise ValueError(f"Cannot identify HS code column in {path.name}. Columns: {list(df.columns)}")

    df["hs4"] = df[hs_col].astype(str).str.extract(r"(\d{4})")[0]
    df = df[df["hs4"].str.match(r"^85\d{2}$", na=False)].copy()

    val_col = next((c for c, cl in cols_low.items() if "customs value" in cl or "con_val" in cl), None)
    dut_col = next((c for c, cl in cols_low.items() if "calculated dut" in cl or "cal_dut" in cl), None)
    year_col = next((c for c, cl in cols_low.items() if cl == "year"), None)
    month_col = next((c for c, cl in cols_low.items() if cl == "month"), None)
    ym_col = next((c for c, cl in cols_low.items() if cl in ("ym", "time", "period", "year-month", "date")), None)

    if val_col and dut_col and (ym_col or (year_col and month_col)):
        if ym_col:
            df["ym"] = pd.to_datetime(df[ym_col].astype(str), errors="coerce").dt.to_period("M").astype(str)
        else:
            m_map = {
                "january": 1, "jan": 1, "february": 2, "feb": 2, "march": 3, "mar": 3,
                "april": 4, "apr": 4, "may": 5, "june": 6, "jun": 6,
                "july": 7, "jul": 7, "august": 8, "aug": 8, "september": 9, "sep": 9,
                "october": 10, "oct": 10, "november": 11, "nov": 11, "december": 12, "dec": 12,
            }
            m_num = df[month_col].astype(str).str.strip().str.lower().map(lambda x: m_map.get(x, pd.to_numeric(x, errors="coerce")))
            y_num = pd.to_numeric(df[year_col], errors="coerce")
            df["ym"] = [f"{int(y):04d}-{int(m):02d}" if pd.notna(y) and pd.notna(m) else None for y, m in zip(y_num, m_num)]
        df["customs_value"] = pd.to_numeric(df[val_col].astype(str).str.replace(",", "", regex=False), errors="coerce").fillna(0.0)
        df["calc_duties"] = pd.to_numeric(df[dut_col].astype(str).str.replace(",", "", regex=False), errors="coerce").fillna(0.0)
        return df.groupby(["hs4", "ym"], as_index=False)[["customs_value", "calc_duties"]].sum()

    dtype_col = next((c for c, cl in cols_low.items() if "data type" in cl or "measure" in cl), None)
    month_cols = []
    for c in df.columns:
        dt = pd.to_datetime(c, errors="coerce")
        if pd.notna(dt) and 2020 <= dt.year <= 2030:
            month_cols.append((c, dt.strftime("%Y-%m")))
    if dtype_col and month_cols:
        melted = df.melt(id_vars=["hs4", dtype_col], value_vars=[c for c, _ in month_cols], var_name="m_raw", value_name="val")
        melted["ym"] = melted["m_raw"].map(dict(month_cols))
        melted["val"] = pd.to_numeric(melted["val"].astype(str).str.replace(",", "", regex=False), errors="coerce").fillna(0.0)
        melted["measure"] = melted[dtype_col].astype(str).str.lower().map(
            lambda s: "calc_duties" if "dut" in s else ("customs_value" if "customs" in s or "val" in s else "other")
        )
        melted = melted[melted["measure"].isin(["customs_value", "calc_duties"])]
        piv = melted.pivot_table(index=["hs4", "ym"], columns="measure", values="val", aggfunc="sum").reset_index()
        piv["customs_value"] = piv.get("customs_value", 0.0).fillna(0.0)
        piv["calc_duties"] = piv.get("calc_duties", 0.0).fillna(0.0)
        return piv[["hs4", "ym", "customs_value", "calc_duties"]]

    raise ValueError(f"Unrecognized USITC export layout in {path.name}.")


def load_trade_data(level: str = "HS4") -> pd.DataFrame:
    level = level.upper()
    code_col = "hs4" if level == "HS4" else "hs6"
    if level == "HS6":
        p6 = RAW_DIR / "census_vn_hs85_hs6_monthly.csv"
        if not p6.exists():
            raise FileNotFoundError(
                f"Missing {p6}. Run: python scripts/02_fetch_census_api.py --key YOUR_CENSUS_API_KEY --level HS6 --with-controls"
            )
        df = pd.read_csv(p6, dtype={"hs6": str, "hs4": str})
        return df.groupby(["hs6", "ym"], as_index=False)[["customs_value", "calc_duties"]].sum()

    census_csv = RAW_DIR / "census_vn_hs85_monthly.csv"
    if census_csv.exists():
        print(f"[Panel] Loading Census trade data: {census_csv}")
        df = pd.read_csv(census_csv, dtype={"hs4": str})
        return df.groupby(["hs4", "ym"], as_index=False)[["customs_value", "calc_duties"]].sum()

    usitc_files = sorted(
        list(RAW_DIR.glob("usitc*.csv"))
        + list(RAW_DIR.glob("usitc*.xlsx"))
        + list(RAW_DIR.glob("DataWeb*.csv"))
        + list(RAW_DIR.glob("DataWeb*.xlsx"))
    )
    if usitc_files:
        print(f"[Panel] Loading USITC DataWeb export: {usitc_files[0]}")
        return parse_usitc_export(usitc_files[0])

    raise FileNotFoundError("No US import trade file found in data/raw/.")


def build_panel(level: str = "HS4") -> pd.DataFrame:
    level = level.upper()
    code_col = "hs4" if level == "HS4" else "hs6"
    desc_col = "hs4_desc" if level == "HS4" else "hs6_desc"

    trade = load_trade_data(level)
    tpu = pd.read_csv(PROC_DIR / "tpu_monthly.csv")
    exp_path = PROC_DIR / ("comtrade_2023_us_exposure.csv" if level == "HS4" else "comtrade_2023_us_exposure_hs6.csv")
    exp = pd.read_csv(exp_path, dtype={"cmdCode": str}).rename(columns={"cmdCode": code_col})

    months = sorted(m for m in trade["ym"].unique() if m >= "2023-01")
    codes = sorted(set(trade[code_col]).intersection(set(exp[code_col])))
    grid = pd.MultiIndex.from_product([codes, months], names=[code_col, "ym"]).to_frame(index=False)

    panel = grid.merge(trade, on=[code_col, "ym"], how="left")
    panel["customs_value"] = panel["customs_value"].fillna(0.0)
    panel["calc_duties"] = panel["calc_duties"].fillna(0.0)
    panel["tariff_eff"] = np.where(panel["customs_value"] > 0, panel["calc_duties"] / panel["customs_value"], 0.0)
    panel["ln_export"] = np.log1p(panel["customs_value"])

    keep_exp_cols = [code_col, "vn_export_usa_2023", "vn_export_world_2023", "us_exposure_2023", "rank_by_usa_2023", "top15_usa", "top20_usa", desc_col]
    for extra_col in ("top30_usa", "top50_usa", "hs4"):
        if extra_col in exp.columns and extra_col not in keep_exp_cols:
            keep_exp_cols.append(extra_col)
    panel = panel.merge(exp[keep_exp_cols], on=code_col, how="left")
    panel = panel.merge(
        tpu[["ym", "tpu", "tpu_z", "tpu_z_lag0", "tpu_z_lag1", "tpu_z_lag2", "tpu_z_lag3"]],
        on="ym",
        how="inner",
    )

    for k in range(0, 4):
        panel[f"tpu_x_exp_lag{k}"] = panel[f"tpu_z_lag{k}"] * panel["us_exposure_2023"]

    panel["month_num"] = panel["ym"].str.slice(5, 7).astype(int)
    panel["is_tet"] = panel["month_num"].isin([1, 2]).astype(int)

    # Census-based 2023 total and ranking (to check Comtrade vs Census mirror consistency)
    cen_2023 = (
        panel[panel["ym"].str.startswith("2023-")]
        .groupby(code_col, as_index=False)["customs_value"]
        .sum()
        .rename(columns={"customs_value": "vn_census_usa_2023"})
    )
    cen_2023["rank_by_census_2023"] = cen_2023["vn_census_usa_2023"].rank(ascending=False, method="first").astype(int)
    cen_2023["top20_census"] = cen_2023["rank_by_census_2023"] <= 20
    panel = panel.merge(cen_2023, on=code_col, how="left")

    # Optional US imports from China & World controls + China duties/wedge (from 02_fetch_census_api.py --with-controls)
    ctrl_path = RAW_DIR / f"census_controls_hs85_{level.lower()}_monthly.csv"
    if ctrl_path.exists():
        ctrl = pd.read_csv(ctrl_path, dtype={code_col: str})
        merge_cols = [code_col, "ym", "us_imp_world", "us_imp_china", "us_imp_row"]
        if "cn_calc_duties" in ctrl.columns:
            merge_cols.append("cn_calc_duties")
        panel = panel.merge(ctrl[merge_cols], on=[code_col, "ym"], how="left")
        for c in ("us_imp_world", "us_imp_china", "us_imp_row"):
            panel[c] = panel[c].fillna(0.0)
        if "cn_calc_duties" not in panel.columns:
            panel["cn_calc_duties"] = 0.0
        else:
            panel["cn_calc_duties"] = panel["cn_calc_duties"].fillna(0.0)
        panel["ln_us_imp_china"] = np.log1p(panel["us_imp_china"])
        panel["ln_us_imp_row"] = np.log1p(panel["us_imp_row"])
        base23 = (
            panel[panel["ym"].str.startswith("2023-")]
            .groupby(code_col, as_index=False)[["us_imp_world", "us_imp_china"]]
            .sum()
            .rename(columns={"us_imp_world": "us_imp_world_2023", "us_imp_china": "cn_census_usa_2023"})
        )
        panel = panel.merge(base23, on=code_col, how="left")
        panel["vn_share_us_imp_2023"] = np.where(
            panel["us_imp_world_2023"] > 0, panel["vn_census_usa_2023"] / panel["us_imp_world_2023"], 0.0
        )
        panel["cn_share_us_imp_2023"] = np.where(
            panel["us_imp_world_2023"] > 0, panel["cn_census_usa_2023"] / panel["us_imp_world_2023"], 0.0
        )
        panel["cn_has_imp"] = (panel["us_imp_china"] > 0).astype(int)
        panel["cn_tariff_eff_raw"] = np.where(
            panel["us_imp_china"] > 0, panel["cn_calc_duties"] / panel["us_imp_china"], np.nan
        )
        panel = panel.sort_values([code_col, "ym"]).reset_index(drop=True)
        panel["cn_tariff_eff"] = (
            panel.groupby(code_col)["cn_tariff_eff_raw"]
            .transform(lambda s: s.ffill().bfill())
            .fillna(0.0)
        )
        panel["cn_vn_tariff_wedge"] = panel["cn_tariff_eff"] - panel["tariff_eff"]
        for k in range(0, 4):
            panel[f"cn_tpu_lag{k}"] = panel[f"tpu_z_lag{k}"] * panel["cn_share_us_imp_2023"]
        print(f"[Panel] Merged US import controls, China duties & tariff wedge from {ctrl_path}")

    out_csv = PROC_DIR / ("panel_hs85_monthly.csv" if level == "HS4" else "panel_hs85_hs6_monthly.csv")
    panel.to_csv(out_csv, index=False)
    print(
        f"[Panel] Built balanced {level} panel: {len(panel)} obs "
        f"({panel[code_col].nunique()} codes x {panel['ym'].nunique()} months, {panel['ym'].min()}..{panel['ym'].max()}) -> {out_csv}"
    )

    # Mirror comparison diagnostic
    diag = (
        panel.groupby(code_col, as_index=False)
        .first()[[code_col, "rank_by_usa_2023", "rank_by_census_2023", "vn_export_usa_2023", "vn_census_usa_2023"]]
        .sort_values("rank_by_census_2023")
        .head(20)
    )
    diag["cen_com_ratio"] = diag["vn_census_usa_2023"] / diag["vn_export_usa_2023"].replace(0, np.nan)
    print("\n[Diagnostic] Top 20 by Census 2023 vs Comtrade 2023 (mirror ratio):")
    print(diag.round(2).to_string(index=False))
    return panel


def run_twfe(df: pd.DataFrame, code_col: str, label: str):
    work = df.copy()
    work["ym_dt"] = pd.to_datetime(work["ym"] + "-01")
    work = work.set_index([code_col, "ym_dt"])
    exog_cols = ["tpu_x_exp_lag0", "tpu_x_exp_lag1", "tpu_x_exp_lag2", "tpu_x_exp_lag3", "tariff_eff"]
    if "ln_us_imp_row" in work.columns:
        exog_cols.append("ln_us_imp_row")
    mod = PanelOLS(work["ln_export"], work[exog_cols], entity_effects=True, time_effects=True)
    res = mod.fit(cov_type="clustered", cluster_entity=True)
    print(f"\n=== Baseline TWFE: {label} (N={res.nobs}, R2_within={res.rsquared_within:.4f}) ===")
    tbl = pd.DataFrame({"coef": res.params, "se": res.std_errors, "t": res.tstats, "pval": res.pvalues})
    print(tbl.round(4))
    tbl["sample"] = label
    tbl["nobs"] = res.nobs
    tbl["r2_within"] = res.rsquared_within
    return res, tbl


def plot_dynamic_betas(res, label: str, out_path: Path):
    lags = [0, 1, 2, 3]
    coefs = [res.params[f"tpu_x_exp_lag{k}"] for k in lags]
    ses = [res.std_errors[f"tpu_x_exp_lag{k}"] for k in lags]
    ci95 = [1.96 * s for s in ses]

    plt.figure(figsize=(7, 4.2), dpi=150)
    plt.axhline(0, color="gray", linestyle="--", linewidth=1)
    plt.errorbar(lags, coefs, yerr=ci95, fmt="o-", capsize=5, linewidth=2, markersize=6, color="#1f4e79")
    plt.xticks(lags, ["t (lag 0)", "t-1", "t-2", "t-3"])
    plt.xlabel("TPU Shock Lag (Months)")
    plt.ylabel("Coefficient on TPU_z x US_Exposure_2023")
    plt.title(f"Dynamic Effect of Pure TPU on Vietnam->US Electronics Exports ({label})")
    plt.tight_layout()
    plt.savefig(out_path)
    plt.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--level", choices=["HS4", "HS6"], default="HS4")
    args = parser.parse_args()

    panel = build_panel(args.level)
    code_col = "hs4" if args.level == "HS4" else "hs6"
    hs4_series = panel["hs4"] if args.level == "HS4" else panel["hs4"]
    masks = [
        ("Top 20 excl 8541", (panel["top20_usa"] == True) & (hs4_series != "8541")),
        ("All Active excl 8541", hs4_series != "8541"),
    ]
    tables = []
    for sub_label, mask in masks:
        sub = panel[mask].dropna(subset=["tpu_x_exp_lag3"])
        res, tbl = run_twfe(sub, code_col, sub_label)
        tables.append(tbl.reset_index().rename(columns={"index": "var"}))
        if sub_label.startswith("Top 20") and args.level == "HS4":
            plot_dynamic_betas(res, sub_label, OUT_FIG / "dynamic_beta_top20.png")

    all_tbl = pd.concat(tables, ignore_index=True)
    out_tab = OUT_TAB / ("baseline_twfe.csv" if args.level == "HS4" else "baseline_twfe_hs6.csv")
    all_tbl.to_csv(out_tab, index=False)
    print(f"[Output] Saved regression tables -> {out_tab}")
