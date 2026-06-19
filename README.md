# Automated WordPress Backup Script

A robust, memory-efficient bash script for backing up WordPress sites. It performs daily database dumps and file compression, uploads them to Google Drive (or any other cloud storage) using `rclone`, handles old backup rotation automatically, and sends SMTP email notifications with logs.

## Features

- **Multi-Site Support**: Easily manage backups for multiple WordPress sites on the same server using separate `.conf` files. A unified wrapper script allows scheduling them all with a single cron job.
- **Memory Efficient**: Uses native `mariadb-dump` and `tar` instead of heavy PHP-based backup plugins, preventing out-of-memory (OOM) crashes on low-RAM servers.
- **Automated Cloud Uploads**: Leverages `rclone` to securely upload backups to Google Drive, AWS S3, Backblaze B2, or any other supported cloud provider.
- **Smart Cleanup**: Only deletes local backup files *after* verifying that the remote upload was successful and file sizes match perfectly.
- **Automated Rotation**: Maintains a rolling window of backups on your cloud storage (e.g., keeps the newest 30 backups and automatically deletes older ones).
- **Email Notifications**: Built-in SMTP support using Python 3 (no heavy `postfix` or `sendmail` setup required). Sends success/failure alerts with the run log directly to your inbox.
- **Interactive Restore Wizard**: Includes a companion `restore.sh` script that lists available Google Drive backups and walks you through restoring your database, files, or both with a few keystrokes.

## Prerequisites

Before running this script, ensure you have the following installed on your server:

1. **rclone**: For uploading to cloud storage.
   ```bash
   sudo apt update
   sudo apt install rclone
   ```
2. **MariaDB/MySQL Client**: For the database dump.
   ```bash
   sudo apt install mariadb-client
   ```
3. **Python 3**: Required *only* if you enable SMTP email notifications. Usually pre-installed on most Linux distributions.

## Setup Instructions

### 1. Configure Cloud Storage (rclone)
Run the `rclone` config wizard to connect to your cloud provider (e.g., Google Drive):
```bash
rclone config
```
* Follow the prompts to create a new remote (press `n`).
* Name the remote (e.g., `gdrive`).
* Select `drive` for Google Drive.
* Follow the OAuth browser authentication steps.

### 2. Download the Scripts
Download all scripts and the configuration template to your server:
```bash
mkdir -p ~/scripts/configs ~/logs ~/backups
cd ~/scripts
curl -O https://raw.githubusercontent.com/mrj0b/wp-backup/main/backup.sh
curl -O https://raw.githubusercontent.com/mrj0b/wp-backup/main/restore.sh
curl -O https://raw.githubusercontent.com/mrj0b/wp-backup/main/run-all-backups.sh
curl -O https://raw.githubusercontent.com/mrj0b/wp-backup/main/site-template.conf
chmod +x *.sh
```

### 3. Create Site Configurations
For each website you want to back up, copy the template and configure it:
```bash
cp ~/scripts/site-template.conf ~/scripts/configs/site1.conf
nano ~/scripts/configs/site1.conf
```

**Key variables to change:**
* **Database Credentials**: `DB_NAME`, `DB_USER`, `DB_PASS`, `DB_HOST`
* `SITE_NAME`: A name used for the backup filenames (no spaces recommended).
* `SITE_PATH`: The absolute path to your WordPress `public` folder.
* `RCLONE_REMOTE`: The name of the remote you created in step 1 (e.g., `gdrive`).
* `REMOTE_FOLDER`: A specific folder on your remote drive for this site (e.g., `backups-site1`).
* `LOCAL_BACKUP_DIR` & `LOG_FILE`: Paths for local storage and logging (default locations use `${SITE_NAME}` to stay organized).

### 4. (Optional) Configure Email Notifications
To receive email alerts, update the SMTP section in the config file:
```bash
ENABLE_EMAIL="true"
SMTP_SERVER="smtp.gmail.com"  # Example for Gmail
SMTP_PORT="587"
SMTP_USER="your-email@gmail.com"
SMTP_PASS="your-app-password" # Use App Passwords, not your real password
EMAIL_FROM="server@yourdomain.com"
EMAIL_TO="you@yourdomain.com"
```

### 5. Test the Script
Run the script manually to ensure everything works by passing your config file:
```bash
~/scripts/backup.sh ~/scripts/configs/site1.conf
```
Check the log file and verify the files appear in your Google Drive.

### 6. Automate with Cron (Multi-Site Support)
Once tested successfully, schedule backups to run automatically using the `run-all-backups.sh` wrapper script. This script automatically finds all `.conf` files in your config directory and runs backups for them sequentially.

Open your crontab:
```bash
crontab -e
```
Add this line to run backups for all configured sites every day at 3:00 AM:
```cron
0 3 * * * /path/to/your/scripts/run-all-backups.sh /path/to/your/scripts/configs/ > /dev/null 2>&1
```

### 7. How to Restore a Backup
If you ever need to restore your site, simply run the interactive restore script and pass the site's configuration file:
```bash
~/scripts/restore.sh ~/scripts/configs/site1.conf
```
The script will connect to your Google Drive, fetch a list of all available backups sorted by date, and ask you:
1. Which date you want to restore.
2. Whether you want to restore the Database, Files (`wp-content`), or Both.

## Backup Structure

The script targets the `wp-content` directory instead of the entire WordPress core. Core WordPress files can always be downloaded from wordpress.org; `wp-content` contains your actual themes, plugins, and uploads.

Files generated per run:
* `mywebsite-db-2023-10-25.sql.gz`
* `mywebsite-files-2023-10-25.tar.gz`

## Important Note on Database Security
While you can specify your password in the `DB_PASS` variable (which is securely kept out of the system process list by exporting it directly in the script), you can still opt to use a `~/.my.cnf` file for absolute maximum security. If you use a `.my.cnf` file, you can leave the database credential variables empty in the `.conf` file.

## License
MIT License. Feel free to use, modify, and distribute.
