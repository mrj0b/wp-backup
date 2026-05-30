# Automated WordPress Backup Script

A robust, memory-efficient bash script for backing up WordPress sites. It performs daily database dumps and file compression, uploads them to Google Drive (or any other cloud storage) using `rclone`, handles old backup rotation automatically, and sends SMTP email notifications with logs.

## Features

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

### 2. Download and Configure the Scripts
Download both `backup.sh` and `restore.sh` to your server and make them executable:
```bash
mkdir -p ~/scripts ~/logs ~/backups
curl -o ~/scripts/backup.sh https://raw.githubusercontent.com/mrj0b/wp-backup/main/backup.sh
curl -o ~/scripts/restore.sh https://raw.githubusercontent.com/mrj0b/wp-backup/main/restore.sh
chmod +x ~/scripts/*.sh
```

Open the scripts in your preferred editor (like `nano`) and update the `CONFIGURATION` section at the top of both files to match your environment:
```bash
nano ~/scripts/backup.sh
nano ~/scripts/restore.sh
```

**Key variables to change:**
* `DB_NAME`: Your WordPress database name (credentials should be stored in `~/.my.cnf`).
* `SITE_NAME`: A name used for the backup filenames.
* `SITE_PATH`: The absolute path to your WordPress `public` folder.
* `RCLONE_REMOTE`: The name of the remote you created in step 1 (e.g., `gdrive`).
* `LOCAL_BACKUP_DIR` & `LOG_FILE`: Paths for local storage and logging.

### 3. (Optional) Configure Email Notifications
To receive email alerts, update the SMTP section in the script:
```bash
ENABLE_EMAIL="true"
SMTP_SERVER="smtp.gmail.com"  # Example for Gmail
SMTP_PORT="587"
SMTP_USER="your-email@gmail.com"
SMTP_PASS="your-app-password" # Use App Passwords, not your real password
EMAIL_FROM="server@yourdomain.com"
EMAIL_TO="you@yourdomain.com"
```

### 4. Test the Script
Run the script manually to ensure everything works:
```bash
~/scripts/backup.sh
```
Check the log file (`cat ~/logs/backup.log`) and verify the files appear in your Google Drive.

### 5. Automate with Cron
Once tested successfully, schedule it to run automatically every day using `cron`.

Open your crontab:
```bash
crontab -e
```
Add this line to run the backup every day at 3:00 AM:
```cron
0 3 * * * /path/to/your/scripts/backup.sh >> /path/to/your/logs/backup-cron.log 2>&1
```

### 6. How to Restore a Backup
If you ever need to restore your site, simply run the interactive restore script:
```bash
~/scripts/restore.sh
```
The script will connect to your Google Drive, fetch a list of all available backups sorted by date, and ask you:
1. Which date you want to restore.
2. Whether you want to restore the Database, Files (`wp-content`), or Both.

## Backup Structure

The script targets the `wp-content` directory instead of the entire WordPress core. Core WordPress files can always be downloaded from wordpress.org; `wp-content` contains your actual themes, plugins, and uploads.

Files generated per run:
* `mywebsite-db-2023-10-25.sql.gz`
* `mywebsite-files-2023-10-25.tar.gz`

## Important Note on Database Passwords
For maximum security, it is highly recommended to avoid putting your database password directly in the script. Instead, create a `~/.my.cnf` file:
```ini
[client]
user=YOUR_DB_USER
password=YOUR_DB_PASSWORD
```
Run `chmod 600 ~/.my.cnf` to secure it, and you can leave `DB_PASS` empty in the script.

## License
MIT License. Feel free to use, modify, and distribute.
