# Table 1 | Joint choice models

All models use 73,867 two-order episodes and 4,620 couriers. Positive advantage values favour A-first. Rider-clustered 95% CIs; no intercept.

| Measure | M1 | M2 | M3 | M4 |
|---|---:|---:|---:|---:|
| Distance advantage, +100 m (logit coefficient) | 0.296 [0.287, 0.304] | — | — | — |
| Total lateness advantage, +1 min (logit coefficient) | 0.343 [0.326, 0.360] | — | — | — |
| Earlier order identity (logit coefficient) | 0.227 [0.205, 0.250] | — | — | — |
| Waiting gap, +10 min (logit coefficient) | -0.011 [-0.016, -0.005] | — | — | — |
| Equivalent additional distance per 1 min, M1 (m) | 115.9 [109.8, 122.1] | — | — | — |
| Representative commitment probability | 58.5% [57.5, 59.5] | 70.9% [69.2, 72.5] | 71.9% [70.2, 73.5] | 66.3% [64.3, 68.3] |
| Episodes | 73,867 | 73,867 | 73,867 | 73,867 |
| Couriers | 4,620 | 4,620 | 4,620 | 4,620 |
| Parameters | 4 | 10 | 14 | 15 |
| Log likelihood | -30,130.5 | -28,844.1 | -28,783.6 | -28,701.6 |
| AIC | 60,269.1 | 57,708.1 | 57,595.2 | 57,433.3 |
| BIC | 60,305.9 | 57,800.2 | 57,724.1 | 57,571.4 |
| Courier-fold log loss | 0.4081 | 0.3907 | 0.3900 | 0.3889 |
| Courier-fold Brier | 0.1283 | 0.1241 | 0.1241 | 0.1238 |

*M2 adds odd spline hinges. M3 adds continuous deadline interactions. M4 adds the expected late-order count advantage. Full basis coefficients and clustered SEs are in `model_coefficients_full.csv`. The representative row fixes distance cost at 225 m, lateness avoided at 2.3 min, FCFS in favour of commitment with a 7 min order-age gap, earlier deadline state at −11.9 min, and delta_N at 0.*
