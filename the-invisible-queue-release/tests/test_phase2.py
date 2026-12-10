"""Small deterministic tests of episode rules and variable signs."""
import importlib.util
import unittest
from collections import defaultdict
from pathlib import Path

import pandas as pd

SCRIPT = Path(__file__).resolve().parents[1] / "src" / "02_build_pairs.py"
SPEC = importlib.util.spec_from_file_location("build_pairs", SCRIPT)
MOD = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MOD)


def row(order_id, grab, fetch, arrive, eta, order_time, lng):
    return dict(dt=20221017, courier_id=7, order_id=order_id,
                grab_time=grab, fetch_time=fetch, arrive_time=arrive,
                estimate_arrived_time=eta, platform_order_time=order_time,
                sender_lng=174500000, sender_lat=45000000,
                recipient_lng=lng, recipient_lat=45001000,
                da_id=1, is_prebook=0)


class EpisodeTests(unittest.TestCase):
    def base(self):
        return [row(20, 10, 20, 100, 90, 5, 174510000),
                row(10, 15, 30, 80, 75, 3, 174505000)]

    def test_two_orders_one_episode_and_fixed_labels(self):
        out = MOD.build_group(pd.DataFrame(self.base()), defaultdict(int))
        self.assertEqual(len(out), 1)
        p = MOD.add_variables(pd.DataFrame(out))
        self.assertEqual((p.order_A.iloc[0], p.order_B.iloc[0]), (10, 20))
        self.assertEqual(p.Y_first_A.iloc[0], 1)
        self.assertEqual(p.delta_F.iloc[0], 1)
        self.assertGreater(p.delta_D_km.iloc[0], 0)
        self.assertEqual(p.actual_late_count_0.iloc[0], 2)

    def test_four_active_orders_give_zero_pairs(self):
        extra = [row(30, 17, 40, 120, 90, 4, 174520000),
                 row(40, 18, 50, 130, 90, 4, 174530000)]
        self.assertEqual(len(MOD.build_group(pd.DataFrame(self.base()+extra), defaultdict(int))), 0)

    def test_new_acceptance_before_first_delivery_excludes_episode(self):
        extra = [row(30, 40, 60, 140, 100, 4, 174520000)]
        self.assertEqual(len(MOD.build_group(pd.DataFrame(self.base()+extra), defaultdict(int))), 0)

    def test_delivery_tie_and_pickup_tie_exclude_episode(self):
        x = self.base()
        x[0]["arrive_time"] = 80
        self.assertEqual(len(MOD.build_group(pd.DataFrame(x), defaultdict(int))), 0)
        x = self.base()
        x[0]["fetch_time"] = 30
        self.assertEqual(len(MOD.build_group(pd.DataFrame(x), defaultdict(int))), 0)

    def test_equal_order_time_fcfs_zero(self):
        x = self.base()
        x[0]["platform_order_time"] = 3
        p = MOD.add_variables(pd.DataFrame(MOD.build_group(pd.DataFrame(x), defaultdict(int))))
        self.assertEqual(p.delta_F.iloc[0], 0)

    def test_swapping_labels_reverses_signs_and_outcome(self):
        p = MOD.add_variables(pd.DataFrame(MOD.build_group(pd.DataFrame(self.base()), defaultdict(int))))
        self.assertEqual(p.Y_first_A.iloc[0], 1)
        self.assertAlmostEqual(p.delta_D_km.iloc[0], p.d_start_B_km.iloc[0]-p.d_start_A_km.iloc[0])
        self.assertEqual(p.delta_F.iloc[0], 1)
        # If the labels were reversed, B would be the first-delivered order.
        self.assertEqual(1-p.Y_first_A.iloc[0], 0)
        self.assertAlmostEqual(-p.delta_D_km.iloc[0], p.d_start_A_km.iloc[0]-p.d_start_B_km.iloc[0])


if __name__ == "__main__":
    unittest.main()
