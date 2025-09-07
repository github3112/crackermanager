#!/usr/bin/env bash
set -euo pipefail

echo "🔍 Fetching latest Firecracker version..."
release_url="https://github.com/firecracker-microvm/firecracker/releases"
latest=$(basename "$(curl -fsSLI -o /dev/null -w '%{url_effective}' "${release_url}/latest")")

echo "➡ Latest version detected: $latest"

arch=$(uname -m)
echo "  - System arch: $arch"

echo "Downloading Firecracker ${latest}..."
curl -sSL "${release_url}/download/${latest}/firecracker-${latest}-${arch}.tgz" -o firecracker.tgz

echo "Extracting..."
tar xzf firecracker.tgz

echo "Installing to /usr/local/bin"
sudo install -m 0755 "release-${latest}-${arch}/firecracker-${latest}-${arch}" /usr/local/bin/firecracker
sudo install -m 0755 "release-${latest}-${arch}/jailer-${latest}-${arch}" /usr/local/bin/jailer

echo "Cleaning up..."
rm -rf firecracker.tgz "release-${latest}-${arch}-${arch}"

echo "Firecracker installed:"
firecracker --version || echo "(error fetching version - but installation done)"

echo "  => Installed version: $(firecracker --version 2>/dev/null || echo 'unknown')"
