#!/usr/bin/env bash
set -euo pipefail

VM_ID=${1:-testvm}   # nama VM, default: testvm
BASE_DIR="$(pwd)"
VM_DIR="$BASE_DIR/$VM_ID"
KERNEL="$BASE_DIR/Linux/vmlinux-6.1.141"
ROOTFS="$BASE_DIR/Linux/ubuntu-24.04.ext4"

# 1. Siapkan direktori VM
mkdir -p "$VM_DIR"

# 2. Copy rootfs (biar writable per VM)
cp "$ROOTFS" "$VM_DIR/rootfs.ext4"

# 3. Generate config Firecracker
cat > "$VM_DIR/firecracker.cfg" <<EOF
{
  "boot-source": {
    "kernel_image_path": "$KERNEL",
    "boot_args": "console=ttyS0 reboot=k panic=1 pci=off"
  },
  "drives": [
    {
      "drive_id": "rootfs",
      "path_on_host": "$VM_DIR/rootfs.ext4",
      "is_root_device": true,
      "is_read_only": false
    }
  ]
}
EOF

# 4. Jalankan Firecracker
echo "🚀 Starting Firecracker VM: $VM_ID"
sudo firecracker \
  --api-sock /tmp/firecracker-${VM_ID}.sock \
  --config-file "$VM_DIR/firecracker.cfg"
