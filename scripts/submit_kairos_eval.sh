#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Submit a Kairos WorldArena evaluation job.

Usage:
  bash scripts/submit_kairos_eval.sh --ckpt CKPT --name RUN_NAME [--gpus 40]

Required:
  --ckpt PATH       Kairos DiT checkpoint to evaluate.
  --name NAME       Short run name, e.g. kairos31_step2500.

Common options:
  --gpus N          Total GPUs. Default: 40.
  --steps N         Denoising steps. Default: 50.
  --size WxH        Video size. Default: 640x480.
  --dry-run         Write the Volc YAML but do not submit.

Examples:
  bash scripts/submit_kairos_eval.sh \
    --ckpt /path/to/step-2500.safetensors \
    --name kairos31_step2500 \
    --gpus 40

  bash scripts/submit_kairos_eval.sh --ckpt /path/to/model.safetensors --name debug --gpus 8 --dry-run
EOF
}

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ -f "${ROOT_DIR}/.env" ]; then
  # shellcheck disable=SC1091
  source "${ROOT_DIR}/.env"
fi

WORLD_ARENA_STORAGE="${WORLD_ARENA_STORAGE:-/kairos_vepfs_volc/data/yunhanyang/worldarena}"
WORLD_ARENA_REPO="${WORLD_ARENA_REPO:-${WORLD_ARENA_STORAGE}/repos/WorldArena}"
WORLD_ARENA_PY="${WORLD_ARENA_PY:-${WORLD_ARENA_STORAGE}/envs/WorldArena/bin/python}"
KAIROS_PY="${KAIROS_PY:-${WORLD_ARENA_STORAGE}/envs/kairos-sensenova/bin/python}"
KAIROS_REPO="${KAIROS_REPO:-${WORLD_ARENA_STORAGE}/repos/kairos-sensenova}"
KAIROS_MODEL_ROOT="${KAIROS_MODEL_ROOT:-${WORLD_ARENA_STORAGE}/models/kairos-sensenova}"

RUN_OUTPUT_ROOT="${RUN_OUTPUT_ROOT:-${WORLD_ARENA_STORAGE}/outputs/kairos_sensenova}"
JOB_CONFIG_DIR="${JOB_CONFIG_DIR:-${WORLD_ARENA_STORAGE}/outputs/job_configs/kairos_sensenova}"
DASHBOARD_SITE="${DASHBOARD_SITE:-${WORLD_ARENA_STORAGE}/outputs/dashboard/site}"
SUMMARY_JSON="${SUMMARY_JSON:-${WORLD_ARENA_STORAGE}/outputs/metrics/summary_test.json}"
OFFICIAL_JSON="${OFFICIAL_JSON:-${WORLD_ARENA_STORAGE}/outputs/metrics/abot_official_reference.json}"

CONFIG_FILE="${CONFIG_FILE:-${KAIROS_REPO}/kairos/configs/kairos_4b_config.py}"
TEXT_ENCODER_PATH="${TEXT_ENCODER_PATH:-${KAIROS_MODEL_ROOT}/Qwen2.5-VL-7B-Instruct-AWQ}"
VAE_PATH="${VAE_PATH:-${WORLD_ARENA_STORAGE}/models/abot/diffsynth/Wan-AI/Wan2.1-I2V-14B-480P/Wan2.1_VAE.pth}"
PROMPT_REWRITER_PATH="${PROMPT_REWRITER_PATH:-${WORLD_ARENA_STORAGE}/models/video_quality/Qwen3-VL-8B-Instruct}"
VOLC_CLI="${VOLC_CLI:-/root/.volc/bin/volc}"

RESOURCE_QUEUE_ID="${RESOURCE_QUEUE_ID:-q-20260430142621-xqxtp}"
RESOURCE_FAMILY="${RESOURCE_FAMILY:-ml.hpcpni3ln}"
CPU="${CPU:-165}"
MEMORY="${MEMORY:-1785}"
GPUS_PER_WORKER="${GPUS_PER_WORKER:-8}"
IMAGE_URL="${IMAGE_URL:-iag-ad-01-cn-shanghai.cr.volces.com/wordmodel/worldarena_yyh:v0}"
VEPFS_ID="${VEPFS_ID:-vepfs-cnsh65336fad7cd5}"
VEPFS_MOUNT_PATH="${VEPFS_MOUNT_PATH:-/kairos_vepfs_volc/data}"
VEPFS_SUB_PATH="${VEPFS_SUB_PATH:-data}"

CKPT=""
RUN_NAME=""
TOTAL_GPUS=40
NUM_STEPS=50
NUM_FRAMES=81
FPS=16
WIDTH=640
HEIGHT=480
CFG_SCALE=5.0
SEED=0
GATED_DELTA_MODE="fused_recurrent"
DRY_RUN=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --ckpt) CKPT="$2"; shift 2 ;;
    --name) RUN_NAME="$2"; shift 2 ;;
    --gpus) TOTAL_GPUS="$2"; shift 2 ;;
    --steps) NUM_STEPS="$2"; shift 2 ;;
    --frames) NUM_FRAMES="$2"; shift 2 ;;
    --fps) FPS="$2"; shift 2 ;;
    --size)
      WIDTH="${2%x*}"
      HEIGHT="${2#*x}"
      shift 2
      ;;
    --cfg-scale) CFG_SCALE="$2"; shift 2 ;;
    --seed) SEED="$2"; shift 2 ;;
    --gated-delta-mode) GATED_DELTA_MODE="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
  esac
done

if [ -z "${CKPT}" ] || [ -z "${RUN_NAME}" ]; then
  usage >&2
  exit 2
fi
if [ ! -s "${CKPT}" ]; then
  echo "Checkpoint not found or empty: ${CKPT}" >&2
  exit 1
fi
if [ $((TOTAL_GPUS % GPUS_PER_WORKER)) -ne 0 ]; then
  echo "--gpus must be divisible by GPUS_PER_WORKER=${GPUS_PER_WORKER}" >&2
  exit 1
fi

WORKER_REPLICAS=$((TOTAL_GPUS / GPUS_PER_WORKER))
SAFE_NAME="$(echo "${RUN_NAME}" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/_/g; s/^_+|_+$//g')"
MODEL_NAME="${MODEL_NAME:-${SAFE_NAME}_${WIDTH}x${HEIGHT}_${NUM_STEPS}steps}"
RUN_ID="${RUN_ID:-${SAFE_NAME}_${WIDTH}x${HEIGHT}_${NUM_STEPS}steps_official${TOTAL_GPUS}}"

for required in "${WORLD_ARENA_REPO}" "${WORLD_ARENA_PY}" "${KAIROS_PY}" "${KAIROS_REPO}" "${CONFIG_FILE}" "${TEXT_ENCODER_PATH}" "${VAE_PATH}" "${SUMMARY_JSON}"; do
  if [ ! -e "${required}" ]; then
    echo "Missing required path: ${required}" >&2
    exit 1
  fi
done

echo "WorldArena repo: ${WORLD_ARENA_REPO}"
echo "Kairos repo:     ${KAIROS_REPO}"
echo "Checkpoint:      ${CKPT}"
echo "Run id:          ${RUN_ID}"
echo "Model name:      ${MODEL_NAME}"
echo "GPUs:            ${TOTAL_GPUS} (${WORKER_REPLICAS} x ${GPUS_PER_WORKER})"
echo "Output root:     ${RUN_OUTPUT_ROOT}/${RUN_ID}"

cmd=(
  "${WORLD_ARENA_PY}" -m tools.worldarena_local.submit_kairos_sensenova_eval
  --storage-root "${WORLD_ARENA_STORAGE}"
  --repo-root "${WORLD_ARENA_REPO}"
  --env-python "${WORLD_ARENA_PY}"
  --kairos-python "${KAIROS_PY}"
  --run-output-root "${RUN_OUTPUT_ROOT}"
  --dashboard-site "${DASHBOARD_SITE}"
  --official-json "${OFFICIAL_JSON}"
  --job-config-dir "${JOB_CONFIG_DIR}"
  --volc-cli "${VOLC_CLI}"
  --kairos-repo "${KAIROS_REPO}"
  --config-file "${CONFIG_FILE}"
  --dit-checkpoint "${CKPT}"
  --text-encoder-path "${TEXT_ENCODER_PATH}"
  --vae-path "${VAE_PATH}"
  --prompt-rewriter-path "${PROMPT_REWRITER_PATH}"
  --model-name "${MODEL_NAME}"
  --run-id "${RUN_ID}"
  --image-url "${IMAGE_URL}"
  --resource-queue-id "${RESOURCE_QUEUE_ID}"
  --resource-family "${RESOURCE_FAMILY}"
  --cpu "${CPU}"
  --memory "${MEMORY}"
  --gpus-per-worker "${GPUS_PER_WORKER}"
  --worker-replicas "${WORKER_REPLICAS}"
  --expected-videos 1000
  --num-frames "${NUM_FRAMES}"
  --num-inference-steps "${NUM_STEPS}"
  --fps "${FPS}"
  --height "${HEIGHT}"
  --width "${WIDTH}"
  --cfg-scale "${CFG_SCALE}"
  --seed "${SEED}"
  --gated-delta-mode "${GATED_DELTA_MODE}"
  --vepfs-id "${VEPFS_ID}"
  --vepfs-mount-path "${VEPFS_MOUNT_PATH}"
  --vepfs-sub-path "${VEPFS_SUB_PATH}"
)

if [ "${DRY_RUN}" -eq 1 ]; then
  cmd+=(--dry-run)
fi

cd "${WORLD_ARENA_REPO}"
echo
echo "Running submitter..."
"${cmd[@]}"
