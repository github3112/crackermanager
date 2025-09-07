#!/bin/bash
set -euxo pipefail

API_SOCKET="/tmp/firecracker.socket"
KERNEL="/opt/firecracker/vmlinux.bin"
ROOTFS="/opt/firecracker/ubuntu-24.04.ext4"
TAP_DEV="tap0"
GUEST_IP="172.16.0.2"
HOST_IP="172.16.0.1"

# Bersihkan sisa socket lama
rm -f $API_SOCKET

# Buat TAP device
ip tuntap add $TAP_DEV mode tap || true
ip addr add $HOST_IP/24 dev $TAP_DEV || true
ip link set $TAP_DEV up

# Enable forwarding + NAT
sysctl -w net.ipv4.ip_forward=1
EXT_IFACE=$(ip route get 8.8.8.8 | awk '{print $5; exit}')
iptables -t nat -A POSTROUTING -s 172.16.0.0/24 -o $EXT_IFACE -j MASQUERADE
iptables -A FORWARD -i $EXT_IFACE -o $TAP_DEV -m state --state RELATED,ESTABLISHED -j ACCEPT
iptables -A FORWARD -i $TAP_DEV -o $EXT_IFACE -j ACCEPT

# Jalankan Firecracker di background
/usr/bin/firecracker --api-sock $API_SOCKET &

# Tunggu socket siap
sleep 1

# Config kernel
curl --unix-socket $API_SOCKET -i   -X PUT 'http://localhost/boot-source'   -H 'Content-Type: application/json'   -d "{
        \"kernel_image_path\": \"$KERNEL\",
        \"boot_args\": \"console=ttyS0 reboot=k panic=1 pci=off\"
      }"

# Config rootfs
curl --unix-socket $API_SOCKET -i   -X PUT 'http://localhost/drives/rootfs'   -H 'Content-Type: application/json'   -d "{
        \"drive_id\": \"rootfs\",
        \"path_on_host\": \"$ROOTFS\",
        \"is_root_device\": true,
        \"is_read_only\": false
      }"

# Config network
curl --unix-socket $API_SOCKET -i   -X PUT 'http://localhost/network-interfaces/eth0'   -H 'Content-Type: application/json'   -d "{
        \"iface_id\": \"eth0\",
        \"guest_mac\": \"02:FC:00:00:00:01\",
        \"host_dev_name\": \"$TAP_DEV\"
      }"

# Start VM
curl --unix-socket $API_SOCKET -i   -X PUT 'http://localhost/actions'   -H 'Content-Type: application/json'   -d '{
        "action_type": "InstanceStart"
      }'

wait
