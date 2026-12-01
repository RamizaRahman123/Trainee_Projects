#!/usr/bin/env bash
# One-time workstation setup: Docker Engine + Compose plugin, MicroK8s, Helm addon.
# Reproduces the environment used for this assessment. Run with a sudo-capable user.
# Safe to re-run; steps that are already done are skipped.
set -euo pipefail

echo "== Ubuntu =="; lsb_release -ds 2>/dev/null || grep PRETTY_NAME /etc/os-release

if ! command -v docker >/dev/null; then
  echo "== Installing Docker Engine (official apt repository) =="
  sudo apt-get update
  sudo apt-get install -y ca-certificates curl
  sudo install -m 0755 -d /etc/apt/keyrings
  sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  sudo chmod a+r /etc/apt/keyrings/docker.asc
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] \
https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}") stable" |
    sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
  sudo apt-get update
  sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
fi

if ! snap list microk8s >/dev/null 2>&1; then
  echo "== Installing MicroK8s =="
  sudo snap install microk8s --classic --channel=1.31/stable
fi

echo "== Group membership (log out/in afterwards, or use 'newgrp') =="
sudo usermod -aG docker "$USER"
sudo usermod -aG microk8s "$USER"
mkdir -p ~/.kube && sudo chown -R "$USER" ~/.kube

echo "== MicroK8s addons =="
sudo microk8s status --wait-ready
sudo microk8s enable dns hostpath-storage helm3

echo "== Optional: plain 'kubectl' pointing at MicroK8s =="
sudo microk8s config > ~/.kube/config && chmod 600 ~/.kube/config

echo "== Versions =="
docker --version || sudo docker --version
docker compose version || sudo docker compose version
sudo microk8s version
sudo microk8s kubectl version
sudo microk8s helm3 version
