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

The installer may stop partway on a fresh PC (to restart after installing WSL2, to let you
create your Ubuntu user, or to set up Docker Desktop). Follow the message and run it again;
it picks up where it left off.

## Starting and Stopping

The containers restart on their own whenever Docker is running. On Windows, turn on
**Docker Desktop > Settings > General > Start Docker Desktop when you sign in** so the
portal comes back after a reboot.

| | Windows | Linux / macOS |
|---|---|---|
| Start | double-click `start.cmd` (starts Docker Desktop if needed) | `docker compose up -d` |
| Stop | double-click `stop.cmd` | `docker compose stop` |
| Status | `docker ps` | `docker ps` |
| Logs | `docker logs open-webui` / `docker logs ollama` | same |

Run these from the repo folder. Stopping keeps your models, accounts and chats.

## Updating

```bash
git pull
```

Then run the installer again (`install.cmd` on Windows, `./install.sh` elsewhere). It keeps
your `.env` and only adds new settings. Image versions are pinned in `.env`
(`OLLAMA_VERSION`, `OPEN_WEBUI_VERSION`); change them and run `start.cmd` /
`docker compose up -d` to upgrade when you choose. Back up first (see below), since Open WebUI
upgrades its database and older versions can't read it afterwards.

## First-Time Portal Setup

1. Open `https://localhost` on the host and sign up. **The first account becomes the admin**,
   so do this before sharing the address.
2. Other people sign up from their devices at `https://<host-ip>` (find the IP with
   `ipconfig` / `ip addr`); install the local CA on their device first (see HTTPS). New accounts are **pending** until you approve them in
   **Admin Panel > Users**.
3. Optional: turn off sign-ups in **Admin Panel > Settings > General** and create accounts yourself.
4. Optional: set a default model and create model presets (system prompts) under **Workspace**.

## What Gets Installed

| Component | Purpose |
|-----------|---------|
| Docker | Container runtime (auto-installed if missing) |
| NVIDIA Container Toolkit | GPU passthrough for Docker (Linux + NVIDIA only, auto-installed) |
| Ollama | Local LLM inference server |
| Open WebUI | Chat interface at `https://localhost` |
| Traefik | HTTPS in front of Open WebUI (self-signed or Let's Encrypt) |

## Requirements

- **GPU (optional):** NVIDIA (Linux or Windows) or AMD with ROCm (Linux). Otherwise CPU.
  Docker on macOS can't use the Apple GPU, so on a Mac the native Ollama app is much faster.
- **RAM:** 8GB+ recommended (16GB+ for 14B models)
- **Docker:** Auto-installed by the script, or pre-install Docker Desktop on Windows

## Configuration

The installer creates `.env` and keeps your edits on later runs. See `.env.example` for every
setting with comments. After editing, apply with `start.cmd` or `docker compose up -d`.

| Variable | Default | Description |
|----------|---------|-------------|
| `GPU_TYPE`, `COMPOSE_FILE` | detected | Set by the installer from your hardware |
| `OLLAMA_PORT` / `WEBUI_PORT` | `11434` / `3000` | Ports |
| `OLLAMA_BIND` / `WEBUI_BIND` | `0.0.0.0` | `127.0.0.1` = this machine only |
| `MODELS` | `qwen3:14b,qwen2.5-coder:7b` | Models pulled on install |
| `OLLAMA_VERSION` / `OPEN_WEBUI_VERSION` | pinned | Image versions |
| `OLLAMA_NUM_PARALLEL` | auto | Simultaneous requests per model (more = more VRAM) |
| `OLLAMA_MAX_LOADED_MODELS` | auto | Models kept in memory at once |
| `OLLAMA_KEEP_ALIVE` | `30m` | How long an idle model stays loaded |
| `WEBUI_NAME` | `Local AI` | Portal name |
| `WEBUI_SECRET_KEY` | generated | Session signing key; keeps logins across updates |
| `ENABLE_SIGNUP` / `DEFAULT_USER_ROLE` | `true` / `pending` | First start only; then use Admin Panel |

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

## HTTPS

The portal is served over HTTPS by Traefik. Plain `http://` on port 80 and the old
`:3000` address redirect to HTTPS. Pick the mode with `HTTPS_MODE` in `.env`, then run the
installer again.

### `self-signed` (default)

The installer creates a local certificate authority in `certs/` and a certificate for this
machine's name (`<name>`, `<name>.local`, `<name>.lan`), `localhost` and its private IPs.
On Windows the CA is added to the host's trusted certificates automatically.

**Other devices** show a warning until you install `certs/local-ca.crt` on them once:

| Device | How |
|--------|-----|
| Windows | Double-click the file > Install Certificate > Local Machine > "Trusted Root Certification Authorities" |
| macOS | Double-click > add to System keychain > open it in Keychain Access > Trust > "Always Trust" |
| iPhone / iPad | AirDrop or email it > Settings > Profile Downloaded > Install, then Settings > General > About > Certificate Trust Settings > turn it on |
| Android | Settings > Security > Encryption & credentials > Install a certificate > CA certificate |
| Linux | `sudo cp local-ca.crt /usr/local/share/ca-certificates/ && sudo update-ca-certificates` |

Firefox uses its own list on some systems: Settings > Privacy & Security > Certificates >
View Certificates > Authorities > Import.

The CA is **name-constrained**: it can only sign for `localhost`, private IP ranges, `.local`
`.lan` `.home` `.internal` `.home.arpa` and this machine's name. Even if `certs/local-ca.key`
leaked, it could not be used to impersonate real websites to devices that trust it.

The certificate lasts about 2 years. Running the installer renews it when it's close to
expiring, or when the machine's IP or name changed. Give the host a fixed IP (a DHCP
reservation in your router) so the certificate keeps matching. Add more names with
`HTTPS_EXTRA_NAMES=ai.lan`.

### `letsencrypt` (CA-signed)

A publicly trusted certificate for your own domain: no warnings and nothing to install on
devices. It uses a DNS challenge, so nothing has to be reachable from the internet.

1. Pick a name such as `ai.example.com` and point it at the host's LAN IP (an `A` record with
   your DNS provider, or a local DNS entry in your router).
2. In `.env`: `HTTPS_MODE=letsencrypt`, `HTTPS_DOMAIN=ai.example.com`, `DNS_PROVIDER=cloudflare`.
3. Copy `dns.env.example` to `dns.env` and add your provider's API token
   ([provider list and variable names](https://go-acme.github.io/lego/dns/)).
4. Run the installer again, then open `https://ai.example.com`.

Some routers block DNS answers that point to private IPs ("DNS rebinding protection"). If the
name doesn't resolve on your network, add it as a local DNS entry in the router instead.

### `off`

Plain HTTP on `WEBUI_PORT`, as before.

## Security

- **Ollama's API (port 11434) has no login.** Anyone who can reach it can run and pull
  models. Block it at your firewall, or set `OLLAMA_BIND=127.0.0.1` in `.env`, if only the
  portal should be used from other devices. Apps on other devices can use Open WebUI's
  OpenAI-compatible API with a per-user key instead (Open WebUI > Settings > Account > API Keys,
  base URL `https://<host-ip>/api`).
- **Open WebUI (port 3000)** requires a login; new users wait for admin approval.
- `.env` holds `WEBUI_SECRET_KEY`: keep it private (it is git-ignored). Changing it logs everyone out.
- The portal uses HTTPS (TLS 1.2+), sets secure cookies and security headers, and adds HSTS in
  `letsencrypt` mode. It's still meant for your own network: don't forward its ports to the
  internet without adding more protection.
- `certs/local-ca.key` and `dns.env` are secrets (both git-ignored).
- Containers run with `no-new-privileges`, and logs are capped at 30 MB per container.

## Stress Test

Measure how the server holds up with several people using it at once (Python 3, no extra packages):

```bash
python scripts/stress_test.py                          # first installed model, 1/2/4/8 users
python scripts/stress_test.py --model qwen2.5-coder:7b --levels 1,4,8,16
python scripts/stress_test.py --url http://<host-ip>:11434   # from another device
```

It prints latency, time to first token and tokens/second per level. Where the numbers jump,
requests are queueing; raise `OLLAMA_NUM_PARALLEL` if you have spare VRAM.

## Backup

Accounts, chats and settings live in the `open_webui_data` Docker volume. To back it up:

```bash
docker run --rm -v olama-setup_open_webui_data:/data -v "$PWD":/backup alpine tar czf /backup/webui-backup.tgz -C /data .
```

(Run `docker volume ls` if the volume has a different prefix.) Models don't need backing up;
they can be pulled again.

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

**Installer finished but the page doesn't load:**
- `docker ps` should list `ollama` and `open-webui` as `healthy`; if not, check `docker logs open-webui`
- From other devices, allow ports 443, 80 and 3000 in the host firewall

**Browser says the certificate is invalid:**
- Install `certs/local-ca.crt` on that device (see HTTPS)
- If you use a new IP or name, run the installer again to re-issue the certificate

**A port is already in use:**
- The installer checks every port before starting (on Windows, including the ranges Windows
  reserves for Hyper-V/WSL). If one is taken, it switches to the next free one, saves it in
  `.env` and prints it, e.g. `HTTPS_PORT: port 443 is in use ... using 8443 instead`. Use the
  address shown at the end of the install. If Ollama's own Windows app is installed, it
  holds 11434, so the Docker Ollama moves to 11435.
- To choose ports yourself, set them in `.env` and run the installer again.

**"required variable WEBUI_SECRET_KEY is missing":**
- Your `.env` is from an older version. Run the installer once; it adds the missing settings.

**Model too large for VRAM:**
- Use smaller quantized variants (e.g., `qwen3:8b` instead of `14b`)
- Run `./install.sh --cpu-only` to use system RAM instead

## Uninstall

```bash
docker compose down -v
```

This stops all containers and removes stored data (models, WebUI settings).
