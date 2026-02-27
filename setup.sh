#!/usr/bin/env bash
# Pull models into Ollama after containers are running.
# Reads MODELS from .env (comma-separated) or uses defaults.

set -euo pipefail

# Load .env if present
if [[ -f .env ]]; then
    # shellcheck disable=SC1091
    source .env
fi

MODELS="${MODELS:-qwen2.5:14b,qwen2.5-coder:7b}"

echo "=== Ollama Model Setup ==="
echo ""

# Wait for Ollama to be ready
echo "Waiting for Ollama to be ready..."
until curl -sf http://localhost:${OLLAMA_PORT:-11434}/api/tags > /dev/null 2>&1; do
    sleep 2
done
echo "Ollama is ready!"
echo ""

# Parse and pull models
IFS=',' read -ra MODEL_LIST <<< "$MODELS"
TOTAL=${#MODEL_LIST[@]}
COUNT=0

for model in "${MODEL_LIST[@]}"; do
    model=$(echo "$model" | xargs)  # trim whitespace
    COUNT=$((COUNT + 1))
    echo "[$COUNT/$TOTAL] Pulling $model..."
    docker exec ollama ollama pull "$model"
    echo ""
done

echo "=== All $TOTAL models pulled ==="
echo ""
echo "Open WebUI:  http://localhost:${WEBUI_PORT:-3000}"
echo "Ollama API:  http://localhost:${OLLAMA_PORT:-11434}"
echo ""
echo "Pull additional models with:"
echo "  docker exec ollama ollama pull <model-name>"
