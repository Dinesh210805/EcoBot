#!/usr/bin/env bash
# Fails when a generated file differs from what its generator writes.
#
# - Contract: runs every generator in the AGENTS.md "Generated files" table,
#   then exits 1 if any output path has changed or new files; 0 otherwise.
# - Writes: the generated files themselves (a clean tree stays clean).
# - Why it compares against git: regeneration overwrites an unstaged
#   hand-edit, so what it catches is a staged or committed one, which is
#   what CI sees.
# - Change together: the AGENTS.md "Generated files" table.
set -euo pipefail
cd "$(dirname "$0")/.."

PYTHON="${PYTHON:-python}"
"$PYTHON" scripts/finetune/emit_dart_safety.py
"$PYTHON" scripts/finetune/emit_dart_contract.py
"$PYTHON" scripts/finetune/build_dataset.py
"$PYTHON" scripts/finetune/make_notebook.py
"$PYTHON" scripts/build_pack.py

OUTPUTS=(
  ecobot_app/lib/core/ai/safety_guard.dart
  ecobot_app/lib/core/ai/prompt_contract.dart
  data/finetuning/v2
  fine_tuning/ecobot_gemma4_unsloth.ipynb
  ecobot_app/assets/pack
)
drift="$(git status --porcelain -- "${OUTPUTS[@]}")"
if [ -n "$drift" ]; then
  echo "Generated files differ from their generators (hand-edit or forgotten regeneration):"
  echo "$drift"
  git --no-pager diff --stat -- "${OUTPUTS[@]}"
  exit 1
fi
echo "Generated files match their generators."
