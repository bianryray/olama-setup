#!/usr/bin/env bash
# Ollama GPU Setup - One-command installer
# Detects OS/GPU, installs Docker + GPU toolkit, deploys Ollama + Open WebUI.
#
# Usage:
#   ./install.sh                     # Auto-detect everything
#   ./install.sh --cpu-only          # Force CPU mode
#   ./install.sh --models "m1,m2"    # Override default models
#   ./install.sh --port 11434        # Override Ollama port

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# --- Defaults ---
FORCE_CPU=false
CUSTOM_MODELS=""
CUSTOM_PORT=""
CUSTOM_WEBUI_PORT=""

# --- Parse arguments ---
while [[ $# -gt 0 ]]; do
    case "$1" in
        --cpu-only)    FORCE_CPU=true; shift ;;
        --models)      CUSTOM_MODELS="$2"; shift 2 ;;
        --port)        CUSTOM_PORT="$2"; shift 2 ;;
        --webui-port)  CUSTOM_WEBUI_PORT="$2"; shift 2 ;;
        -h|--help)
            echo "Usage: ./install.sh [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  --cpu-only          Force CPU-only mode (no GPU)"
            echo "  --models \"m1,m2\"    Comma-separated models to pull"
            echo "  --port PORT         Ollama API port (default: 11434)"
            echo "  --webui-port PORT   Open WebUI port (default: 3000)"
            echo "  -h, --help          Show this help"
            exit 0
            ;;
        *) echo "Unknown option: $1"; exit 1 ;;
    esac
done

echo "============================================"
echo "  Ollama GPU Setup - Automated Installer"
echo "============================================"
echo ""

# --- Step 1: Detect OS ---
OS="$(uname -s)"
IS_WSL=false
if grep -qi microsoft /proc/version 2>/dev/null; then
    IS_WSL=true
fi

case "$OS" in
    Linux)
        if $IS_WSL; then
            echo "[OS] Windows (WSL2)"
        else
            echo "[OS] Linux"
        fi
        ;;
    Darwin) echo "[OS] macOS" ;;
    *)
        echo "ERROR: Unsupported OS ($OS)."
        echo "On Windows, run install.ps1 from PowerShell instead."
        exit 1
        ;;
esac
echo ""

# --- Step 2: Detect GPU ---
GPU_TYPE="cpu"
GPU_NAME="None"

if $FORCE_CPU; then
    echo "[GPU] Forced CPU-only mode."
else
    echo "[GPU] Detecting GPU..."
    eval "$(bash "$SCRIPT_DIR/scripts/detect-gpu.sh")"
    echo "[GPU] Detected: $GPU_TYPE ($GPU_NAME)"
fi
echo ""

# --- Step 3: Install Docker ---
echo "[Docker] Checking Docker installation..."
bash "$SCRIPT_DIR/scripts/install-docker.sh"
echo ""

# --- Step 4: Install GPU runtime ---
if [[ "$GPU_TYPE" == "nvidia" ]]; then
    echo "[NVIDIA] Checking GPU runtime..."
    bash "$SCRIPT_DIR/scripts/install-nvidia.sh" "$GPU_TYPE"
    echo ""
fi

# --- Step 5: Generate .env ---
echo "[Config] Generating .env..."
cat > "$SCRIPT_DIR/.env" <<EOF
GPU_TYPE=$GPU_TYPE
OLLAMA_PORT=${CUSTOM_PORT:-11434}
WEBUI_PORT=${CUSTOM_WEBUI_PORT:-3000}
WEBUI_AUTH=true
MODELS=${CUSTOM_MODELS:-qwen2.5:14b,qwen2.5-coder:7b}
EOF
echo "[Config] .env created."
echo ""

# --- Step 6: Start services ---
echo "[Docker] Starting Ollama + Open WebUI..."
COMPOSE_CMD="docker compose -f $SCRIPT_DIR/docker-compose.yml"

if [[ "$GPU_TYPE" == "cpu" ]]; then
    COMPOSE_CMD="$COMPOSE_CMD -f $SCRIPT_DIR/docker-compose.cpu.yml"
fi

$COMPOSE_CMD up -d
echo ""

# --- Step 7: Pull models ---
bash "$SCRIPT_DIR/setup.sh"

# --- Step 8: Summary ---
OLLAMA_PORT="${CUSTOM_PORT:-11434}"
WEBUI_PORT="${CUSTOM_WEBUI_PORT:-3000}"

echo ""
echo "============================================"
echo "  Setup Complete!"
echo "============================================"
echo ""
echo "  Ollama API:  http://localhost:$OLLAMA_PORT"
echo "  Open WebUI:  http://localhost:$WEBUI_PORT"
echo "  GPU:         $GPU_NAME ($GPU_TYPE)"
echo ""
echo "  --- Agent Integration ---"
echo ""
echo "  curl (generate):"
echo "    curl http://localhost:$OLLAMA_PORT/api/generate -d '{"
echo "      \"model\": \"qwen2.5:14b\","
echo "      \"prompt\": \"Hello\""
echo "    }'"
echo ""
echo "  OpenAI-compatible endpoint:"
echo "    base_url: http://localhost:$OLLAMA_PORT/v1"
echo "    Any OpenAI SDK client works by changing the base URL."
echo ""
echo "  Pull more models:"
echo "    docker exec ollama ollama pull <model-name>"
echo "============================================"
