#!/usr/bin/env bash
# Detect GPU type and print result to stdout.
# Usage: source scripts/detect-gpu.sh
#   Sets: GPU_TYPE (nvidia|amd|metal|cpu)
#         GPU_NAME (human-readable GPU name or "None")

set -euo pipefail

detect_gpu() {
    # NVIDIA check
    if command -v nvidia-smi &>/dev/null; then
        GPU_NAME=$(nvidia-smi --query-gpu=name --format=csv,noheader 2>/dev/null | head -1 | xargs)
        if [[ -n "$GPU_NAME" ]]; then
            GPU_TYPE="nvidia"
            return
        fi
    fi

    # AMD/ROCm check
    if command -v rocm-smi &>/dev/null; then
        GPU_NAME=$(rocm-smi --showproductname 2>/dev/null | grep "Card Series" | head -1 | awk -F': ' '{print $2}' | xargs)
        if [[ -n "$GPU_NAME" ]]; then
            GPU_TYPE="amd"
            return
        fi
    fi

    # Apple Silicon check (macOS only)
    if [[ "$(uname -s)" == "Darwin" ]]; then
        local chip
        chip=$(sysctl -n machdep.cpu.brand_string 2>/dev/null || true)
        if [[ "$chip" == *"Apple"* ]]; then
            GPU_NAME="$chip (Metal)"
            GPU_TYPE="metal"
            return
        fi
    fi

    # No GPU found
    GPU_TYPE="cpu"
    GPU_NAME="None (CPU-only mode)"
}

detect_gpu
echo "GPU_TYPE=$GPU_TYPE"
echo "GPU_NAME=$GPU_NAME"
