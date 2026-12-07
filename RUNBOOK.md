# Enterprise Technical Runbook: Multi-Tier Linux Web Infrastructure (`v1.0.0-final`)

Dokumen operasional standar industri untuk arsitektur layanan Multi-Tier berbasis **Nginx Reverse Proxy**, **Sandboxed Python Systemd Daemon**, dan **Isolated MariaDB**, lengkap dengan prosedur *Zero-Touch Provisioning*, *CIS Level 1 Hardening*, *File Integrity Monitoring (FIM)*, dan *Disaster Recovery Playbook*.

---

## Bab 1: Ikhtisar Arsitektur & Model Pertahanan Berlapis

### 1.1 Diagram Topologi & Relasi Layanan Multi-Tier
```mermaid
flowchart LR
    Client["External Client / Auditor"] -- "TCP :80 (HTTP) & :22 (SSH Key)" --> FW["Firewalld Public Zone"]
    subgraph Server["Enterprise Linux Node (AlmaLinux 10 / Ubuntu 24.04)"]
        FW --> T1["Tier 1: Nginx Gateway (server_tokens off | Keepalive)"]
        T1 -- "Loopback 127.0.0.1:8000" --> T2["Tier 2: webapp.service (User: webapp | Sandboxed | MTTR < 2s)"]
        T2 -- "Loopback 127.0.0.1:3306" --> T3["Tier 3: MariaDB (bind-address=127.0.0.1 | skip-name-resolve)"]
        FIM["FIM SHA-256 + Cron + Logrotate"] -. "Integrity & Disk Guard" .-> Server
    end
```

### 1.2 Matriks Alokasi Port & Isolasi Jaringan
| Tier | Layanan | Bind Address & Port | Akses Eksternal | Kontrol Keamanan |
| :---: | :--- | :--- | :---: | :--- |
| Administrasi | `sshd.service` | `0.0.0.0:22/tcp` | **Diizinkan (Key-Only)** | Ed25519 Pubkey, `PermitRootLogin no`, Fail2ban |
| Tier 1 (Edge) | `nginx.service` | `0.0.0.0:80/tcp` | **Diizinkan (Publik)** | `firewalld` zona `public`, `server_tokens off`, Custom 503 |
| Tier 2 (App) | `webapp.service` | `127.0.0.1:8000/tcp` | **Diblokir Total** | Loopback only, `ProtectSystem=strict`, `NoNewPrivileges=true` |
| Tier 3 (Data) | `mariadb.service` | `127.0.0.1:3306/tcp` | **Diblokir Total** | `bind-address=127.0.0.1`, `skip-name-resolve=1`, Least-Privilege SQL |

### 1.3 Model Pertahanan Berlapis (Defense-in-Depth)
1. **Perimeter Layer**: Multi-zone `firewalld` memblokir seluruh port kecuali `22/tcp` dan `80/tcp`.
2. **Mandatory Access Control**: SELinux berjalan dalam mode `Enforcing` dengan boolean spesifik `httpd_can_network_connect=on`.
3. **Process Sandboxing**: `webapp.service` berjalan di bawah akun non-login `webapp` (`/sbin/nologin`) dengan pembatasan namespace/syscall (skor `systemd-analyze security` <= 2.5 OK).
4. **Host Integrity**: Baseline SHA-256 (`/var/log/sys_baseline.sha256`) diverifikasi setiap 5 menit via cron `/usr/local/bin/check_integrity.sh`.

---

## Bab 2: Prasyarat Sistem (System Prerequisites)

| Komponen | Spesifikasi Minimum | Rekomendasi Produksi |
| :--- | :--- | :--- |
| **Sistem Operasi** | AlmaLinux / RHEL 10.x atau Ubuntu 24.04 LTS | AlmaLinux 10.3 Minimal Server (Kernel 6.x) |
| **CPU & Memori** | 2 vCPU, 2 GB RAM, 1 GB Swap | 4 vCPU, 4 GB RAM, Swap < 500 MB aktif |
| **Penyimpanan (LVM)** | Minimal 15 GB (`/`, `/var`, `/var/log` terpantau) | Partisi LVM terpisah untuk `/var/log` & `/var/backups` |
| **Jaringan** | Akses repositori paket (`dnf` / `apt`) & NIC statis | Dual-NIC (Management Network + Public Ingress) |

---

## Bab 3: Prosedur Deployment (Clean-Slate Zero-Touch SOP)

### 3.1 Eksekusi One-Liner pada Fresh VM (Standar Penguji)
```bash
git clone <URL_REPO_TIM> /tmp/tbp-deploy && cd /tmp/tbp-deploy && sudo ./scripts/deploy_all.sh --env=production && ./tests/verify_health.sh --full
```

### 3.2 Konfigurasi Kredensial Kustom (`.env`)
Seluruh kredensial dipisahkan dari kode sumber melalui berkas `.env` berizin `0600` (disalin dari `.env.example`):
- `APP_PORT=8000` : Port internal loopback layanan aplikasi Python.
- `DOMAIN_NAME=_` : Nama domain atau wildcard virtual host Nginx.
- `DB_NAME`, `DB_USER`, `DB_PASS` : Kredensial spesifik database aplikasi (bukan akun `root`).

### 3.3 Verifikasi Pasca-Instalasi
Jalankan `./tests/verify_health.sh --full`. Skrip wajib mengembalikan **`STATUS AKHIR: SEHAT (EXIT CODE 0)`**.

---

## Bab 4: SOP Pemeliharaan Berkala (Routine Maintenance)

1. **Rotasi & Retensi Log Otomatis**: Dikelola harian melalui `/etc/logrotate.d/stack` (`daily`, `rotate 30`, `compress`, `create 0640 webapp webapp`). Uji paksa: `sudo logrotate -vf /etc/logrotate.d/stack`.
2. **Backup Database Terenkripsi GPG (AES-256)**:
   - Eksekusi pencadangan: `sudo ./scripts/04_backup_db.sh`
   - Lokasi arsip terenkripsi: `/var/backups/db/mariadb_backup_latest.sql.gpg` (`chmod 0600`).
3. **Pemantauan Kapasitas Disk & Memori**:
   - Periksa utilisasi partisi dan inode: `df -h / /var/log && df -i /var/log`
   - Periksa tekanan memori & swap (< 500 MB): `free -m && vmstat 1 3`
4. **Manajemen Pembaruan Keamanan OS**:
   - RHEL/AlmaLinux: `sudo dnf update --security -y` lalu jalankan ulang `./deploy.sh` untuk memperbarui baseline SHA-256 FIM secara resmi.

---

## Bab 5: Playbook Troubleshooting & Disaster Recovery

### 5.1 Pohon Keputusan Penanganan Insiden (Incident Decision Tree)
- **HTTP 502/503 pada Publik** -> Jalankan `./tests/health_check.sh`:
  - Jika `[2/7] webapp.service` gagal -> Cek `sudo journalctl -u webapp.service -n 30 --no-pager`.
  - Jika `[3/7] Database Socket Ping` gagal -> Jalankan Playbook **5.2 Restore Database Darurat**.
- **Disk `/var/log` Penuh (> 90%)** -> Jalankan Playbook **5.3 Mitigasi Disk Exhaustion**.
- **Muncul `[SECURITY ALERT]` di Syslog** -> Jalankan Playbook **5.4 Penanganan Pelanggaran FIM**.

### 5.2 Playbook A: Prosedur Restore Database Darurat dari Arsip GPG
*Pre-condition*: Berkas `/var/backups/db/mariadb_backup_latest.sql.gpg` tersedia dan `mariadb.service` aktif.
```bash
# 1. Hentikan trafik masuk pada gateway Nginx untuk mencegah korupsi transaksi
sudo systemctl stop nginx

# 2. Ambil kredensial resmi & dekripsi snapshot GPG terakhir
DB_NAME="$(sudo awk -F= '/^DB_NAME=/{print $2}' /etc/webapp/webapp.env)"
DB_PASS="$(sudo awk -F= '/^DB_PASS=/{print $2}' /etc/webapp/webapp.env)"
sudo gpg --batch --yes --pinentry-mode loopback --passphrase "$DB_PASS" --decrypt /var/backups/db/mariadb_backup_latest.sql.gpg > /tmp/restore.sql

# 3. Pulihkan data ke MariaDB lokal & hapus segera berkas plaintext sementara
sudo mariadb "$DB_NAME" < /tmp/restore.sql
rm -f /tmp/restore.sql

# 4. Verifikasi integritas skema & buka kembali trafik gateway Nginx
./tests/verify_db_records.sh && sudo systemctl start nginx
curl -sI http://127.0.0.1/health | grep "200"
```

### 5.3 Playbook B: Mitigasi Disk Penuh & Tekanan Swap/OOM
```bash
sudo logrotate -f /etc/logrotate.d/stack
sudo journalctl --vacuum-size=50M
sudo systemctl restart webapp.service
./tests/verify_health.sh --full
```

### 5.4 Playbook C: Penanganan Pelanggaran Integritas File (FIM Alert)
```bash
# 1. Identifikasi berkas konfigurasi yang berubah secara ilegal
sudo sha256sum -c /var/log/sys_baseline.sha256 || true
sudo journalctl -n 20 --no-pager | grep "SECURITY ALERT"

# 2. Timpa kembali seluruh konfigurasi ke kondisi baku (Golden State) via installer idempoten
cd ~/uk5-multitier && sudo ./scripts/deploy_all.sh --env=production
```

---

## Bab 6: Lampiran Hasil Audit & Riwayat Revisi (Audit Trail)

### 6.1 Ringkasan Kepatuhan Keamanan & Performa
- **CIS & Lynis Hardening Index**: Skor `84` (`0 warnings`), SELinux `Enforcing`, SSH Key-Only.
- **Systemd Security Exposure**: `webapp.service` berada pada kategori aman (`OK`, skor <= 2.5).
- **Nmap External Port Audit (`nmap -p- -sV -T4`)**: Hanya `22/tcp` (OpenSSH) dan `80/tcp` (Nginx) terbuka; `8000/tcp` dan `3306/tcp` terisolasi 100%.
- **ApacheBench Stress Test (`ab -n 5000 -c 100`)**: `0` Failed Requests, Throughput > `500 req/sec`, Mean Latency < `50 ms`.
- **Chaos Resilience**: Backend SIGKILL MTTR `< 2 detik`; Database SIGKILL terkontainisasi via JSON `503` tanpa *stack trace*.

### 6.2 Riwayat Revisi Dokumen
| Versi | Tanggal | Penulis | Deskripsi Perubahan |
| :---: | :---: | :--- | :--- |
| `v0.1.0` | Milestone 1 | Tim Proyek UK5 | Perancangan topologi Multi-Tier, LVM, & pemetaan port |
| `v0.2.0` | Milestone 2 | Tim Proyek UK5 | Otomasi Bash idempoten, Systemd sandboxing, & Nginx `envsubst` |
| `v0.3.0` | Milestone 3 | Tim Proyek UK5 | CIS L1 lockdown, FIM SHA-256, Logrotate, & Chaos Testing |
| `v1.0.0-final` | Pertemuan 15 | Tim Proyek UK5 | Final Handover, Clean-Slate One-Liner, Backup GPG, & Runbook 6 Bab |
