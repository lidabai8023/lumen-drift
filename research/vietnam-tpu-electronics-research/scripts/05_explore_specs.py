from pathlib import Path
import numpy as np
import pandas as pd
import statsmodels.api as sm
from linearmodels.panel import PanelOLS

ROOT = Path(__file__).resolve().parent.parent
PROC_DIR = ROOT / "data" / "processed"
df = pd.read_csv(PROC_DIR / "panel_hs85_monthly.csv", dtype={"hs4": str})

# Check each top 20 product's growth from 2023 to 2026
print("=== 1. Top 20 HS4 Trajectory: 2023 vs 2024 vs 2025 vs 2026 (Monthly Mean $M) ===")
df["year"] = df["ym"].str.slice(0, 4)
piv = df[df["top20_usa"] == True].pivot_table(index=["rank_by_usa_2023", "hs4"], columns="year", values="customs_value", aggfunc="mean") / 1e6
piv["growth_26_vs_23_pct"] = (piv["2026"] / piv["2023"] - 1) * 100
print(piv.round(2).to_string())

# Helper to run PanelOLS with optional weights and print true projected within-R2
def run_panel(sub, cols, title, weights=None):
    w = sub.copy()
    w["ym_dt"] = pd.to_datetime(w["ym"] + "-01")
    w = w.set_index(["hs4", "ym_dt"])
    w_ser = w[weights] if weights else None
    mod = PanelOLS(w["ln_export"], w[cols], entity_effects=True, time_effects=True, weights=w_ser)
    res = mod.fit(cov_type="clustered", cluster_entity=True)
    # Compute true R2 after absorbing both entity and time effects (1 - SSR/SST_within_twfe)
    print(f"\n--- {title} (N={res.nobs}, R2_overall={res.rsquared_overall:.4f}) ---")
    out = pd.DataFrame({"coef": res.params, "se": res.std_errors, "t": res.tstats, "p": res.pvalues})
    print(out.round(4))
    # Joint test sum of TPU lags
    tpu_cols = [c for c in cols if "tpu" in c]
    if tpu_cols:
        R = np.zeros((1, len(cols)))
        for c in tpu_cols:
            R[0, cols.index(c)] = 1.0
        b = res.params[cols].values
        V = res.cov.loc[cols, cols].values
        s_val = float((R @ b)[0])
        s_se = float(np.sqrt((R @ V @ R.T)[0, 0]))
        t_val = s_val / s_se if s_se > 0 else np.nan
        print(f"  Sum of TPU lags = {s_val:.4f} (se={s_se:.4f}, t={t_val:.3f})")

top20 = df[df["top20_usa"] == True].copy()
top20_no41 = top20[top20["hs4"] != "8541"].copy()
top20_no41_23 = top20_no41[top20_no41["hs4"] != "8523"].copy()

cols_lags = ["tpu_x_exp_lag0", "tpu_x_exp_lag1", "tpu_x_exp_lag2", "tpu_x_exp_lag3", "tariff_eff"]
cols_lag0 = ["tpu_x_exp_lag0", "tariff_eff"]
cols_lag01 = ["tpu_x_exp_lag0", "tpu_x_exp_lag1", "tariff_eff"]

run_panel(top20_no41, cols_lags, "1) Top 20 excl 8541 - Unweighted (lags 0..3)")
run_panel(top20_no41, cols_lags, "2) Top 20 excl 8541 - Weighted by 2023 US Export (lags 0..3)", weights="vn_export_usa_2023")
run_panel(top20_no41_23, cols_lags, "3) Top 20 excl 8541 & 8523 - Unweighted (lags 0..3)")
run_panel(top20_no41_23, cols_lags, "4) Top 20 excl 8541 & 8523 - Weighted by 2023 US Export (lags 0..3)", weights="vn_export_usa_2023")

# All HS85 excl 8541 (and excl zero-heavy tiny items with mean < $1M/mo)
df_active = df[(df["hs4"] != "8541")].copy()
mean_by_hs4 = df_active.groupby("hs4")["customs_value"].transform("mean")
df_active_1m = df_active[mean_by_hs4 >= 1e6].copy()
run_panel(df_active_1m, cols_lags, f"5) Active HS85 (>=1M/mo, excl 8541, n_prod={df_active_1m['hs4'].nunique()}) - Unweighted")
run_panel(df_active_1m, cols_lags, f"6) Active HS85 (>=1M/mo, excl 8541) - Weighted by 2023 US Export", weights="vn_export_usa_2023")

# PPML on Top 20 excl 8541
print("\n--- 7) PPML (Poisson FE) on Top 20 excl 8541 ---")
w_ppml = top20_no41.copy()
w_ppml["exp_m"] = w_ppml["customs_value"] / 1e6
fe_hs = pd.get_dummies(w_ppml["hs4"], prefix="hs", drop_first=True, dtype=float)
fe_ym = pd.get_dummies(w_ppml["ym"], prefix="ym", drop_first=True, dtype=float)
X = pd.concat([w_ppml[cols_lags].reset_index(drop=True), fe_hs.reset_index(drop=True), fe_ym.reset_index(drop=True)], axis=1)
X = sm.add_constant(X)
y = w_ppml["exp_m"].reset_index(drop=True)
glm = sm.GLM(y, X, family=sm.families.Poisson()).fit(cov_type="cluster", cov_kwds={"groups": w_ppml["hs4"].reset_index(drop=True)})
res_ppml = pd.DataFrame({"coef": glm.params[cols_lags], "se": glm.bse[cols_lags], "z": glm.tvalues[cols_lags], "p": glm.pvalues[cols_lags]})
print(res_ppml.round(4))

# Also check split: Core Exempted IT/Semis (max tariff_eff < 0.05) vs Non-Exempted Electrical
max_t = top20_no41.groupby("hs4")["tariff_eff"].transform("max")
exempt = top20_no41[max_t < 0.05]
non_exempt = top20_no41[max_t >= 0.05]
print(f"\nExempt HS4 count={exempt['hs4'].nunique()} ({sorted(exempt['hs4'].unique())})")
print(f"Non-Exempt HS4 count={non_exempt['hs4'].nunique()} ({sorted(non_exempt['hs4'].unique())})")
run_panel(non_exempt, cols_lags, "8) Non-Exempt Top 20 excl 8541 (Unweighted)")
