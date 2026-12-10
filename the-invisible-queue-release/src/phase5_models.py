"""Phase 5 fixed, nonlinear and context-dependent choice models.

The input is the frozen Phase 4 Parquet. This script does not rebuild earlier phases.
Plotting is delegated to the R script; Python writes only numeric source data.
"""
from __future__ import annotations
import argparse
from pathlib import Path
import json
import numpy as np
import pandas as pd
import statsmodels.api as sm
from scipy.stats import chi2, norm
from scipy.special import expit
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import log_loss, brier_score_loss
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import StandardScaler


def odd_hinge(x, knot):
    return np.sign(x) * np.maximum(np.abs(x) - knot, 0)


def make_design(frame, model):
    d = frame["delta_D_m"].to_numpy(float) / 100
    l = frame["delta_L_min"].to_numpy(float)
    f = frame["delta_F_final"].to_numpy(float)
    w = frame["delta_W_min"].to_numpy(float) / 10
    data = {"D_100m": d, "L_1min": l, "FCFS": f, "W_10min": w}
    if model >= 2:
        data.update(D_hinge_300m=odd_hinge(d, 3), D_hinge_1000m=odd_hinge(d, 10),
                    L_hinge_2min=odd_hinge(l, 2), L_hinge_5min=odd_hinge(l, 5),
                    W_hinge_10min=odd_hinge(w, 1), W_hinge_30min=odd_hinge(w, 3))
    if model >= 3:
        c = np.arcsinh((frame["earliest_deadline_state_min"].to_numpy(float) + 12) / 10)
        data.update(D_context=d*c, L_context=l*c, D_context_sq=d*c*c, L_context_sq=l*c*c)
    if model >= 4:
        data["N_count"] = frame["delta_N"].to_numpy(float)
    return pd.DataFrame(data, index=frame.index)


def clustered_rate(z, outcome, group):
    y = np.asarray(z[outcome], float)
    ids = z[group].to_numpy()
    p = y.mean()
    s = pd.DataFrame({"id": ids, "res": y-p}).groupby("id").res.sum().to_numpy()
    g = len(s)
    se = np.sqrt(g/(g-1) * (s@s) / len(y)**2)
    return dict(n=len(y), riders=g, proportion=p, ci_low=max(0,p-1.96*se), ci_high=min(1,p+1.96*se))


def p_ci(beta, cov, X):
    z = np.asarray(X) @ beta
    p = 1/(1+np.exp(-np.clip(z,-35,35)))
    mean = p.mean()
    grad = (np.asarray(X) * (p*(1-p))[:,None]).mean(axis=0)
    se = np.sqrt(max(0, grad@cov@grad))
    return mean, max(0,mean-1.96*se), min(1,mean+1.96*se), grad


def courier_covariance(X, y, beta, riders):
    """CR1 sandwich using stable residual scores, including saturated fitted tails."""
    a = np.asarray(X,float)
    p = expit(np.clip(a@beta,-35,35))
    bread = a.T @ (a * (p*(1-p))[:,None])
    score = pd.DataFrame(a * (y-p)[:,None]).assign(rider=riders).groupby("rider").sum().to_numpy()
    g,n,k = score.shape[0],len(y),a.shape[1]
    bi = np.linalg.pinv(bread)
    return bi @ (score.T@score) @ bi * (g/(g-1)) * ((n-1)/(n-k))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    out = args.out
    (out/"source_data").mkdir(parents=True,exist_ok=True)
    (out/"models").mkdir(exist_ok=True)
    d = pd.read_parquet(args.input)
    assert len(d)==73867 and d.episode_id.is_unique and d.courier_id.nunique()==4620
    assert d.choice_AB.isin([0,1]).all()
    assert d.groupby("courier_id").fold_id.nunique().max()==1
    y = d.choice_AB.to_numpy(int)
    riders = d.courier_id.to_numpy()
    fits = {}; cv = []; rows = []; coefficients = []; wald_rows = []
    for m in range(1,5):
        name = f"M{m}"
        X = make_design(d,m)
        assert np.isfinite(X.to_numpy()).all()
        # All columns reverse under an A/B swap; there is no intercept.
        swapped = d.iloc[:200].copy()
        for col in ["delta_D_m","delta_L_min","delta_F_final","delta_W_min","delta_N"]:
            swapped[col] *= -1
        assert np.allclose(make_design(swapped,m),-X.iloc[:200])
        res = sm.GLM(y,X,family=sm.families.Binomial()).fit(maxiter=100)
        assert res.converged and np.isfinite(res.params).all()
        cov = courier_covariance(X,y,res.params.to_numpy(),riders)
        se_all = np.sqrt(np.diag(cov))
        assert np.isfinite(se_all).all()
        fits[name] = dict(beta=res.params.to_numpy(),cov=cov,columns=X.columns.tolist())
        for col, b, se in zip(X.columns,res.params,se_all):
            coefficients.append(dict(model=name,term=col,beta=b,se_cluster=se,
                ci_low=b-1.96*se,ci_high=b+1.96*se,p_value=2*norm.sf(abs(b/se)),odds_ratio=np.exp(np.clip(b,-30,30))))
        pred = np.empty(len(d))
        for fold in sorted(d.fold_id.unique()):
            tr = d.fold_id.to_numpy()!=fold
            te = ~tr
            model = make_pipeline(StandardScaler(with_mean=False), LogisticRegression(
                penalty=None,fit_intercept=False,solver="lbfgs",max_iter=300,tol=1e-8))
            model.fit(X.to_numpy()[tr],y[tr])
            pred[te] = model.predict_proba(X.to_numpy()[te])[:,1]
            cv.append(dict(model=name,fold=int(fold),n=int(te.sum()),riders=int(np.unique(riders[te]).size),
                           log_loss=log_loss(y[te],pred[te]),brier=brier_score_loss(y[te],pred[te])))
        ll = float(res.llf)
        rows.append(dict(model=name,n=len(d),riders=d.courier_id.nunique(),df=len(res.params),
                         log_likelihood=ll,AIC=-2*ll+2*len(res.params),
                         BIC=-2*ll+np.log(len(d))*len(res.params),
                         cv_log_loss=log_loss(y,pred),cv_brier=brier_score_loss(y,pred),
                         converged=res.converged))
        np.savez(out/"models"/f"{name}_clustered.npz",beta=fits[name]["beta"],cov=fits[name]["cov"],
                 columns=np.array(fits[name]["columns"],dtype=str))
        if m>1:
            newcols = X.columns.difference(make_design(d,m-1).columns,sort=False).tolist()
            idx = np.array([X.columns.get_loc(c) for c in newcols])
            b = res.params.to_numpy()[idx]
            V = cov[np.ix_(idx,idx)]
            stat = float(b @ np.linalg.pinv(V) @ b)
            wald_rows.append(dict(comparison=f"M{m} vs M{m-1}",terms="; ".join(newcols),
                                  chi_square=stat,df=len(idx),p_value=chi2.sf(stat,len(idx))))
    pd.DataFrame(rows).to_csv(out/"model_fit.csv",index=False)
    pd.DataFrame(cv).to_csv(out/"model_cv_folds.csv",index=False)
    pd.DataFrame(coefficients).to_csv(out/"model_coefficients_full.csv",index=False)
    pd.DataFrame(wald_rows).to_csv(out/"model_wald_tests.csv",index=False)
    # Table 1 is a compact long-form table; supplementary CSV holds all basis coefficients.
    tab=[]
    for row in rows:
        for key in ["n","riders","df","log_likelihood","AIC","BIC","cv_log_loss","cv_brier"]:
            tab.append(dict(panel="B. Specification and fit",measure=key,model=row["model"],value=row[key]))
    for cf in coefficients:
        if cf["model"]=="M1":
            tab.append(dict(panel="A. Interpretable fixed estimates",measure=cf["term"],model="M1",
                            value=cf["beta"],ci_low=cf["ci_low"],ci_high=cf["ci_high"],p_value=cf["p_value"]))
    for w in wald_rows:
        tab.append(dict(panel="C. Joint tests",measure=w["comparison"]+" clustered Wald p",model=w["comparison"].split()[0],value=w["p_value"]))
    pd.DataFrame(tab).to_csv(out/"table01_joint_choice_models.csv",index=False)

    # Correlation and strict-conflict descriptive counts.
    corr = d[["delta_D_m","delta_L_min","delta_F_final","delta_W_min","delta_N"]].corr()
    corr.to_csv(out/"predictor_correlations.csv")
    conflict = d[d.conflict_D_L].copy()
    ln = d[d.conflict_L_N].copy()
    pd.DataFrame([dict(type="D-L",**clustered_rate(conflict,"choose_commitment","courier_id")),
                  dict(type="L-N",**clustered_rate(ln,"choose_min_total_lateness","courier_id"))]).to_csv(
                      out/"conflict_raw_rates.csv",index=False)
    pd.DataFrame({"conflict":["D-L","D-F","L-F","L-N"],
                  "n":[int(d[c].sum()) for c in ["conflict_D_L","conflict_D_F","conflict_L_F","conflict_L_N"]]}).to_csv(
                      out/"conflict_counts.csv",index=False)
    # Cache only parameters and analytic dataset-derived aggregates, never raw dispatch rows.
    with open(out/"model_specification.json","w") as f:
        json.dump({"M1":"D/100m + L/min + FCFS + W/10min",
                   "M2":"M1 + odd linear-spline hinges: D 300/1000m; L 2/5min; W 10/30min",
                   "M3":"M2 + D,L interacted with asinh((deadline+12)/10) and its square",
                   "M4":"M3 + delta_N; all models no intercept; cluster by courier; 5 Phase4 folds"},f,indent=2)
    print(pd.DataFrame(rows).to_string(index=False))
    print(pd.DataFrame(wald_rows).to_string(index=False))

if __name__ == "__main__":
    main()
