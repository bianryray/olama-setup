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

# --- Step 5: Write .env (keeps existing settings) ---
ENV_FILE="$SCRIPT_DIR/.env"
echo "[Config] Updating .env..."
touch "$ENV_FILE"
chmod 600 "$ENV_FILE" 2>/dev/null || true

# Set KEY=VALUE, replacing any existing line for KEY.
env_set() {
    local key="$1" value="$2" tmp
    tmp="$(mktemp)"
    grep -v "^${key}=" "$ENV_FILE" > "$tmp" || true
    printf '%s=%s\n' "$key" "$value" >> "$tmp"
    cat "$tmp" > "$ENV_FILE"
    rm -f "$tmp"
}
# Add KEY=VALUE only if KEY is not already in .env.
env_default() {
    grep -q "^$1=" "$ENV_FILE" || printf '%s=%s\n' "$1" "$2" >> "$ENV_FILE"
}

# Docker cannot reach the Apple GPU, so Metal machines run the CPU stack.
case "$GPU_TYPE" in
    nvidia) COMPOSE_FILES="docker-compose.yml,docker-compose.nvidia.yml" ;;
    amd)    COMPOSE_FILES="docker-compose.yml,docker-compose.amd.yml" ;;
    *)      COMPOSE_FILES="docker-compose.yml" ;;
esac

# Hardware facts are refreshed on every run; everything else is only defaulted.
env_set GPU_TYPE "$GPU_TYPE"
env_set COMPOSE_PATH_SEPARATOR ","
env_set COMPOSE_FILE "$COMPOSE_FILES"
[[ -n "$CUSTOM_PORT" ]]       && env_set OLLAMA_PORT "$CUSTOM_PORT"
[[ -n "$CUSTOM_WEBUI_PORT" ]] && env_set WEBUI_PORT "$CUSTOM_WEBUI_PORT"
[[ -n "$CUSTOM_MODELS" ]]     && env_set MODELS "$CUSTOM_MODELS"

env_default OLLAMA_PORT 11434
env_default WEBUI_PORT 3000
env_default OLLAMA_BIND 0.0.0.0
env_default WEBUI_BIND 0.0.0.0
env_default MODELS "qwen3:14b,qwen2.5-coder:7b"
env_default OLLAMA_VERSION 0.40.22
env_default OPEN_WEBUI_VERSION v0.14.0
env_default OLLAMA_KEEP_ALIVE 30m
env_default OLLAMA_NUM_PARALLEL ""
env_default OLLAMA_MAX_LOADED_MODELS ""
env_default WEBUI_AUTH true
env_default WEBUI_NAME "\"Local AI\""
env_default ENABLE_SIGNUP true
env_default DEFAULT_USER_ROLE pending
if ! grep -q "^WEBUI_SECRET_KEY=." "$ENV_FILE"; then
    env_set WEBUI_SECRET_KEY "$(head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n')"
    echo "[Config] Generated WEBUI_SECRET_KEY."
fi
echo "[Config] .env ready ($ENV_FILE)."
echo ""

# --- Step 6: Start services ---
echo "[Docker] Starting Ollama + Open WebUI..."
cd "$SCRIPT_DIR"
docker compose up -d --remove-orphans
echo ""

# --- Step 7: Pull models ---
bash "$SCRIPT_DIR/setup.sh"

# --- Step 8: Summary ---
OLLAMA_PORT="$(grep '^OLLAMA_PORT=' "$ENV_FILE" | cut -d= -f2)"
WEBUI_PORT="$(grep '^WEBUI_PORT=' "$ENV_FILE" | cut -d= -f2)"
FIRST_MODEL="$(grep '^MODELS=' "$ENV_FILE" | cut -d= -f2 | cut -d, -f1)"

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
echo "      \"model\": \"$FIRST_MODEL\","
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
