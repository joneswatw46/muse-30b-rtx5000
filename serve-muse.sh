#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
mode=${1:-pair}
model=${BF16_DIR:-exports/bfkv}
context=32768
sessions=1
cache=0
args=(--dflash --dflash-n-draft 15)
case "$mode" in
  pair) context=131072; sessions=2; cache=2; args+=(--prefix-checkpoint-prompt-end every) ;;
  single) ;;
  six) model=${MIXED_DIR:-safe-nvfp4}; context=131072; sessions=6 ;;
  million) context=1048576; args=(--no-dflash) ;;
  *) echo "Usage: $0 [pair|single|six|million]" >&2; exit 2 ;;
esac
model=$(realpath "$model")
files=("$model/model.pte" "$model/aoti_cuda_blob.ptd")
if [[ $mode != million ]]; then
  files+=("$PWD/sort.so" "$PWD/index.so")
fi
for f in "${files[@]}"; do
  [[ -s $f && -r $f ]] || { echo "Missing or unreadable: $f" >&2; exit 1; }
done
busy=$(nvidia-smi --query-compute-apps=pid --format=csv,noheader)
[[ -z $busy ]] || { echo "GPU compute processes detected. Aborting." >&2; exit 1; }
export HF_HUB_OFFLINE=1
if [[ $mode != million ]]; then
  export LD_PRELOAD="$PWD/sort.so:$PWD/index.so"
fi
exec "${MUSE_PYTHON:-.venv/bin/python}" -B -c 'from muse_inference.cli import main; raise SystemExit(main())' serve \
  --model "$model/model.pte" --host 127.0.0.1 --port 18819 \
  --context "$context" --concurrency "$sessions" --prefix-cache-entries "$cache" "${args[@]}"
