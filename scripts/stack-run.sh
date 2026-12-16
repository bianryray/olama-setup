#!/usr/bin/env bash
# Runs inside the OllamaStack WSL distro (as root), launched by start.cmd or the
# boot task. Starts Docker and the stack, then keeps running: WSL stops an idle
# distro, so this process is what keeps the portal up. shutdown.cmd ends it.

set -u
cd "$(dirname "${BASH_SOURCE[0]}")/.."

if [[ -d /run/systemd/system ]]; then
    systemctl start docker
else
    pgrep -x dockerd >/dev/null || (dockerd >/var/log/dockerd.log 2>&1 &)
fi
# Use this distro's own Docker Engine even if Docker Desktop hijacked the default socket.
[[ -x /usr/local/bin/docker ]] && PATH="/usr/local/bin:$PATH"
for _ in $(seq 1 60); do
    docker info >/dev/null 2>&1 && break
    sleep 1
done

docker compose up -d --remove-orphans

exec sleep infinity
