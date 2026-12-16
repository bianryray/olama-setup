#!/usr/bin/env bash
# Pull models into Ollama after containers are running.
# Reads MODELS and OLLAMA_PORT from .env (comma-separated models) or uses defaults.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$SCRIPT_DIR/.env"

# Read one key from .env without executing the file (values may contain spaces).
env_get() {
    [[ -f "$ENV_FILE" ]] || return 0
    grep "^$1=" "$ENV_FILE" | tail -1 | cut -d= -f2- | sed -e 's/^"//' -e 's/"$//' || true
}

MODELS="$(env_get MODELS)"
MODELS="${MODELS:-qwen3:14b,qwen2.5-coder:7b}"
OLLAMA_PORT="$(env_get OLLAMA_PORT)"
OLLAMA_PORT="${OLLAMA_PORT:-11434}"
WEBUI_PORT="$(env_get WEBUI_PORT)"
WEBUI_PORT="${WEBUI_PORT:-3000}"

echo "=== Ollama Model Setup ==="
echo ""

# Wait for Ollama to be ready (up to 3 minutes)
echo "Waiting for Ollama to be ready..."
for _ in $(seq 1 90); do
    if docker exec ollama ollama list >/dev/null 2>&1; then
        READY=true
        break
    fi
    sleep 2
done
if [[ "${READY:-false}" != true ]]; then
    echo "ERROR: Ollama did not become ready within 3 minutes."
    echo "Check the logs with: docker logs ollama"
    exit 1
fi
echo "Ollama is ready!"
echo ""

# Parse and pull models
IFS=',' read -ra MODEL_LIST <<< "$MODELS"
TOTAL=${#MODEL_LIST[@]}
COUNT=0
FAILED=()

for model in "${MODEL_LIST[@]}"; do
    model=$(echo "$model" | xargs)  # trim whitespace
    [[ -z "$model" ]] && continue
    COUNT=$((COUNT + 1))
    echo "[$COUNT/$TOTAL] Pulling $model..."
    if ! docker exec ollama ollama pull "$model"; then
        echo "WARNING: failed to pull $model"
        FAILED+=("$model")
    fi
    echo ""
done

if [[ ${#FAILED[@]} -gt 0 ]]; then
    echo "=== Pulled $((COUNT - ${#FAILED[@]}))/$COUNT models. Failed: ${FAILED[*]} ==="
    echo "Check the model names at https://ollama.com/library and re-run the installer."
    exit 1
fi

echo "=== All $COUNT models pulled ==="
echo ""
echo "Open WebUI:  http://localhost:$WEBUI_PORT"
echo "Ollama API:  http://localhost:$OLLAMA_PORT"
echo ""
echo "Pull additional models with:"
echo "  docker exec ollama ollama pull <model-name>"
