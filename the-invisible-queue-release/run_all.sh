#!/bin/sh
set -eu
cd "$(dirname "$0")"
PYTHON_BIN="${PYTHON_BIN:-python3}"
for f in all_waybill_info_meituan_0322.csv courier_wave_info_meituan.csv dispatch_rider_meituan.csv dispatch_waybill_meituan.csv; do
  if [ ! -f "$f" ]; then echo "Missing official input: $f" >&2; exit 1; fi
done
mkdir -p outputs/diagnostics
"$PYTHON_BIN" src/01_audit_raw.py
"$PYTHON_BIN" src/02_build_pairs.py
"$PYTHON_BIN" src/03_spotcheck.py
"$PYTHON_BIN" -m unittest discover -s tests -p 'test_phase2.py' -v
Rscript src/05_phase3_revision_analysis.R
Rscript src/08_phase3_final_analysis.R
Rscript tests/test_phase3_revision.R
"$PYTHON_BIN" src/phase4_build_dataset.py
PYTHON_BIN="$PYTHON_BIN" sh src/phase5_run.sh
Rscript src/10_figures_v4.R
echo "Reproduction complete: outputs/figures/figure01–03.{png,pdf} and outputs/phase5/table01_joint_choice_models.csv"

