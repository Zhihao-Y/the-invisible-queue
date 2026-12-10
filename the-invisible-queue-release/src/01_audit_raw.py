"""Phase 1: read-only checks of the four official CSV files."""
from pathlib import Path
import json
import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
FILES = {
    "waybills": "all_waybill_info_meituan_0322.csv",
    "waves": "courier_wave_info_meituan.csv",
    "dispatch_riders": "dispatch_rider_meituan.csv",
    "dispatch_orders": "dispatch_waybill_meituan.csv",
}


def main():
    tables = {name: pd.read_csv(ROOT / filename) for name, filename in FILES.items()}
    report = {}
    for name, table in tables.items():
        report[name] = {
            "file": FILES[name], "rows": len(table), "columns": list(table.columns),
            "null_by_column": {k: int(v) for k, v in table.isna().sum().items()},
            "dates": sorted(int(x) for x in table.dt.unique()),
        }
    w = tables["waybills"]
    a = w.loc[w.is_courier_grabbed.eq(1)]
    r = w.loc[w.is_courier_grabbed.eq(0)]
    report["waybills"]["checks"] = {
        "orders": int(w.order_id.nunique()),
        "couriers": int(w.courier_id.nunique()),
        "accepted": len(a), "rejected": len(r),
        "duplicate_waybill_id": int(w.waybill_id.duplicated().sum()),
        "orders_without_one_accepted_record": int((a.groupby("order_id").size() != 1).sum()),
        "accepted_zero_arrive_time": int(a.arrive_time.eq(0).sum()),
        "rejected_zero_grab_coordinates": int((r.grab_lng.eq(0) & r.grab_lat.eq(0)).sum()),
        "order_after_push": int((a.platform_order_time > a.order_push_time).sum()),
        "push_after_dispatch": int((a.order_push_time > a.dispatch_time).sum()),
        "dispatch_after_grab": int((a.dispatch_time > a.grab_time).sum()),
        "grab_after_fetch": int((a.grab_time > a.fetch_time).sum()),
        "fetch_after_arrive": int((a.fetch_time > a.arrive_time).sum()),
        "eta_before_order": int((a.estimate_arrived_time < a.platform_order_time).sum()),
    }
    for key, cols in {
        "waves": ["dt", "courier_id", "wave_id"],
        "dispatch_riders": ["dt", "dispatch_time", "courier_id"],
        "dispatch_orders": ["dt", "dispatch_time", "order_id"],
    }.items():
        report[key]["duplicate_key"] = int(tables[key].duplicated(cols).sum())
    report["waves"]["inverted_wave_time"] = int((tables["waves"].wave_start_time > tables["waves"].wave_end_time).sum())
    out = ROOT / "outputs" / "diagnostics"
    out.mkdir(parents=True, exist_ok=True)
    (out / "phase1_quality.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({k: {"rows": v["rows"], "null_cells": sum(v["null_by_column"].values())} for k, v in report.items()}, ensure_ascii=False))


if __name__ == "__main__":
    main()
