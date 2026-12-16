#!/usr/bin/env bash
# Ollama GPU Setup - Linux / macOS uninstaller.
# Removes the containers, images and volumes (models, accounts, chats) and the
# generated .env / certs. Docker and the NVIDIA toolkit stay installed, since
# other programs may use them. On Windows use uninstall.cmd instead.
#
# Usage: ./uninstall.sh [--yes]
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

if [[ "${1:-}" != "--yes" ]]; then
    echo "This permanently deletes the stack's containers, images, models, accounts and chats,"
    echo "plus .env and certs/ in this folder. Docker itself stays installed."
    read -r -p "Type 'uninstall' to continue: " ANSWER
    [[ "$ANSWER" == "uninstall" ]] || { echo "Cancelled. Nothing was changed."; exit 0; }
fi

if [[ -f .env ]]; then
    docker compose down --volumes --rmi all --remove-orphans || echo "WARNING: docker compose down failed"
else
    echo "No .env found; removing containers by name."
    docker rm -f ollama open-webui traefik 2>/dev/null || true
fi
rm -rf .env certs
echo "Uninstalled. Docker and the NVIDIA toolkit were kept (remove them with your package manager)."
[[ -f dns.env ]] && echo "Kept dns.env (your DNS API token): delete it yourself if no longer needed."
exit 0
