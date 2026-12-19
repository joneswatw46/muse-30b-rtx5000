# Muse Glimmer 1.5 30B on RTX PRO 5000

A Linux inference recipe for the 72 GB Blackwell card (SM120). The default
`pair` profile serves two concurrent requests with NVFP4 weights, BF16 KV
across all 52 layers, DFlash-2 with 15 draft tokens and two prefix cache
entries. It checkpoints the prompt at the end of every turn.

## Measured performance on one RTX PRO 5000 72 GB

[![Single profile, cold coding medians by turn. Prefill 2,849 and 4,350 tokens/s, decode 192.54 and 210.95 tokens/s, TTFT 100.02 and 126.03 ms.](performance.svg)](BENCHMARKS.md#cold-two-turn-coding-comparison)

[![Single-stream repetitive-text retrieval from 32K to nearly 1M. Prefill fell from about 6,300 to 1,230 tokens/s and time to first token rose from about 5 to 853 seconds. Only 32K passed.](context-scaling.svg)](BENCHMARKS.md#long-context-retrieval)

The second chart uses long prompts at concurrency one with DFlash enabled.
Each budget includes 1,024 output positions. The largest input was 1,047,536
tokens. The separate full-window `million` profile below disables DFlash.
See [individual measurements](requests.csv) under `bfprobe`, `bfmid` and `bflong`.

| Workload | Observed result |
| --- | --- |
| Pair, one two-turn coding task at a time, high | 14.04 s median including grading, 204.43 / 205.45 tokens/s median decode by turn |
| Pair, two simultaneous MySQL tasks per round | 6/6 submitted, 5/6 perfect, 80.04% of prompt tokens cached, 36,044 MiB peak |
| Single, BF16 KV, cold coding runs | 54.47 s without DFlash vs 17.93 s with 15 draft tokens (medians) |
| Million, varied order records, 1,047,552 input tokens | 856.64–856.65 s to first token, 44,678 MiB peak, 2/2 exact retrievals |

Repetitive filler failed both million-token trials. See the
[benchmark tables and methodology](BENCHMARKS.md) for cache conditions,
sample sizes, unsuccessful runs and per-request data.

## Start with prepared artifacts

Run from the repository root on an idle GPU. For a fresh setup, follow the
build and export steps below first. No weights or binaries are included.

```bash
./serve-muse.sh
# In another terminal
curl -fsS http://127.0.0.1:18819/v1/models
curl -fsS http://127.0.0.1:18819/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"model":"glimmer_1_5","messages":[{"role":"user","content":"What is 7 times 8?"}],"temperature":1.0,"top_p":0.95,"top_k":64,"reasoning_effort":"high","max_tokens":4096}'
```

Check the loaded PTE in the startup log and the reported context length.
The server binds to loopback without authentication. Stop with Ctrl+C.
The launcher checks all GPUs visible to nvidia-smi for compute processes
and exits if the query fails or any PID is present. It does not reserve a GPU.

| Argument | Context tokens | Concurrency | KV | Draft tokens | Prefix entries |
| --- | ---: | ---: | --- | ---: | ---: |
| pair (default) | 131072 | 2 | BF16 | 15 | 2 |
| single | 32768 | 1 | BF16 | 15 | 0 |
| six | 131072 | 6 | mixed | 15 | 0 |
| million | 1048576 | 1 | BF16 | off | 0 |

For example, run `./serve-muse.sh million` for the full window. DFlash
would reserve 16 positions. Budget for both template and output tokens.
Set `MUSE_PYTHON`, `BF16_DIR` or `MIXED_DIR` to override the runtime
interpreter, `exports/bfkv` or `safe-nvfp4`. Relative paths resolve from
the repository root. Each model directory must contain a matching
`model.pte` and `aoti_cuda_blob.ptd`. Use a checkout path without spaces
or colons because the Linux loader splits LD_PRELOAD on both.

## Runtime and SM120 support

Reference environment: Ubuntu 26.04, NVIDIA driver 595.71.05, Python
3.12.13, [Muse Inference](https://github.com/meta-models/muse-inference)
0.1.0rc6 and CUDA 13.2. Use a CUDA-compatible host compiler, CUDA headers
including CCCL, static CUDA runtime and Git. Set CUDA_HOME to the toolkit
root and put its bin directory on PATH.

```bash
python3.12 -m venv .venv
.venv/bin/python -m pip install muse-inference==0.1.0rc6
git clone https://github.com/pytorch/executorch.git executorch
git -C executorch checkout --detach 3c0b0e2a0cee5d5915c3f3c3ab3261b74d01d574
git -C executorch submodule update --init --recursive
./build-sm120.sh
```

The tested prebuilt sort kernel lacked a usable SM120 image. The build
compiles sort.cu and index.cu against the matching runtime libraries.
Only DFlash launches preload the resulting sort.so and index.so. Rebuild
after moving the runtime or changing versions. The original build allowed
an unsupported host compiler. This script expects a supported compiler.
Skip the shim build for million alone.

## Export the BF16 cache model once

Use a separate Python 3.12 export environment with the ExecuTorch source
above available from the repository root. Install the exporter dependencies
for that checkout. Reference versions were torch 2.15.0, torchao
0.19.0.dev20261129 (nightly), helion[cute] 1.6.4 and flatc 24.3.25 on
PATH. The exporter must support --draft-modelopt and --helion-attention.
These versions describe the tested environment, not a dependency lock.

Obtain access under the upstream model terms and install the Hugging Face
CLI in the export environment. With that environment active, run:

```bash
hf download meta-models/Muse-Glimmer-1.5-30B-NVFP4 --revision 10be8b0abc62ea899ac715f7d9ad29517b203604 --local-dir assets/target
hf download meta-models/Muse-Glimmer-1.5-30B-NVFP4-assistant --revision 29586efd3008f8df8f0c6fd573ec283e3cd85e43 --local-dir assets/draft
./export.sh
```

The script converts the target to TorchAO, then exports the target and
assistant together to exports/bfkv. BF16 describes the KV cache. The
weights stay NVFP4 and MXFP8 applies to prefill attention projections.
This runtime did not support FP8 KV. Verify the exported KV manifest
before comparing results.

## Optional six-way profile

Only this profile uses the prebuilt mixed-KV release. On the reference
system embedded ELF objects requested an executable stack. The helper
checks the exact PTE digest and 15 expected GNU stack flags, then clears
the execute bit in a new copy. Keep the original blob available because
the copy links to it. Allow enough host memory for the full PTE and
disk space for a second copy.

```bash
hf download meta-models/Muse-Glimmer-1.5-30B-ExecuTorch --revision e290bb1556dce9ffc4d90b19ee819ea3b5ad89f9 --include 'cuda-nvfp4-text/*' --local-dir assets/mixed
python3 prepare-six.py assets/mixed/cuda-nvfp4-text
./serve-muse.sh six
```

## What the reference runs established

- Pair completed six coding tasks across three paired runs. Five achieved
  full marks. Six-way passed short tasks but timed out on all six longer
  tasks at 30 minutes. Cache policy, concurrency and export settings
  differed, so these results cannot isolate a single cause.
- Million retrieved three codes from varied order records in both trials
  (high and xhigh, 1,047,552 input tokens plus 1,024 output positions).
  Repetitive filler failed both full-window trials and was unreliable
  even at 128K. Context capacity does not guarantee recall.
- These observations come from an earlier prepared GPU environment.
  The portable scripts have had local argument checks only. A clean CUDA
  rebuild, GPU inference with these wrappers and sustained load remain
  unverified.
