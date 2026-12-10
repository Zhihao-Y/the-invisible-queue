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
Rscript src/09_phase3_final_figures.R
Rscript tests/test_phase3_revision.R
Rscript src/07_phase3_qa.R
"$PYTHON_BIN" src/phase4_build_dataset.py
PYTHON_BIN="$PYTHON_BIN" sh src/phase5_run.sh
echo "Reproduction complete: outputs/phase3_revision and outputs/phase5"

