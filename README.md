# the-invisible-queue
Exploring the hidden rules of delivery priority at the intersection of behavioral science, political economy, and operations research.
# The Invisible Queue

This research studies which of two already picked-up food orders a courier delivers first, how observed delivery order relates to distance, promised arrival time and order seniority, and how final delay is distributed across the two customers. The evidence concerns the realized platform–courier system. It does not identify an individual courier's motive or the platform's objective function.

## Data and access

Source: [Meituan–INFORMS TSL Research Challenge](https://github.com/meituan/Meituan-INFORMS-TSL-Research-Challenge/), eight days in October 2022 in an anonymized Chinese city. The official repository requests noncommercial use, attribution and no redistribution. Source files currently live at the repository root; `data/raw/` contains local symlinks to them. Neither originals nor symlinks are committed. Scripts read the existing root CSVs by filename.

## Status

Phases 1–2 audit the source and build a strict two-order episode table. Phase 3 reports direct-variable descriptives and choice models, deadline context and waiting seniority. No travel-time prediction or counterfactual lateness has been produced.

## Reproduce Phases 1–3

Place the four official CSVs at repository root with their original filenames. Use Python 3.12 with `requirements.txt` (or the bundled Codex Python runtime). Run:

```bash
python src/01_audit_raw.py
python src/02_build_pairs.py
python -m unittest discover -s tests -v
Rscript src/04_phase3_descriptives.R
```

Read `outputs/diagnostics/phase1_quality.json`, `phase2_sample_flow.csv`, `phase2_summary.json` and `phase3_report.md`. The order-level table is `data/processed/two_order_episodes.csv.gz` and must stay local. Phase 3 uses R packages `data.table`, `ggplot2`, `ragg`, `sandwich`, `lmtest`, `writexl`. Its reader-facing tables are in `outputs/tables/phase3_summary.xlsx`. See `docs/data_dictionary.md` and `docs/methodology.md` for definitions.

## Project map

`docs/` contains the proposal-facing study design, field dictionary, analysis plan and decision log. `src/` contains numbered stages. `tests/` contains synthetic checks. `outputs/` contains aggregate diagnostics and future tables, figures and models. `paper/` is reserved for the manuscript and bibliography. Existing official PDFs and the author's draft remain where they were found.

## Findings

Phase 2 independently reproduced 73,867 episodes and 4,620 couriers. Phase 3 direct observations show 79.2% nearest-first, 71.9% earlier-ETA-first and 54.8% earlier-order-first among episodes without each respective tie. See the Phase 3 report for denominators, conflict comparisons, models and interpretation limits. Final-lateness counts are descriptive outcomes, not decision-time predictors.
