#!/usr/bin/env bash
set -euo pipefail

ACTION="${1:-}"
VM_NAME="${2:-}"

if [[ -z "$ACTION" || -z "$VM_NAME" ]]; then
    echo "Usage: $0 start <vmname> | stop <vmname>"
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

# Function to clean up all resources
cleanup() {
    echo "🧹 Cleaning up old resources for $VM_NAME..."
    sudo pkill -f "firecracker.*$SOCK" || true
    sudo pkill -f "dnsmasq.*$TAP_IF" || true
    
    # Check if the iptables rules exist before trying to delete
    sudo iptables -t nat -C POSTROUTING -o "$HOST_IF" -j MASQUERADE 2>/dev/null && \
        sudo iptables -t nat -D POSTROUTING -o "$HOST_IF" -j MASQUERADE
    sudo iptables -C FORWARD -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null && \
        sudo iptables -D FORWARD -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
    sudo iptables -C FORWARD -i "$TAP_IF" -o "$HOST_IF" -j ACCEPT 2>/dev/null && \
        sudo iptables -D FORWARD -i "$TAP_IF" -o "$HOST_IF" -j ACCEPT

    sudo ip link del "$TAP_IF" 2>/dev/null || true
    rm -f "$SOCK" "$LOG" "$VM_DIR/dnsmasq-$VM_NAME.log"
}

case "$ACTION" in
    start)
        echo "🚀 Starting Firecracker VM: $VM_NAME"
        
        # Prepare dir
        mkdir -p "$VM_DIR"
        
        # Copy kernel & rootfs if not exist
        [[ -f "$KERNEL" ]] || cp ./Linux/vmlinux-6.1.141 "$KERNEL"
        [[ -f "$ROOTFS" ]] || cp ./Linux/ubuntu-24.04.ext4 "$ROOTFS"
        
        # Cleanup any leftovers from previous runs
        cleanup
        
        # Enable IP forwarding on the host
        echo "⚙️ Enabling IP forwarding..."
        sudo sysctl -w net.ipv4.ip_forward=1
        
        # Setup TAP + NAT
        echo "🌐 Host internet interface detected: $HOST_IF"
        sudo ip tuntap add dev "$TAP_IF" mode tap user "$USER"
        sudo ip addr add "$HOST_IP/24" dev "$TAP_IF"
        sudo ip link set "$TAP_IF" up
        
        # Add crucial NAT and FORWARD rules for internet access
        sudo iptables -t nat -A POSTROUTING -o "$HOST_IF" -j MASQUERADE
        sudo iptables -A FORWARD -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
        sudo iptables -A FORWARD -i "$TAP_IF" -o "$HOST_IF" -j ACCEPT
        
        # dnsmasq log file location fixed to be in the VM's directory
        DNSMASQ_LOG="$VM_DIR/dnsmasq-$VM_NAME.log"
        touch "$DNSMASQ_LOG"
        
        echo "⚙️ Starting dnsmasq on $TAP_IF ($HOST_IP -> $GUEST_IP_START,$GUEST_IP_END)"
        sudo dnsmasq \
        --no-daemon \
        --interface=$TAP_IF \
        --bind-interfaces \
        --except-interface=lo \
        --listen-address=$HOST_IP \
        --dhcp-range=$GUEST_IP_START,$GUEST_IP_END,12h \
        --server=8.8.8.8 \
        --pid-file=/tmp/dnsmasq-$VM_NAME.pid \
        --log-facility="$DNSMASQ_LOG" &
        
        touch "$LOG"
        chmod 666 "$LOG"
        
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
    stop)
        cleanup
        echo "🛑 VM $VM_NAME stopped and resources cleaned up."
    ;;
    *)
        echo "Unknown action: $ACTION"
        exit 1
    ;;
esac
