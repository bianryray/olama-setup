# Ollama GPU Setup

One-command installer that deploys Ollama + Open WebUI over HTTPS, with automatic GPU detection,
model recommendations and Docker setup.

## Quick Start

**Linux / macOS:**

```bash
git clone https://github.com/bianryray/olama-setup.git
cd olama-setup
./install.sh
```

**Windows 11 (22H2 or newer):**

```powershell
git clone https://github.com/bianryray/olama-setup.git
cd olama-setup
.\install.cmd
```

Or just double-click `install.cmd` in Explorer. It asks for Administrator rights and runs
`install.ps1` with the execution policy bypassed for that run only. Windows blocks scripts by
default, so a plain `.\install.ps1` fails with "running scripts is disabled on this system".

On Windows everything runs inside a dedicated WSL environment called `OllamaStack`, with its
own Docker Engine. Docker Desktop is **not** needed, there's no Ubuntu user to create, and it
doesn't touch any WSL distro you already use. The installer:

1. Installs WSL if missing (then asks you to restart once and run it again)
2. Quits Docker Desktop if it's running (it would interfere; you can uninstall it)
3. Turns on WSL mirrored networking so other devices can reach the portal
4. Creates `OllamaStack` (Ubuntu 24.04) and installs Docker + the NVIDIA toolkit in it
5. Offers model sets sized for your GPU's memory (see [Models](#models)): press Enter for the
   recommended one, pick others (several at once: `1,3`, `1 3` or `13`), or type model names (checked before
   saving)
6. Asks whether to **start automatically at boot** (for a server) or only when you run `start.cmd`
7. Sets up HTTPS, opens the web ports to your network (Ollama's API port stays closed), and
   checks that the portal answers

It's safe to re-run at any time: it keeps your settings, models, accounts and chats.

## Starting and Stopping

| | Windows | Linux / macOS |
|---|---|---|
| Start | double-click `start.cmd` | `docker compose up -d` |
| Shut down | double-click `shutdown.cmd` | `docker compose stop` |
| Status | `wsl -d OllamaStack -u root -- docker ps` | `docker ps` |
| Logs | `wsl -d OllamaStack -u root -- docker logs open-webui` | `docker logs open-webui` |

`shutdown.cmd` stops the containers and the whole `OllamaStack` environment, freeing all
memory and GPU memory. Models, accounts and chats are kept.

**Autostart:** with `AUTOSTART=true` in `.env`, a Windows scheduled task starts the stack at
boot without anyone signing in, so the portal survives reboots and Windows updates. With
`AUTOSTART=false` it only runs when you start it. Change the value and run `install.cmd` again.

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
| WSL environment `OllamaStack` | Windows only: Ubuntu 24.04 that runs the stack |
| Docker Engine | Container runtime (auto-installed if missing) |
| NVIDIA Container Toolkit | GPU passthrough for Docker (NVIDIA only, auto-installed) |
| Ollama | Local LLM inference server |
| Open WebUI | Chat interface at `https://localhost` |
| Traefik | HTTPS in front of Open WebUI (self-signed or Let's Encrypt) |

## Requirements

- **GPU (optional):** NVIDIA (Linux or Windows) or AMD with ROCm (Linux). Otherwise CPU.
  Docker on macOS can't use the Apple GPU, so on a Mac the native Ollama app is much faster.
- **RAM:** 8GB+ recommended (16GB+ for 14B models)
- **Windows:** Windows 11 22H2 or newer (for WSL mirrored networking). Docker is installed
  inside WSL automatically; Docker Desktop is not used.
- **Linux / macOS:** Docker is auto-installed on Linux; on macOS install Docker Desktop.

## Configuration

The installer creates `.env` and keeps your edits on later runs. See `.env.example` for every
setting with comments. After editing, apply with `start.cmd` or `docker compose up -d`.

| Variable | Default | Description |
|----------|---------|-------------|
| `GPU_TYPE`, `COMPOSE_FILE` | detected | Set by the installer from your hardware |
| `OLLAMA_PORT` / `WEBUI_PORT` | `11434` / `3000` | Ports |
| `OLLAMA_BIND` / `WEBUI_BIND` | `0.0.0.0` | `127.0.0.1` = this machine only |
| `MODELS` | chosen at install | Models pulled on install |
| `OLLAMA_VERSION` / `OPEN_WEBUI_VERSION` | pinned | Image versions |
| `OLLAMA_NUM_PARALLEL` | auto | Simultaneous requests per model (more = more VRAM) |
| `OLLAMA_MAX_LOADED_MODELS` | auto | Models kept in memory at once |
| `OLLAMA_KEEP_ALIVE` | `30m` | How long an idle model stays loaded |
| `OLLAMA_CONTEXT_LENGTH` | sized to GPU | Context window in tokens (see [Context window](#context-window)) |
| `OLLAMA_KV_CACHE_TYPE` | `q8_0` | Context cache precision (`f16` = more memory) |
| `ENABLE_API_KEYS` | `true` | Per-user API keys for apps (first start only; then Admin Panel) |
| `WEBUI_NAME` | `Local AI` | Portal name |
| `WEBUI_SECRET_KEY` | generated | Session signing key; keeps logins across updates |
| `ENABLE_SIGNUP` / `DEFAULT_USER_ROLE` | `true` / `pending` | First start only; then use Admin Panel |

## Models

The installer offers four sets, sized for the detected GPU memory. Pick one, combine several
(`1,3` installs both), or type your own list of model names:

| Set | Made by | Notes |
|---|---|---|
| 1. Qwen (recommended) | Alibaba (China) | Strongest for coding at each size |
| 2. Qwen uncensored | community (`huihui_ai`) | "Abliterated" Qwen: refusals removed |
| 3. Non-Chinese | Google (Gemma 4), OpenAI (gpt-oss) | |
| 4. Non-Chinese uncensored | community (`huihui_ai`) | Abliterated Gemma 4 / gpt-oss |

What each set installs:

| GPU memory | Qwen | Non-Chinese |
|---|---|---|
| 24 GB (3090/4090) | `qwen3.8:27b`, `qwen3-coder:30b` | `gemma4:31b`, `gpt-oss:20b` |
| 16 GB | `qwen3.5:9b` | `gemma4:12b`, `gpt-oss:20b` |
| 12 GB (3080 Ti) | `qwen3.5:9b` | `gemma4:12b` |
| 8 GB (3070) | `qwen3.5:9b` | `gemma4:e4b` |
| 4 GB / CPU | `qwen3.5:4b` | `gemma4:e2b` |

The uncensored sets are the same models from `huihui_ai` (e.g.
`huihui_ai/qwen3.8-abliterated:27b`). Every model offered supports tool calling, which Open
WebUI uses by default; older models such as `qwen2.5-coder` and `gemma3` are left out because
they print tool calls as text or reject them.

- **Privacy:** every model runs on this machine. Prompts and chats are never sent to the
  model's maker, whatever its origin.
- **Chinese models** follow Chinese censorship on political topics; for coding this rarely
  matters. Some organizations ban them by policy regardless; use set 3 or 4 there.
- **Uncensored models** are community builds, not checked by Ollama or the model's maker.
  Removing refusals costs a little quality, and they will answer anything, so think about
  who gets access to them (Admin Panel > Settings > Models can limit a model to some users).

**Built-in tools:** Open WebUI lets models use tools (search chats, memory, time, ...). The
"Ask User" tool is turned off for all models (`DEFAULT_MODEL_METADATA` in `.env`): small local
models call it without the answer options it needs, so every call fails. Older models that
can't use tools at all (e.g. `qwen2.5-coder`) may print tool calls as text such as
`{"name": ...}`; for those, untick **Builtin Tools** under the model's Capabilities in
**Admin Panel > Settings > Models**.

Users pick a model per chat from the dropdown at the top; Ollama loads it on first use and
unloads it after `OLLAMA_KEEP_ALIVE`. Installed models cost only disk space (3-20 GB each).

Add a model after setup from **Admin Panel > Settings > Models**, or:

```bash
docker exec ollama ollama pull gemma4:12b                                  # Linux / macOS
wsl -d OllamaStack -u root -- docker exec ollama ollama pull gemma4:12b    # Windows
```

To get the set menu again, delete the `MODELS=` line from `.env` and run the installer again
(on Linux/macOS you can also pass `--model-set uncensored`). Models already downloaded stay
until you delete them in the Admin Panel.

## CLI Options

```
./install.sh [OPTIONS]

  --cpu-only          Force CPU-only mode (no GPU)
  --models "m1,m2"    Comma-separated models to pull
  --model-set NAME    qwen | uncensored | western | western-uncensored
  --port PORT         Ollama API port (default: 11434)
  --webui-port PORT   Open WebUI port (default: 3000)
  -h, --help          Show help
```

## Using It From Other Apps

Apps and agents choose the model: every request names one (e.g. `qwen3-coder:30b`), and Ollama
loads it. The server never picks for them. Most coding tools read the list of installed models
from the server and offer it in a dropdown; the name must match an installed model exactly.

### From another device (through the portal, with an API key)

Ollama's own port has no login and is closed to the network, so other devices use Open WebUI's
OpenAI-compatible API, which needs a per-user key and uses HTTPS.

1. **Get a key.** In the portal: profile icon (bottom left) > **Settings** > **Account**
   (called **Profile** in newer versions) > **API keys** > **Create new secret key**. Copy it
   then; it is shown only once. API keys are on by default for the admin (`ENABLE_API_KEYS` in
   `.env`); to let other users create keys, grant the **API Keys** permission in
   **Admin Panel > Users > Groups**.
2. **Trust the certificate** on that device: install `certs/local-ca.crt` (see [HTTPS](#https)).
   Python and Node tools often ignore the system's certificates; point them at the file:
   `SSL_CERT_FILE=/path/to/local-ca.crt` (Python) or `NODE_EXTRA_CA_CERTS=/path/to/local-ca.crt`
   (Node, e.g. VS Code extensions: set it before starting VS Code).
3. **Configure the app** as an "OpenAI-compatible" provider:

| Setting | Value |
|---|---|
| Base URL | `https://<server-ip>/api` (add `:<HTTPS_PORT>` if it isn't 443) |
| API key | the `sk-...` key from step 1 |
| Model | an installed model, e.g. `qwen3-coder:30b` |

Check it from the other device:

```bash
curl --cacert local-ca.crt -H "Authorization: Bearer sk-..." https://<server-ip>/api/models
```

**Python (OpenAI SDK):**

```python
from openai import OpenAI   # run with SSL_CERT_FILE=/path/to/local-ca.crt

client = OpenAI(base_url="https://192.168.1.50/api", api_key="sk-...")
reply = client.chat.completions.create(
    model="qwen3-coder:30b",
    messages=[{"role": "user", "content": "Write a Python function that reverses a string."}],
)
print(reply.choices[0].message.content)
```

**Continue** (VS Code / JetBrains), in `config.yaml`:

```yaml
models:
  - name: Local coder
    provider: openai
    model: qwen3-coder:30b
    apiBase: https://192.168.1.50/api
    apiKey: sk-...
```

**Cline / Roo Code:** API Provider **OpenAI Compatible**, then the base URL, key and model ID
from the table above.

**Aider:**

```bash
export SSL_CERT_FILE=/path/to/local-ca.crt
aider --openai-api-base https://192.168.1.50/api --openai-api-key sk-... --model openai/qwen3-coder:30b
```

Requests through the portal count as that user: the model permissions set in the Admin Panel
apply, and the user's own model presets (Workspace > Models) can be used by name.

### Context window

The context window is how much text (code, files, chat history) the model sees at once. Agents
and coding tools need more than chat. The installer sets `OLLAMA_CONTEXT_LENGTH` from the GPU's
memory (8K for 8 GB, 16K for 12-16 GB, 32K for 24 GB+; Ollama's default is 4K) and stores
the cache at 8-bit (`OLLAMA_KV_CACHE_TYPE=q8_0`), which halves its memory with little loss.
Raise it in `.env` and run `start.cmd` / `docker compose up -d` to apply. If a model then no
longer fits in GPU memory, Ollama moves part of it to the CPU and answers get much slower:
`docker exec ollama ollama ps` shows the split (`100% GPU` is what you want).

### Ollama's own API on port 11434 (no key)

Many agent tools speak Ollama's API natively (provider "Ollama", URL
`http://<server-ip>:11434`). It has no password, so on Windows it's only reachable from other
devices if you answered **yes** to "Open the Ollama API to the network?" during install. To
change it later, set `OLLAMA_LAN=true` (or `false`) in `.env` and run `install.cmd` again.
Only open it on a network you trust, or limit it to your own devices at your router/firewall.

### On the server itself

Apps running on the server can use Ollama directly, without a key:

```bash
curl http://127.0.0.1:11434/api/generate -d '{"model": "qwen3.5:9b", "prompt": "Hello"}'
```

```python
from openai import OpenAI
client = OpenAI(base_url="http://127.0.0.1:11434/v1", api_key="unused")
```

LangChain: `ChatOllama(model="qwen3.5:9b", base_url="http://127.0.0.1:11434")`.
CrewAI: `LLM(model="ollama/qwen3.5:9b", base_url="http://127.0.0.1:11434")`.
On Windows use `127.0.0.1`, not `localhost`: Windows tries IPv6 first for `localhost`, and
WSL doesn't answer there, so some apps wait ~20 seconds before falling back.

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
  models. On Windows the installer asks whether to open it to the network (`OLLAMA_LAN` in
  `.env`; default no). On Linux / macOS it listens on the network unless you set
  `OLLAMA_BIND=127.0.0.1`; block it at your firewall if only the portal should be used from
  other devices. Apps on other devices can use Open WebUI's
  OpenAI-compatible API with a per-user key instead (see
  [Using It From Other Apps](#using-it-from-other-apps)).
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
python scripts/stress_test.py --model qwen3.5:9b --levels 1,4,8,16
python scripts/stress_test.py --url http://<host-ip>:11434   # from another device
```

It prints latency, time to first token and tokens/second per level. Where the numbers jump,
requests are queueing; raise `OLLAMA_NUM_PARALLEL` if you have spare VRAM.

## Backup

Accounts, chats, settings and uploads live in the `open_webui_data` Docker volume. Back them
up with:

```bash
scripts/backup.sh                                                   # Linux / macOS
wsl -d OllamaStack -u root --cd "%CD%" -- bash scripts/backup.sh     # Windows (cmd, repo folder)
```

It writes `webui-backup-<date>.tgz` in the repo folder (usually a few MB). Models aren't
included; they can be downloaded again. `uninstall.cmd` offers to run it first.

To restore, stop Open WebUI and unpack the file into the volume (on Windows, run these inside
`wsl -d OllamaStack -u root`, from the repo folder):

```bash
docker compose stop open-webui
VOL=$(docker volume ls -q --filter label=com.docker.compose.volume=open_webui_data)
docker run --rm -v "$VOL":/data -v "$PWD":/backup alpine sh -c 'rm -rf /data/* && tar xzf /backup/webui-backup-<date>.tgz -C /data'
docker compose start open-webui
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
- Windows: run Docker commands inside the stack: `wsl -d OllamaStack -u root -- docker ...`

**WSL memory usage:**
- Add `memory=8GB` under `[wsl2]` in `%USERPROFILE%\.wslconfig`, then `wsl --shutdown`
- Or run `shutdown.cmd` when you're not using it

**Other devices can't connect (Windows):**
- The installer prints which LAN addresses answered. If none did, set your network to
  **Private** (Settings > Network) and check the "Ollama portal" Hyper-V firewall rule exists:
  `Get-NetFirewallHyperVRule -Name OllamaStack-Web`
- Docker Desktop must not be running alongside it

**Autostart didn't work after a reboot:**
- The installer tests the boot task. If Windows wouldn't run it without a signed-in user,
  it switches to starting at sign-in and says so. Check with `Get-ScheduledTask OllamaStack`.

**Apps using `localhost:11434` take ~20 seconds to connect (Windows):**
- Windows tries IPv6 (`::1`) first for `localhost`, and WSL doesn't answer on it. Use
  `http://127.0.0.1:11434` in the app's settings. Browsers aren't affected.

**`start.cmd` times out and the logs say "port is already in use":**
- Another program holds one of the stack's ports, often Docker Desktop running old
  `ollama` / `open-webui` containers from an earlier setup. Quit Docker Desktop (or delete
  those containers in it), then run `start.cmd` again. Versions before Dec 2026 also
  added IPv6 localhost forwards that cause this after a reboot; run `install.cmd` once to
  remove them.

**Installer finished but the page doesn't load:**
- `docker ps` (Windows: `wsl -d OllamaStack -u root -- docker ps`) should list `ollama`,
  `open-webui` and `traefik` as `healthy`; if not, check `docker logs open-webui`

**Browser says the certificate is invalid:**
- Install `certs/local-ca.crt` on that device (see HTTPS)
- If you use a new IP or name, run the installer again to re-issue the certificate

**A port is already in use:**
- The installer checks every port before starting (on Windows, including the ranges Windows
  reserves for Hyper-V/WSL). If one is taken, it switches to the next free one, saves it in
  `.env` and prints it, e.g. `HTTPS_PORT: port 443 is in use ... using 8443 instead`. Use the
  address shown at the end of the install. If Ollama's own Windows app is installed, it
  holds 11434, so the stack's Ollama moves to 11435.
- To choose ports yourself, set them in `.env` and run the installer again.

**"required variable WEBUI_SECRET_KEY is missing":**
- Your `.env` is from an older version. Run the installer once; it adds the missing settings.

**Model too large for VRAM:**
- Use smaller quantized variants (e.g., `qwen3.5:4b` instead of `9b`)
- Run `./install.sh --cpu-only` to use system RAM instead

## Uninstall

**Windows:** double-click `uninstall.cmd`. It asks you to type `uninstall`, offers to back up
accounts and chats first, then removes:

- the `OllamaStack` WSL environment, with Docker, all models, accounts and chats
- the autostart task, the firewall rule and the localhost forwards
- the local CA from the PC's trusted certificates
- the WSL networking settings it added to `%USERPROFILE%\.wslconfig` (your original
  settings are put back)
- `.env` and `certs\` in the repo folder
- WSL itself, only if this setup installed it and no other WSL distro uses it (it asks)

Docker Desktop and your other WSL distros are not touched. Each step is reported; if one
fails, fix it and run `uninstall.cmd` again (it skips what's already gone). Afterwards you can
delete the repo folder, or run `install.cmd` to start fresh.

**Linux / macOS:** `./uninstall.sh` removes the containers, images and volumes (models,
accounts, chats) and the generated `.env` / `certs/`. Docker and the NVIDIA toolkit stay
installed.

On other devices, remove "Ollama Portal Local CA" from their trusted certificates if you
installed it there.
