#!/usr/bin/env bash
set -euo pipefail

ACTION="${1:-}"
VM_NAME="${2:-}"

if [[ -z "$ACTION" || -z "$VM_NAME" ]]; then
    echo "Usage: $0 start <vmname>"
    exit 1
fi

VM_DIR="$(pwd)/$VM_NAME"
KERNEL="$VM_DIR/vmlinux"
ROOTFS="$VM_DIR/rootfs.ext4"
LOG="$VM_DIR/firecracker.log"
SOCK="$VM_DIR/api.socket"

TAP_IF="tap-$VM_NAME"
OCTET=$(( (RANDOM % 200) + 20 ))
SUBNET="172.16.$OCTET"
HOST_IP="$SUBNET.1"
GUEST_IP_START="$SUBNET.2"
GUEST_IP_END="$SUBNET.50"

# Detect host interface with internet
HOST_IF=$(ip route get 1.1.1.1 | awk '{print $5; exit}')

case "$ACTION" in
    start)
        echo "🚀 Starting Firecracker VM: $VM_NAME"
        
        # Prepare dir
        mkdir -p "$VM_DIR"
        
        # Copy kernel & rootfs if not exist
        [[ -f "$KERNEL" ]] || cp ./Linux/vmlinux-6.1.141 "$KERNEL"
        [[ -f "$ROOTFS" ]] || cp ./Linux/ubuntu-24.04.ext4 "$ROOTFS"
        
        # Cleanup leftovers
        sudo pkill -f "firecracker.*$SOCK" || true
        sudo pkill -f "dnsmasq.*$TAP_IF" || true
        sudo ip link del "$TAP_IF" 2>/dev/null || true
        rm -f "$SOCK" "$LOG"
        
        # Setup TAP + NAT
        echo "🌐 Host internet interface detected: $HOST_IF"
        sudo ip tuntap add dev "$TAP_IF" mode tap user "$USER"
        sudo ip addr add "$HOST_IP/24" dev "$TAP_IF"
        sudo ip link set "$TAP_IF" up
        sudo iptables -t nat -A POSTROUTING -s "$SUBNET/24" -o "$HOST_IF" -j MASQUERADE
        echo "⚙️  Starting dnsmasq on $TAP_IF ($HOST_IP -> $GUEST_IP_START,$GUEST_IP_END)"
        sudo dnsmasq \
        --no-daemon \
        --interface=$TAP_IF \
        --bind-interfaces \
        --except-interface=lo \
        --listen-address=$HOST_IP \
        --dhcp-range=$GUEST_IP_START,$GUEST_IP_END,12h \
        --pid-file=/tmp/dnsmasq-$VM_NAME.pid \
        --log-facility=/tmp/dnsmasq-$VM_NAME.log &
        
        touch "$LOG"
        chmod 666 "$LOG"
        # rm -f "$SOCKET"
        
        echo "📜 Logs: $LOG"
        
        # Generate a deterministic unique MAC per VM
        VM_MAC="02:FC:$(printf '%02X' $((RANDOM%256)))":$(printf '%02X' $((RANDOM%256)))":$(printf '%02X' $((RANDOM%256)))":$(printf '%02X' $((RANDOM%256)))
        
        # Create config.json
    cat > "$VM_DIR/config.json" <<EOF
{
  "boot-source": {
    "kernel_image_path": "$KERNEL",
    "boot_args": "console=ttyS0 reboot=k panic=1 pci=off"
  },
  "drives": [{
    "drive_id": "rootfs",
    "path_on_host": "$ROOTFS",
    "is_root_device": true,
    "is_read_only": false
  }],
  "network-interfaces": [{
    "iface_id": "eth0",
    "guest_mac": "$VM_MAC",
    "host_dev_name": "$TAP_IF"
  }]
}
EOF
        
        # Run Firecracker and attach to console
        echo "⚙️  Network: $TAP_IF ($HOST_IP <-> DHCP $GUEST_IP_START-$GUEST_IP_END)"
        echo "📜 Logs: $LOG"
        sudo firecracker --no-api --config-file "$VM_DIR/config.json" --log-path "$LOG"
    ;;
    *)
        echo "Unknown action: $ACTION"
        exit 1
    ;;
esac
