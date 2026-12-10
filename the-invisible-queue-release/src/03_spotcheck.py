"""Independent raw-event checks on 10 deterministic Phase 2 episodes."""
from pathlib import Path
import json
import pandas as pd

ROOT = Path(__file__).resolve().parents[1]


def main():
    pairs = pd.read_csv(ROOT / "data/processed/two_order_episodes.csv.gz")
    source = pd.read_csv(ROOT / "all_waybill_info_meituan_0322.csv")
    source = source.loc[source.is_courier_grabbed.eq(1)]
    sample = pairs.sample(n=10, random_state=4000)
    issues = []
    for _, p in sample.iterrows():
        t = int(p.decision_time)
        g = source.loc[source.courier_id.eq(p.courier_id) & source["dt"].eq(p["dt"])]
        active = g.loc[g.grab_time.le(t) & g.arrive_time.gt(t)]
        picked = active.loc[active.fetch_time.le(t)]
        expected = {int(p.order_A), int(p.order_B)}
        valid = len(active) == 2 and len(picked) == 2 and set(picked.order_id) == expected
        valid &= (picked.fetch_time == t).sum() == 1
        valid &= not ((g.grab_time > t) & (g.grab_time < min(p.arrive_A, p.arrive_B))).any()
        valid &= int(p.Y_first_A) == int(p.arrive_A < p.arrive_B)
        if not valid:
            issues.append(int(p.episode_id))
    result = {"random_seed": 4000, "episodes_checked": 10, "failed": len(issues), "status": "pass" if not issues else "fail"}
    (ROOT / "outputs/diagnostics/phase2_spotcheck_summary.json").write_text(json.dumps(result, indent=2)+"\n", encoding="utf-8")
    if issues:
        raise AssertionError(f"Failed episode IDs: {issues}")
    print(result)


if __name__ == "__main__":
    main()
