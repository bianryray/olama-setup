#!/usr/bin/env bash
# Install Docker if not already present.
# Supports: Linux (apt/dnf/pacman), macOS (brew), WSL2 (verify Docker Desktop).

set -euo pipefail

install_docker_linux_apt() {
    echo "Installing Docker via apt..."
    sudo apt-get update -qq
    sudo apt-get install -y -qq ca-certificates curl gnupg
    sudo install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg 2>/dev/null
    sudo chmod a+r /etc/apt/keyrings/docker.gpg
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
    sudo apt-get update -qq
    sudo apt-get install -y -qq docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
    sudo usermod -aG docker "$USER" 2>/dev/null || true
}

install_docker_linux_dnf() {
    echo "Installing Docker via dnf..."
    sudo dnf -y install dnf-plugins-core
    sudo dnf config-manager --add-repo https://download.docker.com/linux/fedora/docker-ce.repo
    sudo dnf -y install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
    sudo systemctl start docker
    sudo systemctl enable docker
    sudo usermod -aG docker "$USER" 2>/dev/null || true
}

install_docker_linux_pacman() {
    echo "Installing Docker via pacman..."
    sudo pacman -Sy --noconfirm docker docker-compose
    sudo systemctl start docker
    sudo systemctl enable docker
    sudo usermod -aG docker "$USER" 2>/dev/null || true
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

check_wsl2_docker() {
    if docker info &>/dev/null; then
        echo "Docker Desktop detected in WSL2."
        return 0
    else
        echo "ERROR: Docker Desktop is not running or WSL2 integration is not enabled."
        echo ""
        echo "Please ensure:"
        echo "  1. Docker Desktop is installed on Windows"
        echo "  2. Docker Desktop is running"
        echo "  3. Settings > Resources > WSL Integration is enabled for this distro"
        echo ""
        echo "Download Docker Desktop: https://www.docker.com/products/docker-desktop/"
        exit 1
    fi
}

# Main
if docker compose version &>/dev/null; then
    echo "Docker is already installed ($(docker --version))."
    exit 0
fi

OS="$(uname -s)"

# Detect WSL2
if grep -qi microsoft /proc/version 2>/dev/null; then
    check_wsl2_docker
    exit 0
fi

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

echo "Docker installed successfully."
