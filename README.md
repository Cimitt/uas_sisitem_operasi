# UK5 Milestone 2: Enterprise Multi-Tier Architecture & Automated Provisioning

Proyek otomasi infrastruktur *multi-tier* idempoten berbasis Bash (Strict Mode + Error Trapping), Custom Systemd Sandboxed Service, Nginx Reverse Proxy, dan MariaDB Terisolasi.

## Diagram Arsitektur Multi-Tier

```mermaid
flowchart LR
    Client["Public / Admin Client"] -- "HTTP :80" --> Nginx["Tier 1: Nginx Reverse Proxy"]
    Nginx -- "Loopback 127.0.0.1:8000" --> App["Tier 2: Python Backend (webapp.service)"]
    App -- "Loopback 127.0.0.1:3306" --> DB["Tier 3: Isolated MariaDB"]
```

## Struktur Direktori
- `deploy.sh` : Master Idempotent Installer (*zero-intervention*).
- `env.example` : Template variabel lingkungan tanpa kredensial *hardcoded*.
- `app/app.py` : Layanan backend Python terintegrasi MariaDB.
- `systemd/webapp.service` : Unit systemd non-root (`webapp`) dengan *kernel sandboxing*.
- `configs/` : Template dinamis Nginx (`envsubst`) dan konfigurasi isolasi MariaDB.
- `scripts/` : Modul bernomor urut (`01_setup_users.sh`, `02_install_deps.sh`, `03_configure_sec.sh`).
- `tests/health_check.sh` : Pengujian otomatis *smoke test*, *self-healing* (`SIGKILL`), dan *security audit*.

## Cara Menjalankan (Quick Start Satu Baris)

```bash
cp env.example .env && chmod 0600 .env && ./deploy.sh
```

## Verifikasi Idempotensi & Kesehatan Sistem

```bash
./deploy.sh
./tests/health_check.sh
```
