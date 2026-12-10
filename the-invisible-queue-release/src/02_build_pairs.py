"""Phase 2: reproduce strict two-order episodes; no regression or time prediction."""
from pathlib import Path
import json
import numpy as np
import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "all_waybill_info_meituan_0322.csv"


def haversine(lon1, lat1, lon2, lat2):
    x1, y1, x2, y2 = map(np.radians, (lon1, lat1, lon2, lat2))
    q = np.sin((y2-y1)/2)**2 + np.cos(y1)*np.cos(y2)*np.sin((x2-x1)/2)**2
    return 6371.0088 * 2 * np.arctan2(np.sqrt(q), np.sqrt(np.maximum(0, 1-q)))


def build_group(g, counts):
    g = g.sort_values(["fetch_time", "arrive_time"], kind="stable")
    rows = []
    for t in g.fetch_time.unique():
        active = g.loc[(g.grab_time <= t) & (g.arrive_time > t)]
        if len(active) != 2:
            continue
        counts["exactly_two_active"] += 1
        picked = active.loc[active.fetch_time <= t]
        if len(picked) != 2:
            continue
        counts["both_picked"] += 1
        if picked.fetch_time.max() != t or (picked.fetch_time == t).sum() != 1:
            continue
        counts["unique_second_pickup"] += 1
        first_arrival = picked.arrive_time.min()
        if ((g.grab_time > t) & (g.grab_time < first_arrival)).any():
            continue
        counts["no_new_accept_before_first_delivery"] += 1
        if picked.arrive_time.nunique() != 2:
            continue
        counts["distinct_delivery_times"] += 1
        late_pick = picked.loc[picked.fetch_time.eq(t)].iloc[0]
        a, b = [r for _, r in picked.sort_values("order_id").iterrows()]
        rows.append({
            "dt": int(a["dt"]), "courier_id": int(a.courier_id), "decision_time": int(t),
            "order_A": int(a.order_id), "order_B": int(b.order_id),
            "wave_start_proxy_order": int(late_pick.order_id),
            "start_lng": late_pick.sender_lng / 1e6, "start_lat": late_pick.sender_lat / 1e6,
            "recipient_A_lng": a.recipient_lng / 1e6, "recipient_A_lat": a.recipient_lat / 1e6,
            "recipient_B_lng": b.recipient_lng / 1e6, "recipient_B_lat": b.recipient_lat / 1e6,
            "order_A_time": int(a.platform_order_time), "order_B_time": int(b.platform_order_time),
            "eta_A": int(a.estimate_arrived_time), "eta_B": int(b.estimate_arrived_time),
            "arrive_A": int(a.arrive_time), "arrive_B": int(b.arrive_time),
            "fetch_A": int(a.fetch_time), "fetch_B": int(b.fetch_time),
            "da_A": int(a.da_id), "da_B": int(b.da_id),
            "prebook_A": int(a.is_prebook), "prebook_B": int(b.is_prebook),
        })
    return rows


def add_variables(p):
    p["Y_first_A"] = (p.arrive_A < p.arrive_B).astype("int8")
    p["d_start_A_km"] = haversine(p.start_lng, p.start_lat, p.recipient_A_lng, p.recipient_A_lat)
    p["d_start_B_km"] = haversine(p.start_lng, p.start_lat, p.recipient_B_lng, p.recipient_B_lat)
    p["d_AB_km"] = haversine(p.recipient_A_lng, p.recipient_A_lat, p.recipient_B_lng, p.recipient_B_lat)
    p["D_AB_km"] = p.d_start_A_km + p.d_AB_km
    p["D_BA_km"] = p.d_start_B_km + p.d_AB_km
    p["delta_D_km"] = p.D_BA_km - p.D_AB_km
    p["F_AB"] = (p.order_A_time < p.order_B_time).astype("int8")
    p["F_BA"] = (p.order_B_time < p.order_A_time).astype("int8")
    p["delta_F"] = p.F_AB - p.F_BA
    p["slack_A_min"] = (p.eta_A - p.decision_time) / 60
    p["slack_B_min"] = (p.eta_B - p.decision_time) / 60
    p["delta_slack_min"] = p.slack_B_min - p.slack_A_min
    p["wait_A_min"] = (p.decision_time - p.order_A_time) / 60
    p["wait_B_min"] = (p.decision_time - p.order_B_time) / 60
    p["actual_late_A_min"] = np.maximum(0, (p.arrive_A - p.eta_A) / 60)
    p["actual_late_B_min"] = np.maximum(0, (p.arrive_B - p.eta_B) / 60)
    p["actual_late_A_0"] = (p.actual_late_A_min > 0).astype("int8")
    p["actual_late_B_0"] = (p.actual_late_B_min > 0).astype("int8")
    p["actual_late_A_8"] = (p.actual_late_A_min > 8).astype("int8")
    p["actual_late_B_8"] = (p.actual_late_B_min > 8).astype("int8")
    p["actual_late_count_0"] = p.actual_late_A_0 + p.actual_late_B_0
    p["actual_late_count_8"] = p.actual_late_A_8 + p.actual_late_B_8
    p["actual_late_first_0"] = np.where(p.Y_first_A.eq(1), p.actual_late_A_0, p.actual_late_B_0)
    p["actual_late_second_0"] = np.where(p.Y_first_A.eq(1), p.actual_late_B_0, p.actual_late_A_0)
    return p


def main():
    w = pd.read_csv(RAW)
    counts = {k: 0 for k in ("exactly_two_active", "both_picked", "unique_second_pickup", "no_new_accept_before_first_delivery", "distinct_delivery_times")}
    accepted = w.loc[w.is_courier_grabbed.eq(1) & w.grab_time.gt(0) & w.fetch_time.gt(0) & w.arrive_time.gt(0)].copy()
    rows = []
    for _, g in accepted.groupby(["courier_id", "dt"], sort=False):
        rows.extend(build_group(g, counts))
    p = pd.DataFrame(rows)
    before_dedup = len(p)
    p = p.drop_duplicates(["courier_id", "dt", "order_A", "order_B"]).reset_index(drop=True)
    p.insert(0, "episode_id", np.arange(1, len(p)+1))
    add_variables(p)
    if not (p.order_A < p.order_B).all() or not (p.arrive_A != p.arrive_B).all():
        raise AssertionError("Episode coding failed")
    if not (p.decision_time < p[["arrive_A", "arrive_B"]].min(axis=1)).all():
        raise AssertionError("Decision after first delivery")
    if p.duplicated(["courier_id", "dt", "order_A", "order_B"]).any():
        raise AssertionError("Duplicate unordered pair")
    out = ROOT / "data" / "processed"
    out.mkdir(parents=True, exist_ok=True)
    p.to_csv(out / "two_order_episodes.csv.gz", index=False, compression="gzip")
    flow = [{"stage": "accepted_with_positive_event_times", "count": len(accepted)}]
    flow += [{"stage": k, "count": v} for k, v in counts.items()]
    flow += [{"stage": "before_deduplication", "count": before_dedup}, {"stage": "final_unique_episodes", "count": len(p)}]
    pd.DataFrame(flow).to_csv(ROOT / "outputs" / "diagnostics" / "phase2_sample_flow.csv", index=False)
    reuse = pd.concat([p.order_A, p.order_B]).value_counts()
    summary = {"episodes": len(p), "couriers": int(p.courier_id.nunique()), "dates": int(p["dt"].nunique()),
               "removed_exact_pairs": before_dedup-len(p), "same_order_time": int(p.order_A_time.eq(p.order_B_time).sum()),
               "orders_in_multiple_episodes": int((reuse > 1).sum()), "max_episodes_per_order": int(reuse.max()),
               "final_late_count_0": {str(k): int(v) for k, v in p.actual_late_count_0.value_counts().sort_index().items()},
               "final_late_count_8": {str(k): int(v) for k, v in p.actual_late_count_8.value_counts().sort_index().items()}}
    (ROOT / "outputs" / "diagnostics" / "phase2_summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2)+"\n", encoding="utf-8")
    # Deterministic spot checks; full order IDs remain local and Git-ignored.
    p.sample(n=min(10, len(p)), random_state=4000).to_csv(ROOT / "outputs" / "diagnostics" / "phase2_spot_checks.csv", index=False)
    print(json.dumps(summary, ensure_ascii=False))


if __name__ == "__main__":
    main()
