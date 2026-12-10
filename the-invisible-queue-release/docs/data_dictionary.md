# Data dictionary: official source fields and Phase 2 variables

Source: Wang et al. (2025), *Meituan Operational-Level On-Demand Food Delivery Data*, section 3 and Appendix A, in the existing official PDF. All times are Unix seconds. `dt` is YYYYMMDD. Coordinates are shifted integers scaled by 1,000,000. `V1` is an export index and not in the official dictionary.

## `all_waybill_info_meituan_0322.csv`

| Field | Official meaning |
|---|---|
| `dt` | Order date |
| `order_id`, `waybill_id` | Unique order and dispatch-attempt identifiers |
| `courier_id`, `poi_id`, `da_id` | Courier, merchant and business-district identifiers |
| `is_courier_grabbed` | Courier accepted the dispatched waybill (1/0) |
| `is_weekend`, `is_prebook` | Weekend and prebooked flags |
| `platform_order_time` | Customer placed order |
| `order_push_time` | Order entered dispatch system |
| `dispatch_time` | Waybill dispatched to courier |
| `grab_time` | Courier accepted; zero when rejected |
| `fetch_time` | Meal picked up; zero when rejected |
| `arrive_time` | Delivered to customer; zero when rejected |
| `estimate_arrived_time` | Platform's promised arrival time, ETA |
| `estimate_meal_prepare_time` | Predicted meal-ready time |
| `sender_lng`, `sender_lat` | Shifted merchant longitude and latitude |
| `recipient_lng`, `recipient_lat` | Shifted customer longitude and latitude |
| `grab_lng`, `grab_lat` | Shifted courier location when accepting; zero when rejected |

## Other source tables

`courier_wave_info_meituan.csv`: `dt`, `courier_id`, `wave_id`, `wave_start_time` (first acceptance), `wave_end_time` (last delivery), `order_ids` (set of accepted orders). A wave runs from idle to idle.

`dispatch_waybill_meituan.csv`: `dt`, `dispatch_time` (snapshot/check time), `order_id` (awaiting assignment).

`dispatch_rider_meituan.csv`: `dt`, `dispatch_time` (snapshot/check time), `courier_id`, `rider_lng`, `rider_lat` (candidate rider position), `courier_waybills` (on-hand orders). Snapshot coordinates are not continuous pickup-time GPS.

## Phase 2 output fields

`episode_id` is a local row key. `order_A/B` are ascending IDs. `decision_time` is later pickup. `start_lng/lat` are the second merchant's shifted coordinates divided by 1e6. `Y_first_A` is actual first delivery. `d_start_A/B_km`, `d_AB_km`, `D_AB_km`, `D_BA_km`, `delta_D_km` use spherical straight-line distances. `F_AB`, `F_BA`, `delta_F` represent earlier-order compliance. `slack_A/B_min` and `delta_slack_min` are decision-time ETA margins. `wait_A/B_min` is elapsed time since order creation. `actual_late_A/B_min`, flags ending `_0` or `_8`, and `actual_late_count_0/8` describe realized final outcomes. `actual_late_first_0` and `actual_late_second_0` identify which delivered position was late. No `delta_L` exists yet.

## Ambiguities and limits

- No road-network mileage, continuous GPS or exact position at the second pickup is supplied.
- ETA is one order-level timestamp; the source does not provide a time-varying revised ETA series.
- The official eight-minute buffer concerns courier lateness penalties; it is distinct from the original customer promise.
- `courier_waybills` is described as on-hand order IDs although its label says waybills; confirm ID alignment before using snapshots in a later phase.
- Zero-valued identifiers are not automatically missing; zero-valued event times on rejected waybills are structural missingness.
