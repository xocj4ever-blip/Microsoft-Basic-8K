#!/bin/bash
# Train MobileViT (TensorFlow) on the DocIntel dataset and export DocIntelClassifier.mlmodel.
# Run directly, or through the "TrainModel" target in Xcode.
#
#   Training/train_and_export.sh [dataset_dir] [extra train.py args...]
#
# Env overrides: DOCINTEL_DATASET, DOCINTEL_VARIANT (xxs|xs|s), DOCINTEL_EPOCHS, PYTHON
set -euo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"   # Xcode build phases get a minimal PATH

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$HERE")"
DATASET="${1:-${DOCINTEL_DATASET:-$ROOT/Dataset}}"
[ $# -gt 0 ] && shift
VARIANT="${DOCINTEL_VARIANT:-xxs}"
EPOCHS="${DOCINTEL_EPOCHS:-60}"
RUN_DIR="$ROOT/Models/run-$VARIANT"
OUT="$ROOT/Models/DocIntelClassifier.mlmodel"

if [ ! -f "$DATASET/manifest.jsonl" ]; then
  echo "error: no dataset at $DATASET (build it in the app's Build Dataset tab, or set DOCINTEL_DATASET)" >&2
  exit 1
fi

if [ -z "${PYTHON:-}" ]; then
  for candidate in python3.11 python3.10 python3; do
    if command -v "$candidate" >/dev/null 2>&1; then PYTHON="$candidate"; break; fi
  done
fi
"$PYTHON" -c 'import sys; assert (3,10) <= sys.version_info[:2] <= (3,11), "need Python 3.10/3.11 for TensorFlow 2.15"' \
  || { echo "error: install Python 3.11 (e.g. brew install python@3.11) or set PYTHON" >&2; exit 1; }

VENV="$HERE/.venv"
if [ ! -x "$VENV/bin/python" ]; then
  "$PYTHON" -m venv "$VENV"
fi
"$VENV/bin/python" -m pip install --quiet --upgrade pip
"$VENV/bin/python" -m pip install --quiet -r "$HERE/requirements.txt"

cd "$HERE"
"$VENV/bin/python" train.py --data "$DATASET" --out "$RUN_DIR" --variant "$VARIANT" --epochs "$EPOCHS" ${@+"$@"}
"$VENV/bin/python" export_coreml.py --run "$RUN_DIR" --out "$OUT" --data "$DATASET"

echo "Exported $OUT"
echo "Load it in the app (Analyze > Load .mlmodel…) or drag it into the DocIntel folder in Xcode to bundle it."
