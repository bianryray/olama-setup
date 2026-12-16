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
MODEL_SET=""
CUSTOM_PORT=""
CUSTOM_WEBUI_PORT=""

# --- Parse arguments ---
while [[ $# -gt 0 ]]; do
    case "$1" in
        --cpu-only)    FORCE_CPU=true; shift ;;
        --models)      CUSTOM_MODELS="$2"; shift 2 ;;
        --model-set)   MODEL_SET="$2"; shift 2 ;;
        --port)        CUSTOM_PORT="$2"; shift 2 ;;
        --webui-port)  CUSTOM_WEBUI_PORT="$2"; shift 2 ;;
        -h|--help)
            echo "Usage: ./install.sh [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  --cpu-only          Force CPU-only mode (no GPU)"
            echo "  --models \"m1,m2\"    Comma-separated models to pull"
            echo "  --model-set NAME    qwen | uncensored | western | western-uncensored"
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
    # Read the detector's KEY=VALUE lines as text (never execute them: GPU
    # names contain spaces, e.g. "NVIDIA GeForce RTX 3070 Laptop GPU").
    GPU_OUT="$(bash "$SCRIPT_DIR/scripts/detect-gpu.sh")"
    GPU_TYPE="$(sed -n 's/^GPU_TYPE=//p' <<< "$GPU_OUT" | head -1)"
    GPU_NAME="$(sed -n 's/^GPU_NAME=//p' <<< "$GPU_OUT" | head -1)"
    GPU_TYPE="${GPU_TYPE:-cpu}"
    GPU_NAME="${GPU_NAME:-None}"
    echo "[GPU] Detected: $GPU_TYPE ($GPU_NAME)"
fi
echo ""

# --- Step 2b: Recommend models for this hardware ---
# Four sets per hardware tier (checked against ollama.com in Dec 2026, Ollama
# 0.40.22). Sizes are the default 4-bit downloads; one model is loaded at a
# time, so each has to fit in VRAM on its own (with room left for the context).
#   qwen                Alibaba's Qwen: the strongest for coding at each size
#   uncensored          community "abliterated" Qwen builds (huihui_ai), refusals removed
#   western             Google Gemma 4 / OpenAI gpt-oss
#   western-uncensored  abliterated Gemma 4 / gpt-oss (huihui_ai)
VRAM_GB=0
if [[ "$GPU_TYPE" == "nvidia" ]]; then
    VRAM_MB="$(nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits 2>/dev/null | head -1 | tr -dc '0-9')"
    VRAM_GB=$(( ${VRAM_MB:-0} / 1024 ))
fi
RAM_GB=$(( $(awk '/MemTotal/ {print $2}' /proc/meminfo 2>/dev/null || echo 0) / 1024 / 1024 ))
H=huihui_ai
CONTEXT=4096   # context window (tokens); raised per tier below
if (( VRAM_GB >= 22 )); then    # RTX 3090 / 4090 (24 GB)
    WHY="${VRAM_GB} GB GPU"
    CONTEXT=32768
    SET_QWEN="qwen3.8:27b,qwen3-coder:30b"
    SET_UNCENSORED="$H/qwen3.8-abliterated:27b,$H/qwen3-coder-abliterated:30b"
    SET_WESTERN="gemma4:31b,gpt-oss:20b"
    SET_WESTERN_UNCENSORED="$H/gemma-4-abliterated:31b,$H/gpt-oss-abliterated:20b"
elif (( VRAM_GB >= 14 )); then  # 16 GB cards
    WHY="${VRAM_GB} GB GPU"
    CONTEXT=16384
    SET_QWEN="qwen3.5:9b,qwen2.5-coder:14b"
    SET_UNCENSORED="$H/qwen3.5-abliterated:9b,$H/qwen2.5-coder-abliterate:14b"
    SET_WESTERN="gemma4:12b,gpt-oss:20b"
    SET_WESTERN_UNCENSORED="$H/gemma-4-abliterated:12b,$H/gpt-oss-abliterated:20b"
elif (( VRAM_GB >= 10 )); then  # RTX 3080 Ti / 4070 (12 GB)
    WHY="${VRAM_GB} GB GPU"
    CONTEXT=16384
    SET_QWEN="qwen3.5:9b,qwen2.5-coder:14b"
    SET_UNCENSORED="$H/qwen3.5-abliterated:9b,$H/qwen2.5-coder-abliterate:14b"
    SET_WESTERN="gemma4:12b"
    SET_WESTERN_UNCENSORED="$H/gemma-4-abliterated:12b"
elif (( VRAM_GB >= 6 )); then   # RTX 3070 / 4060 (8 GB)
    WHY="${VRAM_GB} GB GPU"
    CONTEXT=8192
    SET_QWEN="qwen3.5:9b,qwen2.5-coder:7b"
    SET_UNCENSORED="$H/qwen3.5-abliterated:9b,$H/qwen2.5-coder-abliterate:7b"
    SET_WESTERN="gemma4:e4b"
    SET_WESTERN_UNCENSORED="$H/gemma-4-abliterated:12b"
elif (( VRAM_GB >= 4 || RAM_GB >= 16 )); then
    if (( VRAM_GB >= 4 )); then WHY="${VRAM_GB} GB GPU"; else WHY="no GPU, ${RAM_GB} GB RAM"; fi
    SET_QWEN="qwen3.5:4b,qwen2.5-coder:3b"
    SET_UNCENSORED="$H/qwen3.5-abliterated:4B,$H/qwen2.5-coder-abliterate:3b"
    SET_WESTERN="gemma4:e2b"
    SET_WESTERN_UNCENSORED="$H/gemma-4-abliterated:e2b"
else
    WHY="no GPU, ${RAM_GB} GB RAM"
    SET_QWEN="qwen3.5:2b,qwen2.5-coder:1.5b"
    SET_UNCENSORED="$H/qwen3.5-abliterated:2B,$H/qwen2.5-coder-abliterate:1.5b"
    SET_WESTERN="gemma3:1b"
    SET_WESTERN_UNCENSORED="$H/gemma3-abliterated:1b"
fi
model_set() {
    case "$1" in
        1|qwen)                 echo "$SET_QWEN" ;;
        2|uncensored)           echo "$SET_UNCENSORED" ;;
        3|western)              echo "$SET_WESTERN" ;;
        4|western-uncensored)   echo "$SET_WESTERN_UNCENSORED" ;;
        *) return 1 ;;
    esac
}
RECOMMENDED="$SET_QWEN"
if [[ -n "$MODEL_SET" ]]; then
    if ! CUSTOM_MODELS="$(model_set "$MODEL_SET")"; then
        echo "ERROR: --model-set must be qwen, uncensored, western or western-uncensored"; exit 1
    fi
fi
echo "[Models] Recommended for this machine ($WHY): $RECOMMENDED"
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
# Read KEY from .env (without executing the file).
env_get() {
    grep "^$1=" "$ENV_FILE" | tail -1 | cut -d= -f2- | sed -e 's/^"//' -e 's/"$//' || true
}

# Hardware facts are refreshed on every run; everything else is only defaulted.
env_set GPU_TYPE "$GPU_TYPE"
[[ -n "$CUSTOM_PORT" ]]       && env_set OLLAMA_PORT "$CUSTOM_PORT"
[[ -n "$CUSTOM_WEBUI_PORT" ]] && env_set WEBUI_PORT "$CUSTOM_WEBUI_PORT"
[[ -n "$CUSTOM_MODELS" ]]     && env_set MODELS "$CUSTOM_MODELS"

env_default OLLAMA_PORT 11434
env_default WEBUI_PORT 3000
env_default OLLAMA_BIND 0.0.0.0
env_default WEBUI_BIND 0.0.0.0
# Does a model exist on ollama.com? 0 = yes, 1 = no, 2 = couldn't check (offline).
model_exists() {
    local name="${1%%:*}" tag=latest code
    [[ "$1" == *:* ]] && tag="${1#*:}"
    [[ "$name" == */* ]] || name="library/$name"
    code="$(curl -s -o /dev/null -w '%{http_code}' -m 10 \
        -H 'Accept: application/vnd.docker.distribution.manifest.v2+json' \
        "https://registry.ollama.ai/v2/$name/manifests/$tag" 2>/dev/null)" || true
    case "$code" in 200) return 0 ;; 404|400) return 1 ;; *) return 2 ;; esac
}
# Print the names in a comma-separated list that don't exist on ollama.com.
# All-digit names (a menu answer saved by mistake) never exist; no check needed.
missing_models() {
    local m rc
    for m in ${1//,/ }; do
        if [[ "$m" =~ ^[0-9]+$ ]]; then echo "$m"; continue; fi
        rc=0; model_exists "$m" || rc=$?
        if [[ $rc -eq 1 ]]; then echo "$m"; fi
    done
    return 0
}
# Turn a menu answer into a model list (in CHOSEN). Returns 1 with a message if invalid.
#   ""           -> recommended set
#   "1,3" "1 3" "13" -> those sets combined
#   "a:1b, b"    -> those models, if they exist on ollama.com
parse_choice() {
    local answer n bad
    answer="$(echo "$1" | tr ' ' ',' | tr -s ',' | sed -e 's/^,//' -e 's/,$//')"
    if [[ -z "$answer" ]]; then CHOSEN="$RECOMMENDED"; return 0; fi
    if [[ "$answer" =~ ^[0-9,]+$ ]]; then
        if [[ ! "$answer" =~ ^[1-4,]+$ ]]; then echo "  Pick sets 1 to 4."; return 1; fi
        CHOSEN=""
        for n in $(echo "${answer//,/}" | grep -o .); do CHOSEN="$CHOSEN,$(model_set "$n")"; done
        CHOSEN="$(tr ',' '\n' <<< "$CHOSEN" | awk 'NF && !seen[$0]++' | paste -sd, -)"
        return 0
    fi
    bad="$(missing_models "$answer" | paste -sd' ' -)"
    if [[ -n "$bad" ]]; then
        echo "  Not found on ollama.com: $bad"
        echo "  Check the exact name and size tag, e.g. qwen3.5:9b or huihui_ai/qwen3.5-abliterated:9b"
        return 1
    fi
    CHOSEN="$answer"
}
choose_models() {
    echo ""
    echo "[Models] Pick a set for this machine ($WHY):"
    echo "  1) Qwen - best for coding (Alibaba, China)  [recommended]"
    echo "       $SET_QWEN"
    echo "  2) Qwen uncensored - community 'abliterated' builds, refusals removed"
    echo "       $SET_UNCENSORED"
    echo "  3) Non-Chinese - Google Gemma / OpenAI gpt-oss"
    echo "       $SET_WESTERN"
    echo "  4) Non-Chinese uncensored"
    echo "       $SET_WESTERN_UNCENSORED"
    echo "  Models run locally either way: nothing is sent to the model's maker."
    echo "  Several sets: 1,3 or 1 3 or 13.  Or type model names (https://ollama.com/library)."
    echo "  More can be added later in the portal."
    local answer
    while true; do
        read -r -p "  Choice [1]: " answer || answer=""
        parse_choice "$answer" && break
    done
}

CURRENT="$(env_get MODELS)"
if [[ -z "$CUSTOM_MODELS" && -n "$CURRENT" ]]; then
    # Catch a bad saved list (e.g. a typo from an earlier run) before pulling it.
    BAD="$(missing_models "$CURRENT" | paste -sd' ' -)"
    if [[ -z "$BAD" ]] && ! curl -s -o /dev/null -m 10 https://registry.ollama.ai/v2/ 2>/dev/null; then
        echo "[Models] Couldn't reach ollama.com to check the model names in .env; using them as they are."
    fi
    if [[ -n "$BAD" ]]; then
        echo "[Models] Not found on ollama.com: $BAD (from MODELS in .env)"
        if [[ -t 0 ]]; then CURRENT=""; else echo "         Fix MODELS in .env; continuing with the rest."; fi
    fi
fi
if [[ -z "$CUSTOM_MODELS" && -z "$CURRENT" ]]; then
    CHOSEN="$RECOMMENDED"
    [[ -t 0 ]] && choose_models
    env_set MODELS "$CHOSEN"
    echo "[Models] Using: $CHOSEN"
    echo "         (to choose again: delete the MODELS line in .env and re-run the installer)"
elif [[ -z "$CUSTOM_MODELS" ]]; then
    [[ "$CURRENT" != "$RECOMMENDED" ]] && echo "[Models] Keeping your models: $CURRENT (recommended here: $RECOMMENDED)"
fi
env_default OLLAMA_VERSION 0.40.22
env_default OPEN_WEBUI_VERSION v0.14.0
env_default OLLAMA_KEEP_ALIVE 30m
env_default OLLAMA_CONTEXT_LENGTH "$CONTEXT"
env_default OLLAMA_KV_CACHE_TYPE q8_0
env_default ENABLE_API_KEYS true
env_default DEFAULT_MODEL_METADATA "'{\"builtinTools\":{\"user_input\":false}}'"
env_default OLLAMA_NUM_PARALLEL ""
env_default OLLAMA_MAX_LOADED_MODELS ""
env_default WEBUI_AUTH true
env_default WEBUI_NAME "\"Local AI\""
env_default ENABLE_SIGNUP true
env_default DEFAULT_USER_ROLE pending
env_default HTTPS_MODE self-signed
env_default HTTPS_PORT 443
env_default HTTP_PORT 80
env_default HTTPS_EXTRA_NAMES ""
env_default HTTPS_DOMAIN ""
env_default DNS_PROVIDER ""
env_default ACME_EMAIL ""
env_default TRAEFIK_VERSION v3.8.2
if ! grep -q "^WEBUI_SECRET_KEY=." "$ENV_FILE"; then
    env_set WEBUI_SECRET_KEY "$(head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n')"
    echo "[Config] Generated WEBUI_SECRET_KEY."
fi

# Docker cannot reach the Apple GPU, so Metal machines run the CPU stack.
case "$GPU_TYPE" in
    nvidia) COMPOSE_FILES="docker-compose.yml,docker-compose.nvidia.yml" ;;
    amd)    COMPOSE_FILES="docker-compose.yml,docker-compose.amd.yml" ;;
    *)      COMPOSE_FILES="docker-compose.yml" ;;
esac

HTTPS_MODE="$(env_get HTTPS_MODE)"
case "$HTTPS_MODE" in
    off) ;;
    self-signed) COMPOSE_FILES="$COMPOSE_FILES,docker-compose.https.yml" ;;
    letsencrypt)
        COMPOSE_FILES="$COMPOSE_FILES,docker-compose.https.yml,docker-compose.letsencrypt.yml"
        missing=""
        [[ -n "$(env_get HTTPS_DOMAIN)" ]] || missing+=" HTTPS_DOMAIN"
        [[ -n "$(env_get DNS_PROVIDER)" ]] || missing+=" DNS_PROVIDER"
        if [[ ! -f "$SCRIPT_DIR/dns.env" ]]; then
            cp "$SCRIPT_DIR/dns.env.example" "$SCRIPT_DIR/dns.env"
            chmod 600 "$SCRIPT_DIR/dns.env" 2>/dev/null || true
            missing+=" dns.env(credentials)"
        elif ! grep -qE '^[A-Za-z_][A-Za-z0-9_]*=.+' "$SCRIPT_DIR/dns.env"; then
            missing+=" dns.env(credentials)"
        fi
        if [[ -n "$missing" ]]; then
            echo "ERROR: HTTPS_MODE=letsencrypt needs:$missing"
            echo "  Set HTTPS_DOMAIN and DNS_PROVIDER in .env and your DNS API token in dns.env"
            echo "  (created from dns.env.example), then run the installer again."
            exit 1
        fi
        ;;
    *)
        echo "ERROR: HTTPS_MODE must be off, self-signed or letsencrypt (got '$HTTPS_MODE')."
        exit 1
        ;;
esac
env_set COMPOSE_PATH_SEPARATOR ","
env_set COMPOSE_FILE "$COMPOSE_FILES"

# --- Ports: move off any port another program is already using ---
# Under WSL the ports are opened on Windows, so ask Windows (including the port
# ranges Windows reserves for Hyper-V/WSL, which Docker cannot bind either).
list_busy_ports() {
    if $IS_WSL && command -v powershell.exe >/dev/null 2>&1; then
        powershell.exe -NoProfile -Command '
            Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue | ForEach-Object { $_.LocalPort }
            netsh interface ipv4 show excludedportrange protocol=tcp | ForEach-Object {
                if ($_ -match "^\s*(\d+)\s+(\d+)") { $a = [int]$matches[1]; $b = [int]$matches[2]; if ($b - $a -lt 5000) { $a..$b } }
            }' 2>/dev/null | tr -d '\r'
    elif [[ "$OS" == "Darwin" ]]; then
        lsof -nP -iTCP -sTCP:LISTEN 2>/dev/null | awk 'NR>1 {print $9}' | sed 's/.*://'
    elif command -v ss >/dev/null 2>&1; then
        ss -Htln 2>/dev/null | awk '{print $4}' | sed 's/.*://'
    else
        netstat -tln 2>/dev/null | awk 'NR>2 {print $4}' | sed 's/.*://'
    fi
}
PROJECT="$(basename "$SCRIPT_DIR" | tr 'A-Z' 'a-z' | tr -cd 'a-z0-9_-')"
BUSY_PORTS="$(list_busy_ports | grep -E '^[0-9]+$' | sort -u || true)"
# Ports held by this stack's own containers are fine to reuse.
OUR_PORTS="$(docker ps --filter "label=com.docker.compose.project=$PROJECT" --format '{{.Ports}}' 2>/dev/null \
    | grep -oE ':[0-9]+->' | tr -d ':>-' | sort -u || true)"
ASSIGNED=""

port_taken() {
    grep -qx "$1" <<< "$ASSIGNED" && return 0
    grep -qx "$1" <<< "$OUR_PORTS" && return 1
    grep -qx "$1" <<< "$BUSY_PORTS"
}
# pick_port KEY candidate... : keep KEY's port if free, else take the first free candidate.
pick_port() {
    local key="$1" cur p; shift
    cur="$(env_get "$key")"
    if [[ -n "$cur" ]] && ! port_taken "$cur"; then
        ASSIGNED+=$'\n'"$cur"; return
    fi
    for p in "$@"; do
        if ! port_taken "$p"; then
            echo "[Ports] $key: port $cur is in use by another program; using $p instead."
            env_set "$key" "$p"
            ASSIGNED+=$'\n'"$p"; return
        fi
    done
    echo "ERROR: no free port for $key (tried $cur $*). Set $key in .env to a free port."
    exit 1
}
pick_port OLLAMA_PORT 11434 11435 11436 11437
pick_port WEBUI_PORT 3000 3001 3002 3080
if [[ "$HTTPS_MODE" != "off" ]]; then
    pick_port HTTPS_PORT 443 8443 9443 10443
    pick_port HTTP_PORT 80 8080 8081 8880
fi
echo "[Config] .env ready ($ENV_FILE)."
echo ""

# --- Step 5b: HTTPS certificates ---
if [[ "$HTTPS_MODE" != "off" ]]; then
    # Names and IPs other devices may use to reach this machine. Under WSL the
    # LAN addresses belong to Windows, so ask Windows for them.
    HOST="$(hostname -s 2>/dev/null || hostname)"
    HOST="$(echo "$HOST" | tr 'A-Z' 'a-z')"
    if $IS_WSL && command -v powershell.exe >/dev/null 2>&1; then
        WIN_HOST="$(powershell.exe -NoProfile -Command '$env:COMPUTERNAME' 2>/dev/null | tr -d '\r' | tr 'A-Z' 'a-z')"
        [[ -n "$WIN_HOST" ]] && HOST="$WIN_HOST"
        HOST_IPS="$(powershell.exe -NoProfile -Command "Get-NetIPAddress -AddressFamily IPv4 -AddressState Preferred | Where-Object { \$_.InterfaceAlias -notmatch 'vEthernet|Loopback|WSL' } | ForEach-Object { \$_.IPAddress }" 2>/dev/null | tr -d '\r' | paste -sd, -)"
    elif [[ "$OS" == "Darwin" ]]; then
        HOST_IPS="$(for i in en0 en1 en2; do ipconfig getifaddr "$i" 2>/dev/null; done | paste -sd, -)"
    else
        HOST_IPS="$(hostname -I 2>/dev/null | tr ' ' '\n' | grep -E '^[0-9.]+$' | paste -sd, -)"
    fi
    CERT_NAMES="localhost,$HOST,$HOST.local,$HOST.lan"
    EXTRA="$(env_get HTTPS_EXTRA_NAMES)"
    [[ -n "$EXTRA" ]] && CERT_NAMES="$CERT_NAMES,$EXTRA"
    bash "$SCRIPT_DIR/scripts/make-certs.sh" "$SCRIPT_DIR/certs" "$CERT_NAMES" "127.0.0.1,${HOST_IPS:-}"
    echo ""
fi

# --- Step 6: Start services ---
echo "[Docker] Starting Ollama + Open WebUI..."
cd "$SCRIPT_DIR"
docker compose up -d --remove-orphans
echo ""

# --- Step 7: Pull models ---
# A model that fails to download shouldn't stop the rest of the setup: the
# portal works, and models can be added from it at any time.
MODELS_OK=true
bash "$SCRIPT_DIR/setup.sh" || {
    code=$?
    [[ $code -eq 2 ]] || exit $code   # 2 = some models failed; anything else is fatal
    MODELS_OK=false
}

# --- Step 8: Summary ---
OLLAMA_PORT="$(grep '^OLLAMA_PORT=' "$ENV_FILE" | cut -d= -f2)"
WEBUI_PORT="$(grep '^WEBUI_PORT=' "$ENV_FILE" | cut -d= -f2)"
FIRST_MODEL="$(grep '^MODELS=' "$ENV_FILE" | cut -d= -f2 | cut -d, -f1)"

echo ""
echo "============================================"
echo "  Setup Complete!"
echo "============================================"
echo ""
HTTPS_PORT="$(env_get HTTPS_PORT)"
PORT_SUFFIX=""; [[ "$HTTPS_PORT" != "443" ]] && PORT_SUFFIX=":$HTTPS_PORT"
echo "  Ollama API:  http://localhost:$OLLAMA_PORT"
case "$HTTPS_MODE" in
    off)         echo "  Open WebUI:  http://localhost:$WEBUI_PORT" ;;
    letsencrypt) echo "  Open WebUI:  https://$(env_get HTTPS_DOMAIN)$PORT_SUFFIX" ;;
    *)
        echo "  Open WebUI:  https://localhost$PORT_SUFFIX  (or https://<this-PC's-IP>$PORT_SUFFIX)"
        echo "  Local CA:    $SCRIPT_DIR/certs/local-ca.crt"
        echo "               Install this on other devices to remove the browser warning."
        ;;
esac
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
if ! $MODELS_OK; then
    echo ""
    echo "  WARNING: some models failed to download (see above). Everything else is set up;"
    echo "  add models from the portal (Admin Panel > Settings > Models) or fix MODELS in .env."
fi
