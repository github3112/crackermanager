#!/usr/bin/env bash
set -euo pipefail

ROOTFS="$1"
if [ -z "$ROOTFS" ]; then
    echo "Usage: $0 <rootfs.ext4>"
    exit 1
fi

echo "📦 Patching rootfs (v2 with DHCP): $ROOTFS"

MNT_DIR=$(mktemp -d)

# Mount rootfs
sudo mount -o loop "$ROOTFS" "$MNT_DIR"

# Install dhclient + iproute2 + net-tools
echo "⚙️ Installing networking tools inside rootfs"
sudo chroot "$MNT_DIR" bash -c "
    apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y \
        isc-dhcp-client iproute2 net-tools iputils-ping curl
"

# Enable DHCP on eth0 via systemd-networkd
sudo mkdir -p "$MNT_DIR/etc/systemd/network"
cat <<EOF | sudo tee "$MNT_DIR/etc/systemd/network/10-eth0.network"
[Match]
Name=eth0

[Network]
DHCP=yes
EOF

# Enable systemd-networkd inside rootfs
sudo chroot "$MNT_DIR" systemctl enable systemd-networkd

# Unmount
sudo umount "$MNT_DIR"
rmdir "$MNT_DIR"

echo "✅ Rootfs patched. VM will boot and request DHCP lease for eth0 automatically."
