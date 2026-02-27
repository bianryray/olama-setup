# Ollama GPU Setup

One-command installer that deploys Ollama + Open WebUI with automatic GPU detection and Docker setup.

## Quick Start

**Linux / macOS / WSL2:**

```bash
git clone https://github.com/yourusername/olama-setup.git
cd olama-setup
./install.sh
```

**Windows (PowerShell as Admin):**

```powershell
git clone https://github.com/yourusername/olama-setup.git
cd olama-setup
.\install.ps1
```

## What Gets Installed

| Component | Purpose |
|-----------|---------|
| Docker | Container runtime (auto-installed if missing) |
| NVIDIA Container Toolkit | GPU passthrough for Docker (NVIDIA only, auto-installed) |
| Ollama | Local LLM inference server |
| Open WebUI | Chat interface at `localhost:3000` |

## Requirements

- **GPU (optional):** NVIDIA, AMD (ROCm), or Apple Silicon (Metal) — falls back to CPU
- **RAM:** 8GB+ recommended (16GB+ for 14B models)
- **Docker:** Auto-installed by the script, or pre-install Docker Desktop on Windows

## Configuration

Copy `.env.example` to `.env` to customize, or let `install.sh` generate it automatically.

| Variable | Default | Description |
|----------|---------|-------------|
| `GPU_TYPE` | `nvidia` | Auto-detected: `nvidia`, `amd`, `metal`, `cpu` |
| `OLLAMA_PORT` | `11434` | Ollama API port |
| `WEBUI_PORT` | `3000` | Open WebUI port |
| `WEBUI_AUTH` | `true` | Enable WebUI authentication |
| `MODELS` | `qwen2.5:14b,qwen2.5-coder:7b` | Comma-separated models to pull |

Add models after setup:

```bash
docker exec ollama ollama pull llama3.1:8b
```

## CLI Options

```
./install.sh [OPTIONS]

  --cpu-only          Force CPU-only mode (no GPU)
  --models "m1,m2"    Comma-separated models to pull
  --port PORT         Ollama API port (default: 11434)
  --webui-port PORT   Open WebUI port (default: 3000)
  -h, --help          Show help
```

## Agent Integration

**curl:**

```bash
curl http://localhost:11434/api/generate -d '{
  "model": "qwen2.5:14b",
  "prompt": "Hello"
}'
```

**Python (requests):**

```python
import requests

response = requests.post("http://localhost:11434/api/generate", json={
    "model": "qwen2.5:14b",
    "prompt": "Hello",
    "stream": False
})
print(response.json()["response"])
```

**OpenAI-compatible endpoint:**

Any OpenAI SDK client works by changing the base URL:

```python
from openai import OpenAI

client = OpenAI(base_url="http://localhost:11434/v1", api_key="unused")
response = client.chat.completions.create(
    model="qwen2.5:14b",
    messages=[{"role": "user", "content": "Hello"}]
)
```

**LangChain:**

```python
from langchain_community.llms import Ollama
llm = Ollama(model="qwen2.5:14b", base_url="http://localhost:11434")
```

**CrewAI:**

```python
from crewai import LLM
llm = LLM(model="ollama/qwen2.5:14b", base_url="http://localhost:11434")
```

## Troubleshooting

**GPU not detected:**
- NVIDIA: Ensure drivers are installed (`nvidia-smi` should work)
- WSL2: Install NVIDIA drivers on the Windows host, not inside WSL
- AMD: Install ROCm (`rocm-smi` should work)

**Docker permission denied:**
- Linux: Run `sudo usermod -aG docker $USER` then log out/in
- WSL2: Ensure Docker Desktop has WSL integration enabled

**WSL2 memory usage:**
- Create `%USERPROFILE%\.wslconfig` with `[wsl2]` and `memory=8GB` to limit

**Model too large for VRAM:**
- Use smaller quantized variants (e.g., `qwen2.5:7b` instead of `14b`)
- Run `./install.sh --cpu-only` to use system RAM instead

## Uninstall

```bash
docker compose down -v
```

This stops all containers and removes stored data (models, WebUI settings).
