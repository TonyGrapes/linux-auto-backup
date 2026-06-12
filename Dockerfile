FROM debian:bookworm-slim

# === СЛОЙ 1: Установка зависимостей (от root) ===
RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    curl \
    gnupg \
    coreutils \
    awscli \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# === СЛОЙ 2: Установка supercronic (от root) ===
ENV SUPERCRONIC_URL=https://github.com/aptible/supercronic/releases/download/v0.2.29/supercronic-linux-amd64
RUN curl -fsSLO "$SUPERCRONIC_URL" \
    && chmod +x supercronic-linux-amd64 \
    && mv supercronic-linux-amd64 /usr/local/bin/supercronic

# === СЛОЙ 3: Создание пользователя и папок (от root) ===
RUN useradd -m -s /bin/bash backup-user
WORKDIR /app

# === СЛОЙ 4: Копируем файлы (от root) ===
# Ключевой момент: --chown сразу передаёт права backup-user
COPY --chown=backup-user:backup-user backup.sh /app/backup.sh
COPY --chown=backup-user:backup-user crontab /app/crontab

# === СЛОЙ 5: Права на исполнение (от root, пока не поздно) ===
RUN chmod +x /app/backup.sh

# === СЛОЙ 6: Переключаемся на непривилегированного пользователя ===
USER backup-user

# === СЛОЙ 7: Точка входа ===
CMD ["supercronic", "/app/crontab"]