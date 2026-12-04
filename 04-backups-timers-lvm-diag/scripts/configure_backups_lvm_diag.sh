#!/usr/bin/env bash
# Idempotent Automated Backups, Systemd Timers, LVM Verification & Diagnostics (Rocky Linux 10)
set -euo pipefail

LV_PATH="/dev/vg_app/lv_data"
TARGET_GB=14
BACKUP_SCRIPT="/usr/local/sbin/backup-app-data.sh"
BACKUP_DIR="/var/backups/app-data"
SOURCE_DIR="/srv/app-data"

# 1. Safety Guard: Require root privileges
if [[ $EUID -ne 0 ]]; then
  echo "Error: Run as root (sudo $0)" >&2
  exit 1
fi
echo "[OK] Pre-flight root check passed."

# 2. Verify Prerequisites (tar & LVM volume)
command -v tar >/dev/null 2>&1 || { echo "Error: tar is not installed." >&2; exit 1; }
lvs "$LV_PATH" >/dev/null 2>&1 || { echo "Error: Logical volume $LV_PATH not found." >&2; exit 1; }

# 3. Idempotent Live LVM Check / Expansion
CURRENT_BYTES=$(lvs --noheadings --units b --nosuffix -o lv_size "$LV_PATH" | tr -d ' ')
TARGET_BYTES=$((TARGET_GB * 1024 * 1024 * 1024))

if (( CURRENT_BYTES < TARGET_BYTES )); then
  lvextend -r -L "${TARGET_GB}G" "$LV_PATH"
  echo "[OK] Extended $LV_PATH online to ${TARGET_GB}GiB."
else
  echo "[OK] $LV_PATH already >= ${TARGET_GB}GiB (no resize needed)."
fi

# 4. Deploy Metadata-Preserving Backup & 7-Day Retention Script
cat << 'BACKUP' > "$BACKUP_SCRIPT"
#!/usr/bin/env bash
set -euo pipefail

BACKUP_DIR="/var/backups/app-data"
SOURCE_DIR="/srv/app-data"
TIMESTAMP=$(date +%Y%m%d-%H%M%S)
ARCHIVE="${BACKUP_DIR}/app-data-${TIMESTAMP}.tar.gz"

mkdir -p "$BACKUP_DIR"
chmod 0750 "$BACKUP_DIR"

tar --selinux --acls --xattrs -czf "$ARCHIVE" -C "$SOURCE_DIR" www releases
chmod 0640 "$ARCHIVE"

# Enforce 7-day retention policy
find "$BACKUP_DIR" -maxdepth 1 -type f -name 'app-data-*.tar.gz' -mtime +7 -delete
echo "Backup completed: $ARCHIVE"
BACKUP

chmod 0750 "$BACKUP_SCRIPT"
echo "[OK] Deployed backup worker script at $BACKUP_SCRIPT."

# 5. Deploy & Enable Systemd Service and Persistent Timer
cat << 'SVC' > /etc/systemd/system/app-backup.service
[Unit]
Description=Metadata-Preserving Backup of /srv/app-data
After=local-fs.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/backup-app-data.sh
SVC

cat << 'TMR' > /etc/systemd/system/app-backup.timer
[Unit]
Description=Daily Backup Timer for /srv/app-data

[Timer]
OnCalendar=daily
RandomizedDelaySec=5m
Persistent=true

[Install]
WantedBy=timers.target
TMR

systemctl daemon-reload
systemctl enable --now app-backup.timer
systemctl start app-backup.service
echo "[OK] Enabled app-backup.timer and executed app-backup.service."

# 6. Automated Restore Integrity Check (SELinux & POSIX ACLs)
TMP_RESTORE=$(mktemp -d)
trap 'rm -rf "$TMP_RESTORE"' EXIT

LATEST_ARCHIVE=$(ls -1t "${BACKUP_DIR}"/app-data-*.tar.gz | head -n 1)
tar --selinux --acls --xattrs -xzf "$LATEST_ARCHIVE" -C "$TMP_RESTORE"

ls -Z "${TMP_RESTORE}/www/index.html" | grep -q "httpd_sys_content_t"
getfacl -p "${TMP_RESTORE}/releases/release-v1.txt" | grep -q "user:bob_auditor:r-x"
echo "[OK] Verified SELinux labels and POSIX ACLs survive archive/restore cycle ($LATEST_ARCHIVE)."
