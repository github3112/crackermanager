#!/usr/bin/env bash
set -euo pipefail

# -------------------------------
# Firecracker VM Manager persi 9
# -------------------------------

KERNEL="./Linux/vmlinux-6.1.141"
ROOTFS="./Linux/ubuntu-24.04.ext4"

ACTION=${1:-}
NAME=${2:-testvm}
SOCKET="$(pwd)/firecracker-${NAME}.socket"
LOG="$(pwd)/firecracker-${NAME}.log"
TAP="tap-${NAME}"
SUBNET_ID=$((RANDOM % 200 + 20))
HOST_IP="172.16.${SUBNET_ID}.1"
GUEST_IP="172.16.${SUBNET_ID}.2"
DHCP_RANGE="172.16.${SUBNET_ID}.2,172.16.${SUBNET_ID}.50"
VM_NET="172.16.${SUBNET_ID}.0/24"

start_vm() {
    echo "🚀 Starting Firecracker VM: $NAME"
    
    # detect host internet iface
    HOST_IFACE=$(ip route | grep '^default' | awk '{print $5}' | head -n1)
    echo "🌐 Host internet interface detected: $HOST_IFACE"
    
    # cleanup leftovers
    echo "🧹 Killing leftover firecracker/dnsmasq/tap for $NAME"
    sudo pkill -f "firecracker.*${SOCKET}" || true
    sudo pkill -f "dnsmasq.*${TAP}" || true
    rm -f "$SOCKET" "$LOG"
    sudo ip link del "$TAP" 2>/dev/null || true
    
    # setup tap
    echo "⚙️  Network: $TAP ($HOST_IP <-> DHCP $DHCP_RANGE)"
    sudo ip tuntap add dev "$TAP" mode tap
    sudo ip addr add "$HOST_IP/24" dev "$TAP"
    sudo ip link set "$TAP" up
    
    # enable NAT
    sudo iptables -t nat -A POSTROUTING -s "$VM_NET" -o "$HOST_IFACE" -j MASQUERADE
    
    # dnsmasq only on TAP
    sudo dnsmasq \
    --interface="$TAP" \
    --bind-dynamic \
    --except-interface=lo \
    --no-hosts \
    --no-resolv \
    --dhcp-range=$DHCP_RANGE,12h \
    --pid-file=/tmp/dnsmasq-$NAME.pid
    
    touch "$LOG"
    chmod 666 "$LOG"
    rm -f "$SOCKET"
    
    echo "📜 Logs: $LOG"
    
    # start firecracker
    sudo firecracker \
    --api-sock "$SOCKET" \
    --log-path "$LOG" \
    --level Info &
    FC_PID=$!
    
    # wait socket
    echo -n "⏳ Waiting for Firecracker API socket..."
    while [ ! -S "$SOCKET" ]; do sleep 0.1; done
    echo " ready"
    
    # configure VM
    curl --unix-socket "$SOCKET" -s -o /dev/null -i \
    -X PUT 'http://localhost/boot-source' \
    -H 'Content-Type: application/json' \
    -d "{
          \"kernel_image_path\": \"$(realpath $KERNEL)\",
          \"boot_args\": \"console=ttyS0 reboot=k panic=1 pci=off\"
    }"
    
    curl --unix-socket "$SOCKET" -s -o /dev/null -i \
    -X PUT 'http://localhost/drives/rootfs' \
    -H 'Content-Type: application/json' \
    -d "{
          \"drive_id\": \"rootfs\",
          \"path_on_host\": \"$(realpath $ROOTFS)\",
          \"is_root_device\": true,
          \"is_read_only\": false
    }"
    
    curl --unix-socket "$SOCKET" -s -o /dev/null -i \
    -X PUT "http://localhost/network-interfaces/eth0" \
    -H 'Content-Type: application/json' \
    -d "{
          \"iface_id\": \"eth0\",
          \"guest_mac\": \"02:FC:00:00:00:01\",
          \"host_dev_name\": \"$TAP\"
    }"

    sleep 1
    # start instance
    curl --unix-socket "$SOCKET" -s -o /dev/null -i \
    -X PUT 'http://localhost/actions' \
    -H 'Content-Type: application/json' \
    -d '{
          "action_type": "InstanceStart"
    }'
    
    echo "✅ VM $NAME started."
    echo "🔌 Attaching to serial console (Ctrl+] to exit)..."
    
    # attach to serial console
    sudo socat -,raw,echo=0 UNIX-CONNECT:$SOCKET
}

stop_vm() {
    echo "🛑 Stopping Firecracker VM: $NAME"
    sudo pkill -f "firecracker.*${SOCKET}" || true
    sudo pkill -f "dnsmasq.*${TAP}" || true
    sudo ip link del "$TAP" 2>/dev/null || true
    rm -f "$SOCKET" "$LOG" /tmp/dnsmasq-$NAME.pid
}

case "$ACTION" in
    start) start_vm ;;
    stop) stop_vm ;;
    *) echo "Usage: $0 {start|stop} <name>"; exit 1 ;;
esac
