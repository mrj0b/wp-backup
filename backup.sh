#!/bin/bash
# =============================================================================
# Automated WordPress Backup Script
# =============================================================================
# Daily database + file backup → Google Drive
# Deletes local copy after verified upload
# Maintains 30 backups on Google Drive (rotates oldest)
# =============================================================================

set -euo pipefail

# =============================================================================
# CONFIGURATION — Edit these variables
# =============================================================================

# Database Name (Credentials should be in ~/.my.cnf)
DB_NAME="CHANGE_ME"

# General settings
SITE_NAME="mywebsite"

# Site path (wp-content directory will be backed up)
SITE_PATH="/path/to/your/wordpress/public"

# Google Drive rclone remote name (set up via: rclone config)
RCLONE_REMOTE="gdrive"
REMOTE_FOLDER="my-backups"

# Backup settings
MAX_BACKUPS=30
LOCAL_BACKUP_DIR="/path/to/local/backups"
LOG_FILE="/path/to/local/logs/backup.log"

# Email notifications (SMTP)
ENABLE_EMAIL="false"
SMTP_SERVER="smtp.example.com"
SMTP_PORT="587"
SMTP_USER="user@example.com"
SMTP_PASS="password"
EMAIL_FROM="backup@yourdomain.com"
EMAIL_TO="your@email.com"



# =============================================================================
# DO NOT EDIT BELOW THIS LINE
# =============================================================================

DATE=$(date +%Y-%m-%d)
TIMESTAMP=$(date +"%Y-%m-%d %H:%M:%S")

BACKUP_SUBDIR="${LOCAL_BACKUP_DIR}/${DATE}"
DB_FILENAME="${SITE_NAME}-db-${DATE}.sql.gz"
FILES_FILENAME="${SITE_NAME}-files-${DATE}.tar.gz"
REMOTE_PATH="${RCLONE_REMOTE}:${REMOTE_FOLDER}/${DATE}"
ERRORS=0
CURRENT_RUN_LOG=$(mktemp)

# -----------------------------------------------------------------------------
# Logging
# -----------------------------------------------------------------------------
log() {
    echo "[$(date +"%Y-%m-%d %H:%M:%S")] $1" | tee -a "${LOG_FILE}" "${CURRENT_RUN_LOG}"
}

log_error() {
    echo "[$(date +"%Y-%m-%d %H:%M:%S")] [ERROR] $1" | tee -a "${LOG_FILE}" "${CURRENT_RUN_LOG}"
    ERRORS=$((ERRORS + 1))
}

# -----------------------------------------------------------------------------
# Pre-flight checks
# -----------------------------------------------------------------------------
preflight() {
    log "========================================="
    log "Backup started"
    log "========================================="

    # Check rclone is installed
    if ! command -v rclone &>/dev/null; then
        log_error "rclone is not installed. Install it: sudo apt install rclone"
        exit 1
    fi

    # Check mariadb-dump is available
    if ! command -v mariadb-dump &>/dev/null; then
        log_error "mariadb-dump not found. Install mariadb-client."
        exit 1
    fi

    # Check rclone remote is configured
    if ! rclone listremotes | grep -q "^${RCLONE_REMOTE}:$"; then
        log_error "rclone remote '${RCLONE_REMOTE}' not configured. Run: rclone config"
        exit 1
    fi

    # Create directories
    mkdir -p "${BACKUP_SUBDIR}"
    mkdir -p "$(dirname "${LOG_FILE}")"

    log "Backup directory: ${BACKUP_SUBDIR}"
}

# -----------------------------------------------------------------------------
# Database backup
# -----------------------------------------------------------------------------
backup_database() {
    log "Starting database backup: ${DB_NAME}"

    mariadb-dump \
        --single-transaction \
        --quick \
        --routines \
        --triggers \
        --events \
        "${DB_NAME}" | gzip > "${BACKUP_SUBDIR}/${DB_FILENAME}"

    local size
    size=$(du -sh "${BACKUP_SUBDIR}/${DB_FILENAME}" | cut -f1)
    log "Database backup complete: ${DB_FILENAME} (${size})"
}

# -----------------------------------------------------------------------------
# File backup
# -----------------------------------------------------------------------------
backup_files() {
    log "Starting file backup: ${SITE_PATH}/wp-content"

    tar czf "${BACKUP_SUBDIR}/${FILES_FILENAME}" \
        -C "${SITE_PATH}" \
        wp-content

    local size
    size=$(du -sh "${BACKUP_SUBDIR}/${FILES_FILENAME}" | cut -f1)
    log "File backup complete: ${FILES_FILENAME} (${size})"
}

# -----------------------------------------------------------------------------
# Upload to Google Drive
# -----------------------------------------------------------------------------
upload_to_drive() {
    log "Uploading to Google Drive: ${REMOTE_PATH}"

    rclone copy "${BACKUP_SUBDIR}" "${REMOTE_PATH}" \
        --transfers 4 \
        --checkers 4 \
        --log-level INFO \
        --stats-one-line \
        2>&1 | tee -a "${LOG_FILE}" "${CURRENT_RUN_LOG}"
    local rc
    rc=$?

    if [[ $rc -ne 0 ]]; then
        return $rc
    fi

    log "Upload complete"
}

# -----------------------------------------------------------------------------
# Verify upload
# -----------------------------------------------------------------------------
verify_upload() {
    log "Verifying upload..."

    local local_count
    local remote_count

    local_count=$(find "${BACKUP_SUBDIR}" -type f | wc -l)
    remote_count=$(rclone lsf "${REMOTE_PATH}" --files-only 2>/dev/null | wc -l)

    if [[ "${local_count}" -ne "${remote_count}" ]]; then
        log_error "Verification FAILED: local has ${local_count} files, remote has ${remote_count} files"
        return 1
    fi

    # Verify each file size matches
    local verify_ok=true
    for file in "${BACKUP_SUBDIR}"/*; do
        local filename
        filename=$(basename "${file}")
        local local_size
        local_size=$(stat --format="%s" "${file}")
        local remote_size
        remote_size=$(rclone lsf "${REMOTE_PATH}/${filename}" --format "s" 2>/dev/null | tr -d '[:space:]')

        if [[ -z "${remote_size}" ]]; then
            log_error "File not found on remote: ${filename}"
            verify_ok=false
        elif [[ "${local_size}" -ne "${remote_size}" ]]; then
            log_error "Size mismatch for ${filename}: local=${local_size}, remote=${remote_size}"
            verify_ok=false
        fi
    done

    if [[ "${verify_ok}" == "true" ]]; then
        log "Verification PASSED: all ${local_count} files match"
        return 0
    else
        return 1
    fi
}

# -----------------------------------------------------------------------------
# Delete local backup
# -----------------------------------------------------------------------------
cleanup_local() {
    log "Deleting local backup: ${BACKUP_SUBDIR}"
    rm -rf "${BACKUP_SUBDIR}"
    log "Local backup deleted"
}

# -----------------------------------------------------------------------------
# Rotate old backups on Google Drive (keep MAX_BACKUPS)
# -----------------------------------------------------------------------------
rotate_remote() {
    log "Checking backup rotation (max: ${MAX_BACKUPS})"

    local folders
    folders=$(rclone lsf "${RCLONE_REMOTE}:${REMOTE_FOLDER}" --dirs-only 2>/dev/null | sort || true)
    local count
    count=$(echo "${folders}" | grep -c . || true)

    if [[ "${count}" -le "${MAX_BACKUPS}" ]]; then
        log "Rotation not needed: ${count}/${MAX_BACKUPS} backups on Drive"
        return 0
    fi

    local to_delete=$((count - MAX_BACKUPS))
    log "Rotating: deleting ${to_delete} oldest backup(s)"

    echo "${folders}" | head -n "${to_delete}" | while read -r folder; do
        folder=$(echo "${folder}" | tr -d '/')
        log "Deleting old backup: ${folder}"
        rclone purge "${RCLONE_REMOTE}:${REMOTE_FOLDER}/${folder}" 2>&1 | tee -a "${LOG_FILE}" "${CURRENT_RUN_LOG}"
    done

    log "Rotation complete: kept newest ${MAX_BACKUPS} backups"
}

# -----------------------------------------------------------------------------
# Send Email Notification
# -----------------------------------------------------------------------------
send_email() {
    local subject="$1"
    log "Sending email notification to ${EMAIL_TO}..."
    
    python3 -c '
import smtplib, sys
from email.message import EmailMessage

server = sys.argv[1]
port = int(sys.argv[2])
user = sys.argv[3]
password = sys.argv[4]
msg_from = sys.argv[5]
msg_to = sys.argv[6]
subject = sys.argv[7]
body = sys.stdin.read()

msg = EmailMessage()
msg.set_content(body)
msg["Subject"] = subject
msg["From"] = msg_from
msg["To"] = msg_to

try:
    with smtplib.SMTP(server, port) as s:
        s.starttls()
        s.login(user, password)
        s.send_message(msg)
except Exception as e:
    print(f"Failed to send email: {e}")
    sys.exit(1)
' "${SMTP_SERVER}" "${SMTP_PORT}" "${SMTP_USER}" "${SMTP_PASS}" "${EMAIL_FROM}" "${EMAIL_TO}" "${subject}" < "${CURRENT_RUN_LOG}"

    if [[ $? -eq 0 ]]; then
        log "Email notification sent successfully."
    else
        log_error "Failed to send email notification."
    fi
}

# -----------------------------------------------------------------------------
# Summary
# -----------------------------------------------------------------------------
summary() {
    local end_time
    end_time=$(date +"%Y-%m-%d %H:%M:%S")

    log "========================================="
    local subject
    if [[ "${ERRORS}" -gt 0 ]]; then
        log "Backup COMPLETED WITH ${ERRORS} ERROR(S)"
        subject="❌ Backup Failed: ${SITE_NAME} (${DATE})"
    else
        log "Backup COMPLETED SUCCESSFULLY"
        subject="✅ Backup Success: ${SITE_NAME} (${DATE})"
    fi
    log "Started:  ${TIMESTAMP}"
    log "Finished: ${end_time}"
    log "========================================="
    log ""

    if [[ "${ENABLE_EMAIL}" == "true" ]]; then
        send_email "${subject}"
    fi

    rm -f "${CURRENT_RUN_LOG}"
}

# -----------------------------------------------------------------------------
# Main
# -----------------------------------------------------------------------------
main() {
    preflight

    # Step 1: Database backup
    if ! backup_database; then
        log_error "Database backup failed — aborting"
        summary
        exit 1
    fi

    # Step 2: File backup
    if ! backup_files; then
        log_error "File backup failed — aborting"
        summary
        exit 1
    fi

    # Step 3: Upload to Google Drive
    if ! upload_to_drive; then
        log_error "Upload failed — keeping local backup"
        summary
        exit 1
    fi

    # Step 4: Verify upload
    if verify_upload; then
        # Step 5: Delete local (only after verified upload)
        cleanup_local
    else
        log_error "Upload verification failed — keeping local backup for safety"
    fi

    # Step 6: Rotate old backups on Drive
    rotate_remote

    summary
}

main "$@"
