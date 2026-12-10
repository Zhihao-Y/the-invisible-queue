#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
PYTHON_BIN="${PYTHON_BIN:-python3}"
IN="data/processed/phase4_analysis_dataset.parquet"
OUT="outputs/phase5"
"$PYTHON_BIN" src/phase5_models.py --input "$IN" --out "$OUT"
"$PYTHON_BIN" src/phase5_derived.py --input "$IN" --out "$OUT"
"$PYTHON_BIN" src/phase5_prediction_sensitivity.py --input "$IN" --out "$OUT"
"$PYTHON_BIN" src/phase5_package.py --out "$OUT"
Rscript src/phase5_figure03.R "$OUT"
