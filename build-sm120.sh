#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
: "${CUDA_HOME:?Set CUDA_HOME to the CUDA toolkit root}"
native=$("${MUSE_PYTHON:-.venv/bin/python}" -c 'import pathlib, muse_inference; print(pathlib.Path(muse_inference.__file__).resolve().parent / "_native")')
for op in sort index; do
  "$CUDA_HOME/bin/nvcc" -std=c++17 -arch=sm_120 -DC10_USING_CUSTOM_GENERATED_MACROS \
    -I. -Iexecutorch/runtime/core/portable_type/c10 -I"$CUDA_HOME/include/cccl" \
    -I"$CUDA_HOME/cuda_cccl/include" -cudart static -L"$CUDA_HOME/lib" \
    -DCUDA_AVAILABLE=1 -DEXPORT_AOTI_FUNCTIONS -Xcompiler=-fPIC --shared \
    "executorch/backends/cuda/runtime/shims/$op.cu" -L"$native" \
    -laoti_cuda_shims -lextension_cuda -Xlinker=-rpath -Xlinker="$native" -o "$op.so"
done
