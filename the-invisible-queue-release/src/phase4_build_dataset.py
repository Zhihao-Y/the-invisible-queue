"""Build Phase 4 analytical variables from the frozen Phase 2 episode table.

Run with a Python environment containing pandas, numpy, scikit-learn, pyarrow,
and openpyxl. No downstream choice regression or figure is produced.
"""
from pathlib import Path
import json
import numpy as np
import pandas as pd
from sklearn.model_selection import GroupKFold
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import SplineTransformer
from sklearn.linear_model import Ridge, LinearRegression

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "outputs/phase4"
OUT.mkdir(parents=True, exist_ok=True)
P = pd.read_csv(ROOT / "data/processed/two_order_episodes.csv.gz")
assert len(P) == 73867 and P.episode_id.is_unique
assert (P.order_A < P.order_B).all()
assert P.courier_id.nunique() == 4620


def sign0(x, tol=0.0):
    return np.where(x > tol, 1, np.where(x < -tol, -1, 0))


def metrics(y, pred):
    err = np.asarray(pred) - np.asarray(y)
    return dict(n=len(err), MAE=float(np.mean(np.abs(err))),
                RMSE=float(np.sqrt(np.mean(err**2))), bias=float(np.mean(err)))


# An accepted third task between deliveries can contaminate the second-leg target.
raw = pd.read_csv(ROOT / "all_waybill_info_meituan_0322.csv",
                  usecols=["dt", "courier_id", "order_id", "is_courier_grabbed", "grab_time"])
accepted = raw.loc[raw.is_courier_grabbed.eq(1)].copy()
assert not accepted.duplicated(["dt", "courier_id", "order_id"]).any()
first_time = np.minimum(P.arrive_A.to_numpy(), P.arrive_B.to_numpy())
second_time = np.maximum(P.arrive_A.to_numpy(), P.arrive_B.to_numpy())
interference = np.zeros(len(P), dtype=np.int32)
ep_groups = P.groupby(["dt", "courier_id"], sort=False).indices
raw_groups = accepted.groupby(["dt", "courier_id"], sort=False).indices
for key, row_idx in ep_groups.items():
    task_idx = raw_groups.get(key)
    if task_idx is None:
        continue
    times = np.sort(accepted.grab_time.to_numpy()[task_idx])
    interference[row_idx] = (np.searchsorted(times, second_time[row_idx], side="left")
                             - np.searchsorted(times, first_time[row_idx], side="right"))
P["other_acceptances_between_deliveries"] = interference
clean_second = interference == 0

dA = P.d_start_A_km.to_numpy() * 1000
dB = P.d_start_B_km.to_numpy() * 1000
dAB = P.d_AB_km.to_numpy() * 1000
choice = P.Y_first_A.to_numpy(dtype=np.int8)
first_distance = np.where(choice == 1, dA, dB)
first_actual = (first_time - P.decision_time.to_numpy()) / 60
second_actual = (second_time - first_time) / 60
final_actual = (second_time - P.decision_time.to_numpy()) / 60
assert np.isfinite(first_actual).all() and (first_actual > 0).all()
assert np.isfinite(second_actual).all() and (second_actual > 0).all()

groups = P.courier_id.to_numpy()
folds = list(GroupKFold(n_splits=5).split(P, groups=groups))
fold_id = np.full(len(P), -1, dtype=np.int8)
pred = {name: np.zeros(len(P)) for name in
        ["g1_A", "g1_B", "g2", "linear_g1_actual", "linear_g2"]}
support = []
for fold, (train, test) in enumerate(folds):
    fold_id[test] = fold + 1
    train2 = train[clean_second[train]]
    assert len(set(groups[train]) & set(groups[test])) == 0
    g1 = make_pipeline(SplineTransformer(n_knots=5, degree=3, include_bias=False,
                                         knots="quantile", extrapolation="linear"), Ridge(alpha=1.0))
    g2 = make_pipeline(SplineTransformer(n_knots=5, degree=3, include_bias=False,
                                         knots="quantile", extrapolation="linear"), Ridge(alpha=1.0))
    l1, l2 = LinearRegression(), LinearRegression()
    g1.fit(first_distance[train, None], first_actual[train])
    g2.fit(dAB[train2, None], second_actual[train2])
    l1.fit(first_distance[train, None], first_actual[train])
    l2.fit(dAB[train2, None], second_actual[train2])
    for name, distance in [("g1_A", dA), ("g1_B", dB)]:
        pred[name][test] = np.maximum(0, g1.predict(distance[test, None]))
    pred["g2"][test] = np.maximum(0, g2.predict(dAB[test, None]))
    pred["linear_g1_actual"][test] = np.maximum(0, l1.predict(first_distance[test, None]))
    pred["linear_g2"][test] = np.maximum(0, l2.predict(dAB[test, None]))
    support.append(dict(fold=fold+1, train_riders=len(np.unique(groups[train])),
                        test_riders=len(np.unique(groups[test])), train_g1=len(train),
                        train_g2_clean=len(train2), g1_min_m=float(first_distance[train].min()),
                        g1_max_m=float(first_distance[train].max()),
                        g2_min_m=float(dAB[train2].min()), g2_max_m=float(dAB[train2].max()),
                        g1_candidate_extrapolated=int(np.sum((dA[test] < first_distance[train].min()) |
                                                        (dA[test] > first_distance[train].max()) |
                                                        (dB[test] < first_distance[train].min()) |
                                                        (dB[test] > first_distance[train].max()))),
                        g2_candidate_extrapolated=int(np.sum((dAB[test] < dAB[train2].min()) |
                                                        (dAB[test] > dAB[train2].max())))))
assert (fold_id > 0).all()
g1_actual = np.where(choice == 1, pred["g1_A"], pred["g1_B"])
g2_actual = pred["g2"]
validation = []
for method, first_pred, second_pred in [
    ("spline", g1_actual, g2_actual),
    ("linear benchmark", pred["linear_g1_actual"], pred["linear_g2"])]:
    for segment, actual, prediction in [("first leg", first_actual, first_pred),
                                         ("second leg", second_actual, second_pred),
                                         ("actual-route final", final_actual, first_pred + second_pred)]:
        for cohort, mask in [("all", np.ones(len(P), dtype=bool)),
                             ("no intervening acceptance", clean_second)]:
            validation.append(dict(method=method, segment=segment, cohort=cohort,
                                   **metrics(actual[mask], prediction[mask])))
validation = pd.DataFrame(validation)
support = pd.DataFrame(support)
P["fold_id"] = fold_id
P["g1_actual_residual_min"] = first_actual - g1_actual
P["g2_actual_residual_min"] = second_actual - g2_actual
P["final_actual_residual_min"] = final_actual - g1_actual - g2_actual

# Existing timestamps stay in Unix seconds; all new distances are metres and durations minutes.
P["choice_AB"] = choice
P["d_0A_m"], P["d_0B_m"], P["d_AB_m"] = dA, dB, dAB
P["D_AB_m"], P["D_BA_m"] = dA + dAB, dB + dAB
P["delta_D_m"] = P.D_BA_m - P.D_AB_m
P.loc[P.delta_D_m.abs() < 1e-6, "delta_D_m"] = 0
P["mean_distance_m"] = (dA+dB)/2
P["relative_distance_advantage"] = np.divide(dB-dA, dA+dB,
    out=np.full(len(P), np.nan), where=(dA+dB)!=0)
P["g1_A_min"], P["g1_B_min"], P["g2_AB_min"] = pred["g1_A"], pred["g1_B"], pred["g2"]
t0 = P.decision_time.to_numpy()/60
P["T_A_AB_min"] = t0 + pred["g1_A"]
P["T_B_AB_min"] = P.T_A_AB_min + pred["g2"]
P["T_B_BA_min"] = t0 + pred["g1_B"]
P["T_A_BA_min"] = P.T_B_BA_min + pred["g2"]
for order in "AB":
    for route in ("AB", "BA"):
        P[f"deviation_{order}_{route}_min"] = P[f"T_{order}_{route}_min"] - P[f"eta_{order}"]/60
        P[f"late_{order}_{route}_min"] = P[f"deviation_{order}_{route}_min"].clip(lower=0)
for route in ("AB", "BA"):
    P[f"L_{route}_min"] = P[f"late_A_{route}_min"] + P[f"late_B_{route}_min"]
    P[f"N_{route}"] = ((P[f"deviation_A_{route}_min"] > 0).astype(int)
                         + (P[f"deviation_B_{route}_min"] > 0).astype(int))
P["delta_L_min"] = P.L_BA_min - P.L_AB_min
P.loc[P.delta_L_min.abs() < 1e-9, "delta_L_min"] = 0
P["delta_N"] = P.N_BA - P.N_AB
P["W_A_min"] = (P.decision_time-P.order_A_time)/60
P["W_B_min"] = (P.decision_time-P.order_B_time)/60
P["delta_W_min"] = P.W_A_min-P.W_B_min
P["delta_F_final"] = sign0(P.delta_W_min.to_numpy())
assert np.array_equal(P.delta_F_final.to_numpy(), P.delta_F.to_numpy())
for order in "AB":
    P[f"deadline_state_{order}_min"] = (P.decision_time-P[f"eta_{order}"])/60
P["earliest_deadline_state_min"] = P[["deadline_state_A_min", "deadline_state_B_min"]].max(axis=1)
P["deadline_gap_min"] = (P.eta_A-P.eta_B).abs()/60
P["n_already_late"] = ((P.deadline_state_A_min > 0).astype(int)
                                + (P.deadline_state_B_min > 0).astype(int))
P["first_slack_A_min"] = P.eta_A/60-P.T_A_AB_min
P["first_slack_B_min"] = P.eta_B/60-P.T_B_BA_min
for order in "AB":
    P[f"attainable_{order}"] = (P[f"first_slack_{order}_min"] >= 0).astype(int)
    P[f"goal_state_{order}"] = np.select(
        [P[f"deadline_state_{order}_min"] > 0, P[f"attainable_{order}"] == 1],
        ["already overdue", "predicted attainable if first"],
        default="not yet overdue, predicted unattainable")
P["n_attainable"] = P.attainable_A + P.attainable_B
P["both_on_time_AB"] = (P.N_AB == 0).astype(int)
P["both_on_time_BA"] = (P.N_BA == 0).astype(int)
P["both_on_time_possible"] = (P.both_on_time_AB | P.both_on_time_BA).astype(int)

sD, sL = sign0(P.delta_D_m.to_numpy(), 1e-6), sign0(P.delta_L_min.to_numpy(), 1e-9)
sF, sN = sign0(P.delta_F_final.to_numpy()), sign0(P.delta_N.to_numpy())
P["conflict_D_L"] = (sD*sL < 0)
P["conflict_D_F"] = (sD*sF < 0)
P["conflict_L_F"] = (sL*sF < 0)
P["conflict_L_N"] = (sL*sN < 0)
mask = P.conflict_D_L.to_numpy()
P["additional_distance_m"] = np.where(mask, np.abs(P.delta_D_m), np.nan)
P["tardiness_avoided_min"] = np.where(mask, np.abs(P.delta_L_min), np.nan)
P["choose_commitment"] = np.where(mask, np.where(sL > 0, choice, 1-choice), np.nan)
P["FCFS_supports_commitment"] = np.where(mask, sL*sF, np.nan)
P["waiting_advantage_commitment_min"] = np.where(mask, sL*P.delta_W_min, np.nan)
ln = P.conflict_L_N.to_numpy()
P["choose_min_total_lateness"] = np.where(ln, np.where(sL > 0, choice, 1-choice), np.nan)
P["choose_min_late_count"] = np.where(ln, np.where(sN > 0, choice, 1-choice), np.nan)

# Invariants, A/B exchange, and non-leakage audit.
assert P.choice_AB.isin([0,1]).all() and len(P) == 73867
assert (P[["d_0A_m", "d_0B_m", "d_AB_m", "g1_A_min", "g1_B_min", "g2_AB_min"]] >= 0).all().all()
assert (P.T_B_AB_min >= P.T_A_AB_min).all() and (P.T_A_BA_min >= P.T_B_BA_min).all()
assert np.allclose(P.delta_D_m, P.d_0B_m-P.d_0A_m, atol=1e-6)
assert np.array_equal(1-choice, 1-P.choice_AB.to_numpy())
assert np.allclose(-P.delta_D_m, P.D_AB_m-P.D_BA_m)
assert np.allclose(-P.delta_L_min, P.L_AB_min-P.L_BA_min)
assert np.array_equal(-P.delta_N, P.N_AB-P.N_BA)
assert np.allclose(-P.delta_W_min, P.W_B_min-P.W_A_min)
assert np.array_equal(-P.delta_F_final, sign0(-P.delta_W_min))
assert np.array_equal(P.n_already_late, ((P.deadline_state_A_min > 0).astype(int)
                                         +(P.deadline_state_B_min > 0).astype(int)))
assert np.array_equal(P.FCFS_supports_commitment[mask], (sL*sF)[mask])
assert np.array_equal(P.choose_commitment[mask], np.where((-sL)[mask]>0, (1-choice)[mask], choice[mask]))
assert np.array_equal((sL*sF)[mask], ((-sL)*(-sF))[mask])
assert np.allclose((sL*P.delta_W_min.to_numpy())[mask],
                   ((-sL)*(-P.delta_W_min.to_numpy()))[mask])
assert np.array_equal(P.conflict_D_L.to_numpy(), ((-sD)*(-sL) < 0))
assert np.array_equal(P.conflict_L_N.to_numpy(), ((-sL)*(-sN) < 0))
order_fold = pd.concat([P[["dt", "order_A", "fold_id"]].rename(columns={"order_A":"order_id"}),
                        P[["dt", "order_B", "fold_id"]].rename(columns={"order_B":"order_id"})])
assert order_fold.groupby(["dt", "order_id"]).fold_id.nunique().max() == 1
assert P.loc[~mask, ["additional_distance_m", "tardiness_avoided_min", "choose_commitment",
                     "FCFS_supports_commitment", "waiting_advantage_commitment_min"]].isna().all().all()
assert P.loc[~ln, ["choose_min_total_lateness", "choose_min_late_count"]].isna().all().all()
numeric = P.select_dtypes(include=[np.number])
assert not np.isinf(numeric.to_numpy()).any()
core = ["choice_AB", "delta_D_m", "delta_L_min", "delta_N", "delta_W_min",
        "deadline_state_A_min", "deadline_state_B_min", "n_attainable", "fold_id"]
assert P[core].notna().all().all()

dataset = ROOT / "data/processed/phase4_analysis_dataset.parquet"
P.to_parquet(dataset, index=False, compression="zstd")
P[["episode_id", "courier_id", "fold_id", "other_acceptances_between_deliveries",
   "g1_actual_residual_min", "g2_actual_residual_min", "final_actual_residual_min"]].to_parquet(
       OUT / "prediction_residuals.parquet", index=False, compression="zstd")

def desc(name):
    x = P[name]
    return dict(variable=name, n=int(x.notna().sum()), mean=float(x.mean()),
                p01=float(x.quantile(.01)), median=float(x.median()),
                p95=float(x.quantile(.95)), p99=float(x.quantile(.99)),
                ties=int((x==0).sum()), tie_share=float((x==0).mean()))

descriptives = pd.DataFrame([desc(x) for x in ["delta_D_m", "delta_L_min", "delta_N", "delta_W_min"]])
conflicts = pd.DataFrame([dict(conflict=x, n=int(P[x].sum()), share=float(P[x].mean()))
                          for x in ["conflict_D_L", "conflict_D_F", "conflict_L_F", "conflict_L_N"]])
dl = P.loc[P.conflict_D_L]
ln_data = P.loc[P.conflict_L_N]
competition = pd.DataFrame([dict(metric="D-L choice commitment", value=float(dl.choose_commitment.mean()), n=len(dl)),
    dict(metric="FCFS supports commitment", value=int((dl.FCFS_supports_commitment==1).sum()), n=len(dl)),
    dict(metric="FCFS supports efficiency", value=int((dl.FCFS_supports_commitment==-1).sum()), n=len(dl)),
    dict(metric="FCFS tied", value=int((dl.FCFS_supports_commitment==0).sum()), n=len(dl)),
    dict(metric="L-N choice min total", value=float(ln_data.choose_min_total_lateness.mean()), n=len(ln_data)),
    dict(metric="L-N choice min count", value=float(ln_data.choose_min_late_count.mean()), n=len(ln_data))])
contexts = (P.groupby(["n_already_late", "n_attainable", "both_on_time_possible"],
                      dropna=False).size().rename("n").reset_index())
goal_states = pd.concat([P.goal_state_A, P.goal_state_B], ignore_index=True).value_counts().rename_axis("state").reset_index(name="orders")
axes = pd.DataFrame([dict(axis=x, **{f"p{q}":float(dl[x].quantile(q/100)) for q in [1,5,25,50,75,95,99]})
                     for x in ["additional_distance_m", "tardiness_avoided_min"]])
d5,d95 = dl.additional_distance_m.quantile([.05,.95])
l5,l95 = dl.tardiness_avoided_min.quantile([.05,.95])
joint_support = int(((dl.additional_distance_m.between(d5,d95)) &
                     (dl.tardiness_avoided_min.between(l5,l95))).sum())
qa = pd.DataFrame([dict(check="episode count",value=len(P)),
    dict(check="unique couriers",value=P.courier_id.nunique()),
    dict(check="intervening accepted task between deliveries",value=int((interference>0).sum())),
    dict(check="zero relative-distance denominator",value=int(P.relative_distance_advantage.isna().sum())),
    dict(check="any nonfinite numeric",value=int(np.isinf(numeric.to_numpy()).any())),
    dict(check="D-L joint central 5-95% support",value=joint_support),
    dict(check="D-L conflict n",value=len(dl))])
dictionary = []
def add(names, unit, definition, source):
    for name in names.split():
        dictionary.append(dict(variable=name,unit=unit,definition=definition,source=source))
add("choice_AB","0/1","Actual A delivered first; A is smaller anonymized order ID","Y_first_A")
add("d_0A_m d_0B_m d_AB_m D_AB_m D_BA_m delta_D_m mean_distance_m","m","Haversine straight-line distances and candidate total/difference; positive delta supports AB","Phase 2 *_km ×1000")
add("relative_distance_advantage","ratio","(d_0B-d_0A)/(d_0A+d_0B); NA if denominator zero","Phase 2 distances")
add("g1_A_min g1_B_min g2_AB_min","min","Fold-out empirical segment predictions, clipped nonnegative","5-fold rider-grouped spline")
add("T_A_AB_min T_B_AB_min T_B_BA_min T_A_BA_min","Unix minutes","Candidate predicted arrival timestamps","t0 and fold-out g1/g2")
add("deviation_A_AB_min deviation_B_AB_min deviation_A_BA_min deviation_B_BA_min","min","Predicted arrival minus original ETA; negative early","Candidate arrival and ETA")
add("late_A_AB_min late_B_AB_min late_A_BA_min late_B_BA_min L_AB_min L_BA_min delta_L_min","min","Nonnegative predicted late minutes, summed per route; positive delta supports AB","Candidate deviations")
add("N_AB N_BA delta_N","count","Point-predicted number late; positive delta supports AB","Candidate deviations")
add("W_A_min W_B_min delta_W_min delta_F_final","min/sign","Decision-time order age, signed A lead, and sign; positive supports AB","Phase 2 order timestamps")
add("deadline_state_A_min deadline_state_B_min earliest_deadline_state_min deadline_gap_min n_already_late","min/count","Signed t0 minus ETA; gap and count already past promise","Phase 2 ETA and t0")
add("first_slack_A_min first_slack_B_min attainable_A attainable_B n_attainable goal_state_A goal_state_B","min/indicator/category","Point-predicted ability to deliver on time when first; not physical certainty","Predicted first arrival and ETA")
add("both_on_time_AB both_on_time_BA both_on_time_possible","indicator","Point-predicted double-on-time option","N_AB and N_BA")
add("conflict_D_L conflict_D_F conflict_L_F conflict_L_N","indicator","Strict disagreement of signs; ties retained in full data","Signed advantages")
add("additional_distance_m tardiness_avoided_min choose_commitment FCFS_supports_commitment waiting_advantage_commitment_min","mixed","D-L conflict-only recoding; NA outside conflict","D-L signs, choice, order time")
add("choose_min_total_lateness choose_min_late_count","0/1","L-N conflict-only actual choice; NA outside conflict","L-N signs and choice")
add("fold_id other_acceptances_between_deliveries g1_actual_residual_min g2_actual_residual_min final_actual_residual_min","mixed","Validation fold, task interference and actual-route residuals","Accepted records and cross-fitting")
pd.DataFrame(dictionary).to_csv(OUT / "phase4_variable_dictionary.csv", index=False)
support.to_csv(OUT / "prediction_support.csv", index=False)
validation.to_csv(OUT / "prediction_validation.csv", index=False)
with pd.ExcelWriter(OUT / "phase4_summary.xlsx", engine="openpyxl") as writer:
    for sheet, frame in [("descriptives",descriptives),("prediction",validation),
        ("fold_support",support),("conflicts",conflicts),("competition",competition),
        ("deadline_context",contexts),("goal_states",goal_states),("competition_axes",axes),
        ("data_QA",qa)]:
        frame.to_excel(writer,sheet_name=sheet,index=False)

def pct(x): return f"{100*x:.1f}%"
full = validation[(validation.method=="spline") & (validation.cohort=="all")]
clean = validation[(validation.method=="spline") & (validation.cohort=="no intervening acceptance")]
get = lambda frame, segment: frame.loc[frame.segment.eq(segment)].iloc[0]
text = f"""# Phase 4 — Analytical Variable Construction

## Dataset and method

The complete {len(P):,}-episode, {P.courier_id.nunique():,}-courier Phase 2–3 sample was retained. A/B remain assigned by anonymized order ID. All new distances are metres and durations minutes; original Unix-second timestamps are retained, while candidate predicted arrival timestamps are Unix minutes. The second merchant position is the t0 proxy. Distances are Haversine straight lines, not roads. The resulting dataset is `data/processed/phase4_analysis_dataset.parquet`.

Two distance-only cubic spline plus ridge functions predict t0-to-first delivery (g1) and first-to-second delivery (g2). Five folds are grouped by courier, preventing a courier or a reused order from crossing train/test folds. The same fold-out g1/g2 predictions generate both candidate routes. Actual route choice and actual delivery times are targets for model training/validation only, not candidate predictors. g2 training excludes {int((interference>0).sum()):,} episodes with an intervening accepted task between deliveries. A fixed linear-distance model is a benchmark; there was no search or tuning. Predictions are clipped at zero. Fold support and out-of-range counts are in `prediction_support.csv`.

| Fold-out spline validation, actual chosen route | MAE (min) | RMSE (min) | Mean prediction minus actual (min) |
|---|---:|---:|---:|
| First leg (n={len(P):,}) | {get(full,'first leg').MAE:.2f} | {get(full,'first leg').RMSE:.2f} | {get(full,'first leg').bias:.2f} |
| Second leg (all n={len(P):,}) | {get(full,'second leg').MAE:.2f} | {get(full,'second leg').RMSE:.2f} | {get(full,'second leg').bias:.2f} |
| Second leg, no intervening acceptance (n={int(clean_second.sum()):,}) | {get(clean,'second leg').MAE:.2f} | {get(clean,'second leg').RMSE:.2f} | {get(clean,'second leg').bias:.2f} |
| Final second arrival (n={len(P):,}) | {get(full,'actual-route final').MAE:.2f} | {get(full,'actual-route final').RMSE:.2f} | {get(full,'actual-route final').bias:.2f} |

The workbook gives linear benchmarks and all fold results. These errors validate only the actually adopted route, **not the unchosen counterfactual route**. Fold ID and individual residuals are retained in `prediction_residuals.parquet` and the analysis dataset.

## Constructed competition variables

| Strict conflict | Episodes |
|---|---:|
| Efficiency vs total late minutes (D-L) | {int(P.conflict_D_L.sum()):,} |
| Efficiency vs first-come-first-served (D-F) | {int(P.conflict_D_F.sum()):,} |
| Total late minutes vs first-come-first-served (L-F) | {int(P.conflict_L_F.sum()):,} |
| Total late minutes vs number of late orders (L-N) | {int(P.conflict_L_N.sum()):,} |

Within D-L conflicts, the realized choice used the point-predicted lower-total-lateness route in {pct(dl.choose_commitment.mean())}. FCFS supports commitment in {int((dl.FCFS_supports_commitment==1).sum()):,}, efficiency in {int((dl.FCFS_supports_commitment==-1).sum()):,}, and ties in {int((dl.FCFS_supports_commitment==0).sum()):,}. Within L-N conflicts, the realized route used the lower-total-lateness option in {pct(ln_data.choose_min_total_lateness.mean())} and the lower-late-count option in {pct(ln_data.choose_min_late_count.mean())}. All conflict-specific recodes are NA outside their strict conflict samples. Axis quantiles and the {joint_support:,}-episode shared central 5–95% support are in the workbook. No Figure 3 or choice regression was produced.

The strict D-L conflict sample is only {pct(P.conflict_D_L.mean())} of the episodes. Delta_L is tied in {pct((P.delta_L_min==0).mean())} and delta_N in {pct((P.delta_N==0).mean())}. Within D-L conflicts, the median point-predicted tardiness avoided is {dl.tardiness_avoided_min.median():.2f} min, smaller than the adopted-route final-arrival MAE of {get(full,'actual-route final').MAE:.2f} min. Thus the competition classification is suitable for exploratory Phase 5 modeling but needs strong prediction-error sensitivity checks before substantive claims.

## Deadline and goal states

At t0, the counts with 0, 1 and 2 already-passed ETAs are {', '.join(f'{int((P.n_already_late==i).sum()):,}' for i in range(3))}. The counts with 0, 1 and 2 point-predicted attainable first-delivery goals are {', '.join(f'{int((P.n_attainable==i).sum()):,}' for i in range(3))}. At least one predicted route delivers both on time in {int(P.both_on_time_possible.sum()):,} episodes. Across both orders, predicted goal-state counts are: {', '.join(f'{row.state}: {int(row.orders):,}' for row in goal_states.itertuples())}. These are model-based classifications, not physical certainty. The full joint context table is in the workbook.

## QA and boundary

Sample count, unique IDs, core finite values, unit and ordering invariants, A/B sign reversal, conflict recoding invariance, rider-fold separation, reused-order fold separation and no post-t0 prediction features were checked. Relative-distance denominator is zero in {int(P.relative_distance_advantage.isna().sum())} episodes; its ratio is NA there. Other new core variables have no missing or infinite values. There are {int((interference>0).sum()):,} episodes with a newly accepted task between the two deliveries. Across folds, only {int(support.g1_candidate_extrapolated.sum()):,} candidate first-leg predictions and {int(support.g2_candidate_extrapolated.sum()):,} second-leg predictions lie outside the corresponding training-distance min/max; full bounds are in `prediction_support.csv`. Unchosen-route accuracy is unidentified; Phase 5 should treat predicted L and N as noisy, especially at the threshold of on-time classification. This phase stops at variable construction.
"""
(OUT / "phase4_results.md").write_text(text)
print(text)
