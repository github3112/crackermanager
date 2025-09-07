# Firecracker VM dengan systemd (Templated Unit)

Dokumentasi ini menjelaskan cara membuat Firecracker VM otomatis jalan dengan **systemd templated unit**.  
Dengan ini, kamu bisa menjalankan banyak VM sekaligus dengan konfigurasi per-VM di folder terpisah.

---

## 1. Struktur Direktori VM

Buat folder untuk masing-masing VM di:

```
/var/lib/firecracker/
├── vm1/
│   ├── vmlinux-6.1.141
│   ├── ubuntu-24.04.ext4
│   └── (opsional: start.sh custom)
├── vm2/
│   ├── vmlinux-6.1.141
│   ├── debian-12.ext4
```

---

## 2. Script Start VM

Simpan sebagai `/usr/local/bin/start-firecracker-vm.sh`:

```bash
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
```

Lalu beri permission:

```bash
sudo chmod +x /usr/local/bin/start-firecracker-vm.sh
```

---

## 3. systemd Templated Unit

Simpan sebagai `/etc/systemd/system/firecracker@.service`:

```ini
[Unit]
Description=Firecracker MicroVM %i
After=network.target
Wants=network-online.target

[Service]
WorkingDirectory=/var/lib/firecracker/%i
ExecStart=/usr/local/bin/start-firecracker-vm.sh %i
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
```

Reload systemd:

```bash
sudo systemctl daemon-reload
```

---

## 4. Menjalankan VM

Start VM `vm1`:

```bash
sudo systemctl start firecracker@vm1
```

Enable auto-start `vm2`:

```bash
sudo systemctl enable firecracker@vm2
sudo systemctl start firecracker@vm2
```

Cek status:

```bash
systemctl status firecracker@vm1
```

---

## 5. Tips Tambahan

- Gunakan `journalctl -u firecracker@vm1 -f` untuk lihat log VM.
- Pisahkan konfigurasi kernel & rootfs per VM.
- Bisa tambahkan konfigurasi **network interface** sebelum `InstanceStart` di script kalau butuh network.

---

## 6. Stop VM

```bash
sudo systemctl stop firecracker@vm1
```

---

## 7. Autostart Semua VM

Kalau ingin semua VM autostart, enable tiap VM:

```bash
sudo systemctl enable firecracker@vm1
sudo systemctl enable firecracker@vm2
```

---

Dengan setup ini, kamu bisa lebih mudah mengelola banyak Firecracker VM menggunakan systemd.
