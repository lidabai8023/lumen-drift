from pathlib import Path
import numpy as np
import pandas as pd
from linearmodels.panel import PanelOLS

ROOT = Path(__file__).resolve().parent.parent
PROC_DIR = ROOT / "data" / "processed"
df = pd.read_csv(PROC_DIR / "panel_hs85_monthly.csv", dtype={"hs4": str})

print("=== 1. Monthly Aggregate Vietnam HS85 Exports to US & Weighted Effective Tariff ===")
m = df.groupby("ym", as_index=False).agg(
    total_val_m=("customs_value", lambda x: x.sum() / 1e6),
    total_dut_m=("calc_duties", lambda x: x.sum() / 1e6),
    tpu=("tpu", "first"),
)
m["eff_tariff_pct"] = (m["total_dut_m"] / m["total_val_m"]) * 100
# Also compute excluding 8541
df_no8541 = df[df["hs4"] != "8541"]
m_no41 = df_no8541.groupby("ym", as_index=False).agg(
    val_no8541_m=("customs_value", lambda x: x.sum() / 1e6),
    dut_no8541_m=("calc_duties", lambda x: x.sum() / 1e6),
)
m_no41["eff_tariff_no8541_pct"] = (m_no41["dut_no8541_m"] / m_no41["val_no8541_m"]) * 100
m = m.merge(m_no41, on="ym")
print(m.round(2).to_string(index=False))

print("\n=== 2. Top 20 HS4 Summary (Mean Monthly Value $M, Zero Months, Mean/Max Effective Tariff %) ===")
top20 = df[df["top20_usa"] == True].copy()
p_sum = top20.groupby(["rank_by_usa_2023", "hs4"], as_index=False).agg(
    mean_mo_m=("customs_value", lambda x: x.mean() / 1e6),
    min_mo_m=("customs_value", lambda x: x.min() / 1e6),
    zero_months=("customs_value", lambda x: (x == 0).sum()),
    mean_tariff_2023=("tariff_eff", lambda x: x[top20.loc[x.index, "ym"] < "2025-01"].mean() * 100),
    mean_tariff_2025=("tariff_eff", lambda x: x[(top20.loc[x.index, "ym"] >= "2025-04") & (top20.loc[x.index, "ym"] <= "2026-02")].mean() * 100),
    mean_tariff_2026_post=("tariff_eff", lambda x: x[top20.loc[x.index, "ym"] >= "2026-07"].mean() * 100),
    max_tariff=("tariff_eff", lambda x: x.max() * 100),
    us_exp_pct=("us_exposure_2023", lambda x: x.iloc[0] * 100),
)
print(p_sum.round(2).to_string(index=False))

print("\n=== 3. Check All HS4 with extreme tariff_eff (> 50%) or zero months ===")
ext = df.groupby("hs4", as_index=False).agg(
    zero_months=("customs_value", lambda x: (x == 0).sum()),
    max_tariff_pct=("tariff_eff", lambda x: x.max() * 100),
    mean_mo_m=("customs_value", lambda x: x.mean() / 1e6),
)
print(ext[(ext["zero_months"] > 0) | (ext["max_tariff_pct"] > 30)].round(2).to_string(index=False))

print("\n=== 4. Quick Regressions: Top 20 excl 8541, and Single-Lag / Contemporaneous / Log(TPU) ===")
def run_reg(sub_df, cols, title):
    w = sub_df.copy()
    w["ym_dt"] = pd.to_datetime(w["ym"] + "-01")
    w = w.set_index(["hs4", "ym_dt"])
    mod = PanelOLS(w["ln_export"], w[cols], entity_effects=True, time_effects=True)
    res = mod.fit(cov_type="clustered", cluster_entity=True)
    print(f"\n--- {title} (N={res.nobs}, R2_within={res.rsquared_within:.4f}) ---")
    print(pd.DataFrame({"coef": res.params, "se": res.std_errors, "t": res.tstats, "p": res.pvalues}).round(4))

top20_no41 = df[(df["top20_usa"] == True) & (df["hs4"] != "8541")].copy()
run_reg(top20_no41, ["tpu_x_exp_lag0", "tpu_x_exp_lag1", "tpu_x_exp_lag2", "tpu_x_exp_lag3", "tariff_eff"], "Top 20 excl 8541 (Full lags 0..3)")

# Check using ln(TPU) instead of standardized linear TPU (since 2025-04 spike is 20x!)
df["ln_tpu"] = np.log(df["tpu"])
# Rebuild lags for ln_tpu by ym
tpu_df = pd.read_csv(PROC_DIR / "tpu_monthly.csv")
tpu_df["ln_tpu_lag0"] = np.log(tpu_df["tpu"])
for k in range(1, 4):
    tpu_df[f"ln_tpu_lag{k}"] = np.log(tpu_df[f"tpu_lag{k}"])
df2 = df.merge(tpu_df[["ym", "ln_tpu_lag0", "ln_tpu_lag1", "ln_tpu_lag2", "ln_tpu_lag3"]], on="ym", how="left")
for k in range(4):
    df2[f"lntpu_x_exp_lag{k}"] = df2[f"ln_tpu_lag{k}"] * df2["us_exposure_2023"]

run_reg(df2[(df2["top20_usa"] == True) & (df2["hs4"] != "8541")],
        ["lntpu_x_exp_lag0", "lntpu_x_exp_lag1", "lntpu_x_exp_lag2", "lntpu_x_exp_lag3", "tariff_eff"],
        "Top 20 excl 8541 with ln(TPU)")
run_reg(df2[df2["top20_usa"] == True],
        ["lntpu_x_exp_lag0", "lntpu_x_exp_lag1", "lntpu_x_exp_lag2", "lntpu_x_exp_lag3", "tariff_eff"],
        "Top 20 incl 8541 with ln(TPU)")
