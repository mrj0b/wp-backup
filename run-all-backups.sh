#!/bin/bash
# =============================================================================
# Run All WordPress Backups
# =============================================================================
# This script loops through all .conf files in a specified directory
# and runs backup.sh for each of them.
# Perfect for setting up a single cron job for multiple sites.
# =============================================================================

set -e

# The directory where this script and backup.sh are located
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_SCRIPT="${SCRIPT_DIR}/backup.sh"

# Default config directory is 'configs' next to this script
CONFIG_DIR="${1:-${SCRIPT_DIR}/configs}"

if [[ ! -d "${CONFIG_DIR}" ]]; then
    echo "[ERROR] Configuration directory not found: ${CONFIG_DIR}"
    echo "Usage: $0 [path-to-configs-directory]"
    exit 1
fi

# Find all .conf files and run backup
echo "========================================="
echo " Starting Multi-Site Backup Run"
echo " Configuration Directory: ${CONFIG_DIR}"
echo "========================================="

# Count configs
CONFIG_FILES=("${CONFIG_DIR}"/*.conf)

# Check if there are actually any .conf files
if [[ ! -e "${CONFIG_FILES[0]}" ]]; then
    echo "No .conf files found in ${CONFIG_DIR}!"
    exit 0
fi

for config_file in "${CONFIG_FILES[@]}"; do
    echo ""
    echo ">>> Running backup for config: $(basename "${config_file}")"
    # Run the backup script. We don't exit on error so other sites still backup.
    if ! "${BACKUP_SCRIPT}" "${config_file}"; then
        echo "[ERROR] Backup failed for ${config_file}"
    else
        echo "[SUCCESS] Backup completed for ${config_file}"
    fi
done

echo ""
echo "========================================="
echo " Multi-Site Backup Run Finished"
echo "========================================="
