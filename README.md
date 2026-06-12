# 🛡️ Secure Auto-Backup Solution

> Production-ready, automated, and encrypted backup system designed for reliability, security, and zero-maintenance. Built with DevOps and Cybersecurity best practices in mind.

![Bash](https://img.shields.io/badge/Bash-5.x-4EAA25?logo=gnu-bash&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-Compose-2496ED?logo=docker&logoColor=white)
![Security](https://img.shields.io/badge/Security-GPG%20%26%20SHA256-red)
![License](https://img.shields.io/badge/License-MIT-blue)
![Status](https://img.shields.io/badge/Status-Production%20Ready-success)

---

## 📑 Table of Contents

- [Key Features](#-key-features)
- [Architecture](#-architecture)
- [Tech Stack](#-tech-stack)
- [Prerequisites](#-prerequisites)
- [Quick Start](#-quick-start)
- [Configuration](#-configuration)
- [How to Restore](#-how-to-restore)
- [Customization](#-customization)
- [Security Notes](#-security-notes)
- [Troubleshooting](#-troubleshooting)
- [Project Structure](#-project-structure)
- [License](#-license)

---

## 🚀 Key Features

- **📦 Automated Archiving** — Compresses directories using `tar.gz` with relative paths for safe cross-system restoration.
- **🔐 Military-Grade Encryption** — Encrypts backups locally using **GPG (Asymmetric)** *before* any storage or transfer.
- **✅ Integrity Verification** — Generates `SHA-256` checksums for every backup to prevent silent data corruption.
- **🗑️ Secure Cleanup** — Immediately deletes unencrypted source archives to minimize the data exposure window.
- **📢 Multi-Channel Alerting** — Sends structured success/failure notifications via **Telegram Bot** and **SMTP** (Yandex/Gmail).
- **☁️ Cloud-Ready** — Supports seamless uploading to S3-compatible storage (AWS, Yandex Cloud, DigitalOcean).
- **🐳 Containerized & Isolated** — Runs in Docker as a **non-root user** (`backup-user`) with `supercronic` for reliable scheduling.
- **🧹 Retention Policy** — Automatically purges backups older than `N` days to prevent disk exhaustion.

---

## 🏗 Architecture

```mermaid
flowchart TD
    A[📁 Source Data<br/>Read-Only Mount] --> B[📦 tar.gz<br/>Compression]
    B --> C[🔐 GPG Encrypt<br/>Asymmetric]
    C --> D[✅ SHA-256 Checksum]
    D --> E[🗑️ Delete Plaintext]
    E --> F[(💾 Local Disk)]
    E --> G[(☁️ S3 Cloud)]
    F --> H[📢 Telegram / Email]
    G --> H
    H --> I[📋 Structured Logs]
```

### Workflow Summary

```text
1. Validate environment variables (Fail Fast)
2. Archive each source → .tar.gz (with relative paths)
3. Encrypt each archive → .tar.gz.gpg (GPG asymmetric)
4. Generate checksum → .tar.gz.gpg.sha256
5. Delete plaintext archives (security)
6. Upload to S3 (optional)
7. Send alerts via Telegram + Email
8. Purge old backups (retention policy)
9. Exit with code 0 (success) or 1 (failure)
```

---

## 🛠 Tech Stack

| Layer | Technology |
|-------|------------|
| **Core** | Bash 5.x (Strict mode: `set -euo pipefail`) |
| **Security** | GnuPG (GPG), SHA-256 |
| **Orchestration** | Docker, Docker Compose, Supercronic |
| **Integrations** | Telegram Bot API, SMTP (via `curl`), AWS CLI (S3) |

---

## 📋 Prerequisites

Before you begin, ensure you have:

- [x] **Docker** 20.10+ and **Docker Compose** V2
- [x] **Linux user in `docker` group** (`sudo usermod -aG docker $USER`)
- [x] **GPG key pair** generated for encryption
- [x] **Telegram Bot Token** from [@BotFather](https://t.me/BotFather)
- [x] **Email App Password** (NOT your main password)
- [x] *(Optional)* S3-compatible storage credentials

---

## ⚡ Quick Start

### 1. Clone the repository

```bash
git clone https://github.com/TonyGrapes/linux-auto-backup.git
cd linux-auto-backup
```

### 2. Configure your environment

```bash
cp .env.example .env
chmod 600 .env  # 🔒 Secure the file
nano .env       # Edit with your credentials
```

### 3. Run with Docker Compose

```bash
docker compose up -d
```

### 4. Verify it's running

```bash
docker compose ps
docker compose logs -f --tail=20 backup-worker
```

### 5. (Optional) Test manually

```bash
docker compose exec backup-worker /app/backup.sh
```

---

## ⚙️ Configuration

All settings are managed via the `.env` file. See `.env.example` for a complete template.

### Core Settings

| Variable | Description | Example |
|----------|-------------|---------|
| `BACKUP_SOURCES` | Space-separated paths to backup | `/data/app /etc/nginx` |
| `BACKUP_DEST_DIR` | Local directory for encrypted backups | `/app/backups` |
| `BACKUP_RETENTION_DAYS` | Days to keep backups before deletion | `7` |
| `GPG_RECIPIENT` | Email/ID of the GPG public key | `backup@company.com` |

### Telegram Alerts

| Variable | Description | Example |
|----------|-------------|---------|
| `TELEGRAM_BOT_TOKEN` | Token from @BotFather | `123456:ABC-DEF...` |
| `TELEGRAM_CHAT_ID` | Chat ID for notifications | `-100123456789` |

### Email Alerts (SMTP)

| Variable | Description | Example |
|----------|-------------|---------|
| `EMAIL_ALERT_ENABLED` | Enable SMTP alerts | `true` |
| `EMAIL_FROM` | Sender email | `alerts@yandex.ru` |
| `EMAIL_TO` | Recipient email | `admin@company.com` |
| `EMAIL_APP_PASSWORD` | App-specific password | `abcd-efgh-ijkl` |

### S3 Cloud Storage

| Variable | Description | Example |
|----------|-------------|---------|
| `S3_ENABLED` | Enable cloud upload | `true` |
| `S3_ENDPOINT` | S3-compatible endpoint | `https://storage.yandexcloud.net` |
| `S3_BUCKET` | Bucket name | `my-secure-backups` |
| `S3_ACCESS_KEY` | Access key ID | `YCA...` |
| `S3_SECRET_KEY` | Secret access key | `...` |

---

## 🔓 How to Restore

To restore a backup on any machine:

### 1. Copy the encrypted backup and checksum

```bash
scp server:/path/to/backup_20260612.gpg .
scp server:/path/to/backup_20260612.gpg.sha256 .
```

### 2. Verify integrity

```bash
sha256sum -c backup_20260612.gpg.sha256
# Expected: backup_20260612.gpg: OK
```

### 3. Decrypt

```bash
gpg --output backup_20260612.tar.gz --decrypt backup_20260612.gpg
```

### 4. Extract

```bash
tar -xzf backup_20260612.tar.gz -C /restore/target/
```

---

## 🎛️ Customization

### Change the Schedule

Edit `crontab` file:

```crontab
# Every day at 02:00
0 2 * * * /app/backup.sh >> /app/logs/cron_backup.log 2>&1

# Every 6 hours
0 */6 * * * /app/backup.sh >> /app/logs/cron_backup.log 2>&1

# Every Sunday at 03:00
0 3 * * 0 /app/backup.sh >> /app/logs/cron_backup.log 2>&1
```

Then rebuild:

```bash
docker compose up -d --build
```

### Add New Backup Sources

Simply append paths to `BACKUP_SOURCES` in `.env`:

```env
BACKUP_SOURCES="/var/www /etc/nginx /home/user/db.sql /opt/app"
```

---

## 🔒 Security Notes

| Practice | Implementation |
|----------|----------------|
| **Least Privilege** | Container runs as non-root user `backup-user` |
| **Immutable Sources** | Source dirs mounted as Read-Only (`:ro`) |
| **Zero Plaintext Retention** | `.tar.gz` deleted immediately after GPG encryption |
| **Secrets Management** | `.env` excluded from Git; injected at runtime |
| **Integrity Checks** | SHA-256 checksums for every backup |
| **Encrypted at Rest** | All backups encrypted before disk write |

---

## 🐛 Troubleshooting

<details>
<summary><b>GPG Encryption Failed</b></summary>

Ensure the public key for `GPG_RECIPIENT` is available inside the container. Mount your `.gnupg` folder:

```yaml
volumes:
  - ~/.gnupg:/home/backup-user/.gnupg:ro
```
</details>

<details>
<summary><b>Permission Denied on Docker</b></summary>

Add your user to the `docker` group and re-login:

```bash
sudo usermod -aG docker $USER
newgrp docker
```
</details>

<details>
<summary><b>Email Alerts Not Sending</b></summary>

Verify you are using an **App Password**, not your main account password:
- **Yandex:** [passport.yandex.ru → Security → App passwords](https://passport.yandex.ru)
- **Gmail:** [myaccount.google.com → Security → 2-Step Verification → App passwords](https://myaccount.google.com)
</details>

<details>
<summary><b>Container Exits Immediately</b></summary>

Check logs for the root cause:

```bash
docker compose logs --tail=50 backup-worker
```

Common issues: missing `.env` variables, invalid GPG recipient, or network problems.
</details>

---

## 📂 Project Structure

```text
linux-auto-backup/
├── backup.sh              # Main backup script (Bash)
├── crontab                # Cron schedule for supercronic
├── Dockerfile             # Container definition
├── docker-compose.yml     # Orchestration config
├── .env.example           # Template for environment variables
├── .gitignore             # Excludes .env, logs, backups
├── README.md              # This file
├── backups/               # [git-ignored] Encrypted backups
└── logs/                  # [git-ignored] Execution logs
```

---

## 🤝 Contributing

Contributions, issues, and feature requests are welcome!

1. Fork the repository
2. Create your feature branch (`git checkout -b feature/AmazingFeature`)
3. Commit your changes (`git commit -m 'feat: add amazing feature'`)
4. Push to the branch (`git push origin feature/AmazingFeature`)
5. Open a Pull Request

---

## 📜 License

This project is licensed under the MIT License — see the [LICENSE](LICENSE) file for details.

---

<div align="center">

**⭐ If this project helped you, consider giving it a star! ⭐**

Made with ❤️ by [TonyGrapes](https://github.com/TonyGrapes)

</div>