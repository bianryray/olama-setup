#!/usr/bin/env bash
# Install NVIDIA Container Toolkit for Docker GPU support.
# Only runs on Linux. WSL2 uses Windows-side NVIDIA drivers automatically.

set -euo pipefail

GPU_TYPE="${1:-nvidia}"

if [[ "$GPU_TYPE" != "nvidia" ]]; then
    echo "Skipping NVIDIA toolkit install (GPU_TYPE=$GPU_TYPE)."
    exit 0
fi

# Check if already installed
if command -v nvidia-container-toolkit &>/dev/null || dpkg -l nvidia-container-toolkit &>/dev/null 2>&1; then
    echo "NVIDIA Container Toolkit is already installed."
    exit 0
fi

# WSL2: drivers pass through from Windows, no toolkit needed in WSL
if grep -qi microsoft /proc/version 2>/dev/null; then
    if nvidia-smi &>/dev/null; then
        echo "WSL2 detected. NVIDIA drivers are passed through from Windows."
        echo "No additional toolkit installation needed."
        exit 0
    else
        echo "WARNING: nvidia-smi not found in WSL2."
        echo "Ensure NVIDIA drivers are installed on the Windows host."
        echo "Download: https://www.nvidia.com/Download/index.aspx"
        exit 1
    fi
fi

# Linux: install NVIDIA Container Toolkit
OS="$(uname -s)"
if [[ "$OS" != "Linux" ]]; then
    echo "NVIDIA Container Toolkit is only needed on Linux. Skipping."
    exit 0
fi

echo "Installing NVIDIA Container Toolkit..."

if command -v apt-get &>/dev/null; then
    curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey | sudo gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
    curl -s -L https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list | \
        sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' | \
        sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list > /dev/null
    sudo apt-get update -qq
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

# Configure Docker to use NVIDIA runtime
sudo nvidia-ctk runtime configure --runtime=docker
sudo systemctl restart docker

echo "NVIDIA Container Toolkit installed and configured."
