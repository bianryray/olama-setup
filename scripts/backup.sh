#!/usr/bin/env bash
# Back up Open WebUI's data (accounts, chats, settings, uploads) to a .tgz file.
# Models and cache/ (downloaded helper models) are left out: they are downloaded again.
#
# Usage: scripts/backup.sh [output-file]     (default: ./webui-backup-<date>.tgz)
# Windows: wsl -d OllamaStack -u root --cd <repo folder> -- bash scripts/backup.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
PATH="/usr/local/bin:$PATH"   # the stack's own docker wrapper under WSL

OUT="${1:-webui-backup-$(date +%Y%m%d-%H%M%S).tgz}"
if ! docker info >/dev/null 2>&1; then
    command -v systemctl >/dev/null && systemctl start docker 2>/dev/null || true
    for _ in $(seq 1 20); do docker info >/dev/null 2>&1 && break; sleep 1; done
fi
VOL="$(docker volume ls -q --filter label=com.docker.compose.volume=open_webui_data | head -1)"
if [[ -z "$VOL" ]]; then
    echo "No Open WebUI data volume found; nothing to back up."
    exit 3
fi
OUT_DIR="$(cd "$(dirname "$OUT")" && pwd)"
OUT_NAME="$(basename "$OUT")"
docker run --rm -v "$VOL":/data:ro -v "$OUT_DIR":/backup alpine \
    sh -c 'cd /data && tar czf "/backup/$1" $(ls -A | grep -vx cache)' sh "$OUT_NAME"
echo "Saved $OUT_DIR/$OUT_NAME ($(du -h "$OUT_DIR/$OUT_NAME" | cut -f1))"
