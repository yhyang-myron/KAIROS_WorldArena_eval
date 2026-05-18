#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 1 ]; then
  echo "Usage: bash scripts/check_kairos_eval.sh TASK_ID [RUN_ROOT]" >&2
  exit 2
fi

TASK_ID="$1"
RUN_ROOT="${2:-}"
VOLC_CLI="${VOLC_CLI:-/root/.volc/bin/volc}"

export PATH="$(dirname "${VOLC_CLI}"):${PATH}"

echo "== Volc task =="
"${VOLC_CLI}" ml_task get --id "${TASK_ID}" --output json || true

echo
echo "== Instances =="
"${VOLC_CLI}" ml_task instance list --id "${TASK_ID}" --output json || true

echo
echo "== Recent worker-0 progress/errors =="
"${VOLC_CLI}" ml_task logs --task "${TASK_ID}" --instance worker-0 --lines 300 2>/dev/null \
  | egrep -i "KAIROS|progress:|mp4s|Epoch|aggregate|comparison|Traceback|RuntimeError|CUDA out of memory|OutOfMemory|Aborted|Killed|FileNotFoundError|ModuleNotFoundError|No space left" \
  | tail -120 || true

if [ -n "${RUN_ROOT}" ]; then
  echo
  echo "== Output files =="
  echo "run_root=${RUN_ROOT}"
  echo "videos=$(find "${RUN_ROOT}/videos" -maxdepth 1 -name '*.mp4' 2>/dev/null | wc -l | tr -d ' ')"
  find "${RUN_ROOT}/aggregate" -maxdepth 1 -type f 2>/dev/null | sort || true
fi

