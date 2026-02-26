#!/bin/bash
# Ollama Local Setup - Pull models after containers are running

set -e

echo "=== Ollama Local Setup ==="
echo ""

# Wait for Ollama to be ready
echo "Waiting for Ollama to be ready..."
until curl -s http://localhost:11434/api/tags > /dev/null 2>&1; do
  sleep 2
done
echo "Ollama is ready!"
echo ""

# Pull recommended models for agents (fits well in 12GB VRAM)
echo "Pulling models... this may take a while on first run."
echo ""

echo "[1/2] Pulling qwen2.5:14b (best balance of capability + VRAM for agents)..."
docker exec ollama ollama pull qwen2.5:14b

echo "[2/2] Pulling qwen2.5-coder:7b (fast coding model)..."
docker exec ollama ollama pull qwen2.5-coder:7b

echo ""
echo "=== Setup Complete ==="
echo ""
echo "Open WebUI:  http://localhost:3000"
echo "Ollama API:  http://localhost:11434"
echo ""
echo "You can pull additional models with:"
echo "  docker exec ollama ollama pull <model-name>"
echo ""
echo "Recommended models for your 12GB RTX 3080 Ti:"
echo "  - llama3.1:8b        (general purpose, fast)"
echo "  - qwen2.5:14b        (strong reasoning, great for agents)"
echo "  - qwen2.5-coder:7b   (coding tasks)"
echo "  - deepseek-r1:14b    (reasoning/chain-of-thought)"
echo "  - mistral:7b         (fast general purpose)"
