#!/bin/bash
# =============================================================================
# Automated WordPress Restore Script
# =============================================================================
# Interactive script to restore database and/or files from Google Drive backups
# =============================================================================

set -e

# =============================================================================
# CONFIGURATION — Load from file
# =============================================================================

if [[ -z "${1:-}" ]]; then
    echo "Usage: $0 <path-to-config-file>"
    echo "Example: $0 /path/to/site1.conf"
    exit 1
fi

if [[ ! -f "$1" ]]; then
    echo "[ERROR] Configuration file not found: $1"
    exit 1
fi

source "$1"

# Local temp directory for downloading backups before restore
TEMP_RESTORE_DIR="/tmp/wp_restore_${SITE_NAME}"

# =============================================================================
# DO NOT EDIT BELOW THIS LINE
# =============================================================================

echo "========================================="
echo "   WordPress Interactive Restore Tool"
echo "========================================="
echo ""

# 1. Check dependencies
if ! command -v rclone &>/dev/null; then
    echo "[ERROR] rclone is not installed."
    exit 1
fi

if ! command -v mysql &>/dev/null && ! command -v mariadb &>/dev/null; then
    echo "[ERROR] mysql/mariadb client is not installed."
    exit 1
fi

# Use mariadb if available, else mysql
DB_CMD="mariadb"
if ! command -v mariadb &>/dev/null; then
    DB_CMD="mysql"
fi

# 2. Fetch available dates from Google Drive
echo "Fetching available backups from Google Drive..."
# Get list of folders, remove trailing slash, sort descending
AVAILABLE_DATES=$(rclone lsf "${RCLONE_REMOTE}:${REMOTE_FOLDER}" --dirs-only 2>/dev/null | sed 's/\/$//' | sort -r)

if [[ -z "${AVAILABLE_DATES}" ]]; then
    echo "[ERROR] No backups found in ${RCLONE_REMOTE}:${REMOTE_FOLDER}"
    exit 1
fi

# Create array from dates
mapfile -t DATES_ARRAY <<< "${AVAILABLE_DATES}"

# 3. Interactive menu for date selection
echo ""
echo "Available Backups (Newest to Oldest):"
for i in "${!DATES_ARRAY[@]}"; do
    echo "[$((i+1))] ${DATES_ARRAY[$i]}"
done

echo ""
read -r -p "Enter the number of the backup to restore (1-${#DATES_ARRAY[@]}): " DATE_SELECTION

if ! [[ "$DATE_SELECTION" =~ ^[0-9]+$ ]] || (( DATE_SELECTION < 1 || DATE_SELECTION > ${#DATES_ARRAY[@]} )); then
    echo "[ERROR] Invalid selection."
    exit 1
fi

SELECTED_DATE="${DATES_ARRAY[$((DATE_SELECTION-1))]}"
echo "Selected Date: ${SELECTED_DATE}"
echo ""

# 4. Component Selection
echo "What do you want to restore?"
echo "[1] Both Database and Files (wp-content)"
echo "[2] Database Only"
echo "[3] Files (wp-content) Only"
read -r -p "Select option (1-3): " COMPONENT_SELECTION

RESTORE_DB=false
RESTORE_FILES=false

case $COMPONENT_SELECTION in
    1) RESTORE_DB=true; RESTORE_FILES=true ;;
    2) RESTORE_DB=true ;;
    3) RESTORE_FILES=true ;;
    *) echo "[ERROR] Invalid selection."; exit 1 ;;
esac

# 5. Final Confirmation
echo ""
echo "⚠️  WARNING: This will OVERWRITE your current live data! ⚠️"
read -r -p "Are you sure you want to proceed? Type 'YES' to confirm: " CONFIRM
if [[ "$CONFIRM" != "YES" ]]; then
    echo "Restore cancelled."
    exit 0
fi

# Setup temp dir
mkdir -p "${TEMP_RESTORE_DIR}"

# 6. Restore Database
if [[ "$RESTORE_DB" == "true" ]]; then
    echo ""
    echo "--- Restoring Database ---"
    DB_FILE="${SITE_NAME}-db-${SELECTED_DATE}.sql.gz"
    REMOTE_DB_PATH="${RCLONE_REMOTE}:${REMOTE_FOLDER}/${SELECTED_DATE}/${DB_FILE}"
    
    echo "Downloading database from Google Drive..."
    if ! rclone copyto "${REMOTE_DB_PATH}" "${TEMP_RESTORE_DIR}/${DB_FILE}"; then
        echo "[ERROR] Failed to download database backup. Does it exist?"
        exit 1
    fi
    
    echo "Importing database..."
    export MYSQL_PWD="${DB_PASS}"
    gunzip -c "${TEMP_RESTORE_DIR}/${DB_FILE}" | ${DB_CMD} -h "${DB_HOST}" -u "${DB_USER}" "${DB_NAME}"
    unset MYSQL_PWD
    echo "Database restored successfully!"
fi

# 7. Restore Files
if [[ "$RESTORE_FILES" == "true" ]]; then
    echo ""
    echo "--- Restoring Files (wp-content) ---"
    FILES_FILE="${SITE_NAME}-files-${SELECTED_DATE}.tar.gz"
    REMOTE_FILES_PATH="${RCLONE_REMOTE}:${REMOTE_FOLDER}/${SELECTED_DATE}/${FILES_FILE}"
    
    echo "Downloading files from Google Drive..."
    if ! rclone copyto "${REMOTE_FILES_PATH}" "${TEMP_RESTORE_DIR}/${FILES_FILE}"; then
        echo "[ERROR] Failed to download file backup. Does it exist?"
        exit 1
    fi
    
    echo "Extracting files to ${SITE_PATH}..."
    tar -xzf "${TEMP_RESTORE_DIR}/${FILES_FILE}" -C "${SITE_PATH}"
    echo "Files restored successfully!"
fi

# 8. Cleanup
echo ""
echo "Cleaning up temporary files..."
rm -rf "${TEMP_RESTORE_DIR}"

echo ""
echo "✅ RESTORE PROCESS COMPLETED SUCCESSFULLY!"
echo "========================================="
