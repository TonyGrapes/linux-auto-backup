#!/usr/bin/env bash
set -euo pipefail  # Жёсткий режим: ошибка = стоп, unset переменная = ошибка, pipe = ошибка

# ==========================================
# 1. Загрузка конфигурации (гибридный режим: хост + Docker)
# ==========================================
if [[ -f .env ]]; then
    # Режим 1: Запуск на хосте (без Docker)
    set -a
    source .env
    set +a
    echo "✅ Конфигурация загружена из .env"
else
    # Режим 2: Запуск в Docker (переменные уже в окружении через env_file)
    echo "ℹ️ Файл .env не найден. Предполагаем, что переменные загружены через окружение Docker."
fi

# ==========================================
# 2. Валидация критических переменных (Fail Fast)
# ==========================================
: "${BACKUP_SOURCES:?❌ BACKUP_SOURCES не задан в .env или окружении}"
: "${BACKUP_DEST_DIR:?❌ BACKUP_DEST_DIR не задан в .env или окружении}"
: "${GPG_RECIPIENT:?❌ GPG_RECIPIENT не задан в .env или окружении}"

# Опциональные, но желательные проверки (если включены соответствующие фичи)
if [[ "${TELEGRAM_ENABLED:-false}" == "true" ]]; then
    : "${TELEGRAM_BOT_TOKEN:?❌ TELEGRAM_BOT_TOKEN не задан, но включен TELEGRAM_ENABLED}"
    : "${TELEGRAM_CHAT_ID:?❌ TELEGRAM_CHAT_ID не задан, но включен TELEGRAM_ENABLED}"
fi

if [[ "${EMAIL_ALERT_ENABLED:-false}" == "true" ]]; then
    : "${EMAIL_FROM:?❌ EMAIL_FROM не задан, но включен EMAIL_ALERT_ENABLED}"
    : "${EMAIL_APP_PASSWORD:?❌ EMAIL_APP_PASSWORD не задан, но включен EMAIL_ALERT_ENABLED}"
fi

if [[ "${S3_ENABLED:-false}" == "true" ]]; then
    : "${S3_ENDPOINT:?❌ S3_ENDPOINT не задан}"
    : "${S3_BUCKET:?❌ S3_BUCKET не задан}"
    : "${S3_ACCESS_KEY:?❌ S3_ACCESS_KEY не задан}"
    : "${S3_SECRET_KEY:?❌ S3_SECRET_KEY не задан}"
fi


echo "✅ Валидация переменных пройдена"

# ==========================================
# 3. Гарантия существования целевой директории
# ==========================================
if [[ ! -d "$BACKUP_DEST_DIR" ]]; then
    echo "📁 Создаю директорию назначения: $BACKUP_DEST_DIR"
    mkdir -p "$BACKUP_DEST_DIR" || { log "ERROR" "❌ Не удалось создать $BACKUP_DEST_DIR"; exit 1; }
fi

# ==========================================
# 4. Функция логирования (DevOps-стандарт)
# ==========================================
LOG_DIR="${LOG_DIR:-./logs}"
mkdir -p "$LOG_DIR"
LOG_FILE="${LOG_DIR}/backup_$(date +%F_%H-%M-%S).log"

log() {
    local level="$1"
    shift
    local timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo "[$timestamp] [$level] $*" | tee -a "$LOG_FILE"
}

# ==========================================
# 5. Архивация + Шифрование + Целостность
# ==========================================
log "INFO" "🚀 Запуск процесса бэкапа..."

# Преобразуем строку путей в массив
IFS=' ' read -r -a SOURCES_ARRAY <<< "$BACKUP_SOURCES"

TIMESTAMP=$(date +%Y%m%d_%H%M%S)

for src in "${SOURCES_ARRAY[@]}"; do
    if [[ ! -e "$src" ]]; then
        log "WARNING" "⚠️ Источник не найден: $src. Пропускаю."
        continue
    fi

    # Безопасное имя для архива (заменяем / на _)
    safe_name=$(echo "$src" | sed 's|/|_|g; s|^_||')
    ARCHIVE_NAME="${BACKUP_DEST_DIR}/${safe_name}_${TIMESTAMP}.tar.gz"
    
    log "INFO" "📦 Архивация: $src → $ARCHIVE_NAME"
    
    # Создаём архив. -C меняет директорию, чтобы в архиве были относительные пути
    if tar -czf "$ARCHIVE_NAME" -C "$(dirname "$src")" "$(basename "$src")"; then
        ARCHIVE_SIZE=$(du -h "$ARCHIVE_NAME" | cut -f1)
        log "INFO" "✅ Архив создан: $ARCHIVE_SIZE"
    else
        log "ERROR" "❌ Ошибка при создании архива: $src"
        exit 1
    fi
done

log "INFO" "🔐 Шифрование архивов GPG..."

for archive in "${BACKUP_DEST_DIR}"/*_"${TIMESTAMP}".tar.gz; do
    [[ -f "$archive" ]] || continue
    
    GPG_FILE="${archive}.gpg"

    gpg --import /app/backup_pub.asc 2>/dev/null || true
    
    # --batch и --trust-model always нужны для автоматизации без вопросов
    if gpg --batch --yes --trust-model always \
           --recipient "${GPG_RECIPIENT}" \
           --output "$GPG_FILE" \
           --encrypt "$archive"; then
        log "INFO" "🔒 Зашифровано: $GPG_FILE"
        
        # Контрольная сумма для проверки целостности после передачи
        sha256sum "$GPG_FILE" > "${GPG_FILE}.sha256"
        log "INFO" "🔗 Хэш сохранён: ${GPG_FILE}.sha256"
        
        # Удаляем незашифрованный оригинал (безопасность прежде всего)
        rm -f "$archive"
        log "INFO" "🗑️ Удалён незашифрованный архив: $(basename "$archive")"
    else
        log "ERROR" "❌ Ошибка шифрования: $archive"
        exit 1
    fi
done

# ==========================================
# 6. Интеграция с Telegram
# ==========================================
send_telegram() {
    local status="$1"
    local msg="$2"

      # Если фича выключена в .env → выходим без ошибки
    [[ "${TELEGRAM_ENABLED:-false}" != "true" ]] && return 0

    # Используем $'...' для правильной интерпретации \n и экранирования
    local text=$'🛡️ <b>Auto-Backup</b>\n\n📊 Статус: <b>'"${status}"$'</b>\n📝 '"${msg}"$'\n⏱ '"$(date '+%H:%M:%S')"
    
    # Экранируем кавычки для JSON
    local safe_msg=$(printf '%s' "$text" | sed 's/"/\\"/g; s/\\$/\\\\/g')
    
    # Добавляем --fail и выводим ошибки для отладки (временно)
    if ! curl -s --fail -X POST "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage" \
         -H "Content-Type: application/json" \
         -d "{\"chat_id\": \"${TELEGRAM_CHAT_ID}\", \"text\": \"${safe_msg}\", \"parse_mode\": \"HTML\"}"; then
        log "WARNING" "⚠️ Ошибка Telegram API (код: $?)"
    fi
}


# ==========================================
# 7. Email-алерты через Яндекс SMTP (curl)
# ==========================================
send_email_alert() {
    local status="$1"
    local msg="$2"
    
    # Если фича выключена в .env → выходим без ошибки
    [[ "${EMAIL_ALERT_ENABLED:-false}" != "true" ]] && return 0
    [[ -z "$EMAIL_APP_PASSWORD" ]] && { log "WARNING" "⚠️ EMAIL_APP_PASSWORD не задан"; return 0; }

    local subject="🛡️ Auto-Backup: ${status} [$(date +%F)]"
    local body="Status: ${status}\nMessage: ${msg}\nTime: $(date '+%Y-%m-%d %H:%M:%S')\nHost: $(hostname)\nLog: $(basename "${LOG_FILE:-no_log}")"

    # Временный файл для заголовков и тела письма
    local tmp_email
    tmp_email=$(mktemp) || { log "ERROR" "❌ Не удалось создать временный файл для email"; return 1; }

    cat > "$tmp_email" <<EOF
From: ${EMAIL_FROM}
To: ${EMAIL_TO}
Subject: ${subject}
Date: $(date -R)
MIME-Version: 1.0
Content-Type: text/plain; charset="utf-8"

$(echo -e "$body")
EOF

    # Отправка через SMTPS. --fail гарантирует exit code != 0 при ошибке
    if curl --silent --fail \
         --url "smtps://smtp.yandex.ru:465" \
         --mail-from "${EMAIL_FROM}" \
         --mail-rcpt "${EMAIL_TO}" \
         --user "${EMAIL_FROM}:${EMAIL_APP_PASSWORD}" \
         --upload-file "$tmp_email" 2>/dev/null; then
        log "INFO" "📧 Email-алерт отправлен на ${EMAIL_TO}"
    else
        log "WARNING" "⚠️ Ошибка отправки email-алерта (SMTP недоступен или неверные данные)"
    fi

    rm -f "$tmp_email"
}

# ==========================================
# 8. Загрузка в S3 (Yandex Cloud compatible)
# ==========================================
upload_to_s3() {
    [[ "${S3_ENABLED:-false}" != "true" ]] && return 0
    
    log "INFO" "☁️ Загрузка в Яндекс.Облако..."
    
    for file in "${BACKUP_DEST_DIR}"/*.gpg; do
        [[ -f "$file" ]] || continue
        
        local s3_key="${S3_PREFIX:-backups}/$(basename "$file")"
        
        # aws cli или s3cmd — выбери один
        if command -v aws &>/dev/null; then
            if AWS_ACCESS_KEY_ID="$S3_ACCESS_KEY" \
               AWS_SECRET_ACCESS_KEY="$S3_SECRET_KEY" \
               aws s3 cp "$file" "s3://${S3_BUCKET}/${s3_key}" \
               --endpoint-url "$S3_ENDPOINT" \
               --region "${S3_REGION:-ru-central1}" \
               --quiet 2>/dev/null; then
                log "INFO" "✅ Загружено в S3: s3://${S3_BUCKET}/${s3_key}"
                # Опционально: удаляем локальную копию после успешной загрузки
                # rm -f "$file" "${file}.sha256"
            else
                log "WARNING" "⚠️ Ошибка загрузки в S3: $file"
            fi
        else
            log "WARNING" "⚠️ aws cli не установлен. Пропускаю S3-загрузку."
            log "INFO" "💡 Установи: pip install awscli или sudo apt install awscli"
        fi
    done
}

# ==========================================
# 9. Гарантия отправки ошибки при любом падении
# ==========================================

trap 'send_telegram "CRITICAL" "💥 Скрипт прерван на строке \$LINENO."; \
      send_email_alert "CRITICAL" "💥 Скрипт прерван на строке \$LINENO."' ERR

# ==========================================
# 10. Безопасная финализация и уведомления
# ==========================================

# Подсчёт файлов БЕЗ риска падения set -e
SUCCESS_COUNT=0
if compgen -G "${BACKUP_DEST_DIR}/*.gpg" > /dev/null 2>&1; then
    SUCCESS_COUNT=$(ls -1q "${BACKUP_DEST_DIR}"/*.gpg | wc -l)
fi

# Уведомления с защитой от падения основного скрипта
send_telegram "SUCCESS" "✅ Бэкап завершён.\n📦 Зашифровано: ${SUCCESS_COUNT}\n📋 Лог: $(basename "${LOG_FILE}")" || log "WARNING" "⚠️ Telegram-алерт не доставлен"
send_email_alert "SUCCESS" "✅ Бэкап завершён. Зашифровано: ${SUCCESS_COUNT}"
upload_to_s3

log "INFO" "🏁 Процесс бэкапа успешно завершён!"

# ==========================================
# 11. Ротация: Удаление старых бэкапов
# ==========================================
if [[ -n "${BACKUP_RETENTION_DAYS:-}" && "$BACKUP_RETENTION_DAYS" -gt 0 ]]; then
    log "INFO" "🧹 Очистка бэкапов старше ${BACKUP_RETENTION_DAYS} дней..."
    
    # Находим и удаляем .gpg и .sha256 файлы
    DELETED_COUNT=$(find "${BACKUP_DEST_DIR}" -type f \( -name "*.gpg" -o -name "*.sha256" \) -mtime +"${BACKUP_RETENTION_DAYS}" -delete -print | wc -l)
    
    if [[ "$DELETED_COUNT" -gt 0 ]]; then
        log "INFO" "✅ Удалено старых файлов: ${DELETED_COUNT}"
    else
        log "INFO" "ℹ️ Старых файлов для удаления не найдено."
    fi
fi

exit 0