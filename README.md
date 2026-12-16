# Ollama GPU Setup

One-command installer that deploys Ollama + Open WebUI with automatic GPU detection and Docker setup.

## Quick Start

**Linux / macOS / WSL2:**

```bash
git clone https://github.com/bianryray/olama-setup.git
cd olama-setup
./install.sh
```

**Windows:**

```powershell
git clone https://github.com/bianryray/olama-setup.git
cd olama-setup
.\install.cmd
```

Or just double-click `install.cmd` in Explorer. It asks for Administrator rights and runs
`install.ps1` with the execution policy bypassed for that run only. Windows blocks scripts by
default, so a plain `.\install.ps1` fails with "running scripts is disabled on this system".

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
| `MODELS` | `qwen3:14b,qwen2.5-coder:7b` | Comma-separated models to pull |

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
  "model": "qwen3:14b",
  "prompt": "Hello"
}'
```

**Python (requests):**

```python
import requests

response = requests.post("http://localhost:11434/api/generate", json={
    "model": "qwen3:14b",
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
    model="qwen3:14b",
    messages=[{"role": "user", "content": "Hello"}]
)
```

**LangChain:**

```python
from langchain_community.llms import Ollama
llm = Ollama(model="qwen3:14b", base_url="http://localhost:11434")
```

**CrewAI:**

```python
from crewai import LLM
llm = LLM(model="ollama/qwen3:14b", base_url="http://localhost:11434")
```

## Troubleshooting

**"running scripts is disabled on this system" (Windows):**
- Use `.\install.cmd`, or run `powershell -ExecutionPolicy Bypass -File .\install.ps1`, or
- Allow local scripts for your user permanently: `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`
- If you downloaded the repo as a ZIP rather than cloning it, also run `Unblock-File .\install.ps1`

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
- Use smaller quantized variants (e.g., `qwen3:8b` instead of `14b`)
- Run `./install.sh --cpu-only` to use system RAM instead

## Uninstall

```bash
docker compose down -v
```

This stops all containers and removes stored data (models, WebUI settings).
