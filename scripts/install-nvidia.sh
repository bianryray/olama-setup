#!/usr/bin/env bash
# Install NVIDIA Container Toolkit for Docker GPU support.
# Linux and WSL2 (in WSL the driver comes from Windows; only the toolkit is installed here).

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

GPU_TYPE="${1:-nvidia}"

if [[ "$GPU_TYPE" != "nvidia" ]]; then
    echo "Skipping NVIDIA toolkit install (GPU_TYPE=$GPU_TYPE)."
    exit 0
fi

# In WSL2 the GPU driver comes from Windows; it must be visible before going on.
if grep -qi microsoft /proc/version 2>/dev/null && ! nvidia-smi &>/dev/null; then
    echo "WARNING: nvidia-smi not found in WSL2."
    echo "Ensure NVIDIA drivers are installed on the Windows host."
    echo "Download: https://www.nvidia.com/Download/index.aspx"
    exit 1
fi

configure_docker_runtime() {
    # Registers the nvidia runtime with Docker; harmless to repeat.
    if ! grep -q nvidia /etc/docker/daemon.json 2>/dev/null; then
        sudo nvidia-ctk runtime configure --runtime=docker >/dev/null
        if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
            if ! systemctl cat docker.service &>/dev/null; then
                echo "ERROR: Docker Engine isn't installed in this system (no docker.service)."
                exit 1
            fi
            sudo systemctl restart docker
        fi
    fi
}

# Check if already installed
if command -v nvidia-ctk &>/dev/null; then
    echo "NVIDIA Container Toolkit is already installed."
    configure_docker_runtime
    exit 0
fi

# Linux: install NVIDIA Container Toolkit
OS="$(uname -s)"
if [[ "$OS" != "Linux" ]]; then
    echo "NVIDIA Container Toolkit is only needed on Linux. Skipping."
    exit 0
fi

echo "Installing NVIDIA Container Toolkit..."

if command -v apt-get &>/dev/null; then
    curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey | sudo gpg --yes --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
    curl -s -L https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list | \
        sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' | \
        sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list > /dev/null
    apt_update
    sudo apt-get install -y -qq nvidia-container-toolkit
elif command -v dnf &>/dev/null; then
    curl -s -L https://nvidia.github.io/libnvidia-container/stable/rpm/nvidia-container-toolkit.repo | \
        sudo tee /etc/yum.repos.d/nvidia-container-toolkit.repo > /dev/null
    sudo dnf install -y nvidia-container-toolkit
else
    echo "ERROR: Unsupported package manager. Install NVIDIA Container Toolkit manually:"
    echo "  https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/install-guide.html"
    exit 1
fi

configure_docker_runtime

echo "NVIDIA Container Toolkit installed and configured."
