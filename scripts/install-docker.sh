#!/usr/bin/env bash
# Install Docker if not already present.
# Supports: Linux (apt/dnf/pacman), macOS (brew), WSL2 (Docker Engine inside the distro).

set -euo pipefail

# apt mirrors are occasionally mid-sync; retry before giving up.
apt_update() {
    for attempt in 1 2 3; do
        sudo apt-get update -qq && return 0
        echo "apt-get update failed (attempt $attempt/3); retrying in 10s..."
        sleep 10
    done
    return 1
}

install_docker_linux_apt() {
    echo "Installing Docker via apt..."
    apt_update
    sudo apt-get install -y -qq ca-certificates curl gnupg
    sudo install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --yes --dearmor -o /etc/apt/keyrings/docker.gpg 2>/dev/null
    sudo chmod a+r /etc/apt/keyrings/docker.gpg
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
    apt_update
    sudo apt-get install -y -qq docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
    [[ "$(id -u)" -ne 0 ]] && sudo usermod -aG docker "${USER:-$(id -un)}" 2>/dev/null || true
}

install_docker_linux_dnf() {
    echo "Installing Docker via dnf..."
    sudo dnf -y install dnf-plugins-core
    sudo dnf config-manager --add-repo https://download.docker.com/linux/fedora/docker-ce.repo
    sudo dnf -y install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
    sudo systemctl start docker
    sudo systemctl enable docker
    [[ "$(id -u)" -ne 0 ]] && sudo usermod -aG docker "${USER:-$(id -un)}" 2>/dev/null || true
}

install_docker_linux_pacman() {
    echo "Installing Docker via pacman..."
    sudo pacman -Sy --noconfirm docker docker-compose
    sudo systemctl start docker
    sudo systemctl enable docker
    [[ "$(id -u)" -ne 0 ]] && sudo usermod -aG docker "${USER:-$(id -un)}" 2>/dev/null || true
}

install_docker_macos() {
    if command -v brew &>/dev/null; then
        echo "Installing Docker Desktop via Homebrew..."
        brew install --cask docker
        echo ""
        echo "Docker Desktop installed. Please open Docker Desktop from"
        echo "Applications and complete the setup, then re-run this script."
        exit 0
    else
        echo "ERROR: Homebrew is required to install Docker on macOS."
        echo "Install it from https://brew.sh then re-run this script."
        exit 1
    fi
}

# WSL: give this distro's Docker Engine a private socket and make `docker` always
# use it. Docker Desktop's WSL integration can bind-mount its own socket over
# /var/run/docker.sock, which would silently send our commands to Docker Desktop.
PRIVATE_SOCK=/run/ollamastack-docker.sock
setup_private_socket() {
    local dropin=/etc/systemd/system/docker.service.d/ollamastack.conf
    if [[ ! -f "$dropin" ]]; then
        sudo mkdir -p "$(dirname "$dropin")"
        printf '%s\n' "[Service]" "ExecStart=" \
            "ExecStart=/usr/bin/dockerd -H fd:// -H unix://$PRIVATE_SOCK --containerd=/run/containerd/containerd.sock" \
            | sudo tee "$dropin" >/dev/null
        sudo systemctl daemon-reload
        sudo systemctl restart docker
    fi
    if [[ ! -f /usr/local/bin/docker ]]; then
        printf '%s\n' '#!/bin/sh' \
            '# OllamaStack: always use this distro'"'"'s own Docker Engine (see install-docker.sh).' \
            "[ -S $PRIVATE_SOCK ] && export DOCKER_HOST=unix://$PRIVATE_SOCK" \
            'exec /usr/bin/docker "$@"' | sudo tee /usr/local/bin/docker >/dev/null
        sudo chmod 755 /usr/local/bin/docker
    fi
    hash -r
}
IS_WSL=false
grep -qi microsoft /proc/version 2>/dev/null && IS_WSL=true

# Main
if [[ -x /usr/bin/docker ]] || docker compose version &>/dev/null; then
    if $IS_WSL && [[ -x /usr/bin/dockerd ]]; then setup_private_socket; fi
    echo "Docker is already installed ($(docker --version))."
    exit 0
fi

OS="$(uname -s)"

case "$OS" in
    Linux)
        if command -v apt-get &>/dev/null; then
            install_docker_linux_apt
        elif command -v dnf &>/dev/null; then
            install_docker_linux_dnf
        elif command -v pacman &>/dev/null; then
            install_docker_linux_pacman
        else
            echo "ERROR: Unsupported Linux distribution. Install Docker manually:"
            echo "  https://docs.docker.com/engine/install/"
            exit 1
        fi
        ;;
    Darwin)
        install_docker_macos
        ;;
    *)
        echo "ERROR: Unsupported OS ($OS). Use install.ps1 on Windows."
        exit 1
        ;;
esac

# Make sure the daemon is running now and on every boot of this machine/distro.
if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
    sudo systemctl enable --now docker >/dev/null 2>&1 || true
fi
if $IS_WSL; then setup_private_socket; fi
echo "Docker installed successfully."
