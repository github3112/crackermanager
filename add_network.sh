ip addr add 172.16.95.2/24 dev eth0
ip link set eth0 up
ip route add default via 172.16.95.1
echo "nameserver 1.1.1.1" > /etc/resolv.conf
ping 1.1.1.1
