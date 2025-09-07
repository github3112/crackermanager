#!/usr/bin/env bash
set -euxo pipefail

VM_NAME="$1"
VM_DIR="/var/lib/firecracker/${VM_NAME}"
API_SOCKET="/tmp/firecracker-${VM_NAME}.socket"

KERNEL=$(ls "${VM_DIR}"/vmlinux-* | tail -1)
ROOTFS=$(ls "${VM_DIR}"/*.ext4 | tail -1)

# Kill old socket if exists
rm -f "${API_SOCKET}"

# Start Firecracker
firecracker --api-sock "${API_SOCKET}" --no-api --id "${VM_NAME}" &
FC_PID=$!

sleep 1

# Boot source
curl --unix-socket "${API_SOCKET}" -i \
  -X PUT 'http://localhost/boot-source' \
  -H 'Content-Type: application/json' \
  -d "{
        \"kernel_image_path\": \"${KERNEL}\",
        \"boot_args\": \"console=ttyS0 reboot=k panic=1\"
      }"

# RootFS
curl --unix-socket "${API_SOCKET}" -i \
  -X PUT 'http://localhost/drives/rootfs' \
  -H 'Content-Type: application/json' \
  -d "{
        \"drive_id\": \"rootfs\",
        \"path_on_host\": \"${ROOTFS}\",
        \"is_root_device\": true,
        \"is_read_only\": false
      }"

# Start VM
curl --unix-socket "${API_SOCKET}" -i \
  -X PUT 'http://localhost/actions' \
  -H 'Content-Type: application/json' \
  -d '{
        "action_type": "InstanceStart"
      }'

wait ${FC_PID}
