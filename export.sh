#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
export PYTHONPATH="$PWD${PYTHONPATH:+:$PYTHONPATH}"
export TORCHINDUCTOR_COMPILE_THREADS=4 OMP_NUM_THREADS=6
python -m executorch.examples.models.muse_glimmer.loaders.convert_hf_checkpoint \
  --checkpoint-dir assets/target --output-dir assets/converted
python -u -m executorch.examples.models.muse_glimmer.export.export_dflash \
  --backend cuda \
  --target-torchao assets/converted \
  --draft-modelopt assets/draft \
  --activation-dtype bfloat16 \
  --use-offgraph-kv-cache \
  --kv-layout sequence \
  --kv-cache-dtype bf16 \
  --nvfp4-attn-act mxfp8_prefill \
  --max-seq-len 1048576 \
  --max-step-tokens 4096 \
  --forward-sizes 1,2,4,8,16 \
  --max-draft-owners 4 \
  --max-kv-seqs 6 \
  --helion-attention \
  --output-dir exports/bfkv
