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
OWN_CLI=/usr/local/lib/ollamastack/docker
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
    # Keep our own copy of the CLI: Docker Desktop can replace /usr/bin/docker with a
    # link to its CLI, which disappears whenever Docker Desktop isn't running.
    if [[ -f /usr/bin/docker && ! -L /usr/bin/docker ]]; then
        sudo install -D -m 755 /usr/bin/docker "$OWN_CLI"
    elif [[ ! -e /usr/bin/docker && -x "$OWN_CLI" ]]; then
        sudo install -m 755 "$OWN_CLI" /usr/bin/docker   # put back a removed Docker Desktop link
    fi
    if ! grep -qs "$OWN_CLI" /usr/local/bin/docker; then
        sudo rm -f /usr/local/bin/docker   # may be a Docker Desktop link: never write through it
        printf '%s\n' '#!/bin/sh' \
            '# OllamaStack: always use this distro'"'"'s own Docker Engine (see install-docker.sh).' \
            "[ -S $PRIVATE_SOCK ] && export DOCKER_HOST=unix://$PRIVATE_SOCK" \
            "[ -x $OWN_CLI ] && exec $OWN_CLI \"\$@\"" \
            'exec /usr/bin/docker "$@"' | sudo tee /usr/local/bin/docker >/dev/null
        sudo chmod 755 /usr/local/bin/docker
    fi
    hash -r
}

# WSL: remove links Docker Desktop's WSL integration left in this distro. They point
# at Docker Desktop's CLI, which looks like an installed Docker but has no engine.
remove_docker_desktop_links() {
    local f
    for f in /usr/bin/docker /usr/local/bin/docker /usr/local/bin/docker-compose \
             /usr/local/bin/docker-credential-desktop.exe /usr/local/bin/com.docker.cli; do
        if [[ -L "$f" ]] && readlink "$f" | grep -q docker-desktop; then
            echo "Removing Docker Desktop link $f"
            sudo rm -f "$f"
        fi
    done
    hash -r
}
IS_WSL=false
grep -qi microsoft /proc/version 2>/dev/null && IS_WSL=true

# Main
if $IS_WSL; then
    remove_docker_desktop_links
    # Only a real Docker Engine in this distro counts (not Docker Desktop's CLI).
    if [[ -x /usr/bin/dockerd ]] && systemctl cat docker.service &>/dev/null; then
        sudo systemctl enable --now docker >/dev/null 2>&1 || true
        setup_private_socket
        echo "Docker Engine is already installed ($(docker --version))."
        exit 0
    fi
elif [[ -x /usr/bin/docker ]] || docker compose version &>/dev/null; then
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
if $IS_WSL; then
    if ! systemctl is-active --quiet docker; then
        echo "ERROR: Docker Engine was installed but isn't running:"
        systemctl status docker --no-pager -l | tail -20 || true
        exit 1
    fi
    setup_private_socket
fi
echo "Docker installed successfully."
