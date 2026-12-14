#!/usr/bin/env bash
# Idempotent Networking (nmcli), Swap, Cron & Security Integrity Audit (Rocky Linux 10)
set -euo pipefail

CONN_NAME="ens160"
ALIAS_IP="192.168.63.150/24"
ALIAS_HOST="app-vip.local"
SWAPFILE="/swapfile"
SWAP_MB=1024

# 1. Safety Guard: Require root privileges
if [[ $EUID -ne 0 ]]; then
  echo "Error: Run as root (sudo $0)" >&2
  exit 1
fi
echo "[OK] Pre-flight root check passed."

# 2. Idempotent Secondary IPv4 Alias via NetworkManager
if ! nmcli -g ipv4.addresses connection show "$CONN_NAME" | grep -q "192.168.63.150/24"; then
  nmcli connection modify "$CONN_NAME" +ipv4.addresses "$ALIAS_IP"
  nmcli connection up "$CONN_NAME" >/dev/null
  echo "[OK] Added secondary IPv4 alias $ALIAS_IP to $CONN_NAME."
else
  echo "[OK] Secondary IPv4 alias $ALIAS_IP already configured on $CONN_NAME."
fi

# 3. Idempotent Local Hostname Mapping (/etc/hosts)
if ! grep -qE "^192\.168\.63\.150[[:space:]]+${ALIAS_HOST}" /etc/hosts; then
  echo "192.168.63.150 ${ALIAS_HOST} app-vip" >> /etc/hosts
  echo "[OK] Added ${ALIAS_HOST} entry to /etc/hosts."
else
  echo "[OK] ${ALIAS_HOST} already present in /etc/hosts."
fi

# 4. Idempotent 1 GiB Swapfile & Persistence (/etc/fstab)
if [[ ! -f "$SWAPFILE" ]]; then
  dd if=/dev/zero of="$SWAPFILE" bs=1M count="$SWAP_MB" status=none
  chmod 0600 "$SWAPFILE"
  mkswap "$SWAPFILE" >/dev/null
  echo "[OK] Created and formatted ${SWAP_MB}MiB $SWAPFILE."
else
  chmod 0600 "$SWAPFILE"
  echo "[OK] $SWAPFILE already exists."
fi

if ! grep -q "^${SWAPFILE}[[:space:]]" /etc/fstab; then
  echo "${SWAPFILE} none swap defaults 0 0" >> /etc/fstab
  systemctl daemon-reload
  echo "[OK] Added $SWAPFILE to /etc/fstab."
else
  echo "[OK] $SWAPFILE already persisted in /etc/fstab."
fi

if ! swapon --show=NAME --noheadings | grep -qx "$SWAPFILE"; then
  swapon "$SWAPFILE"
  echo "[OK] Activated $SWAPFILE."
else
  echo "[OK] $SWAPFILE already active."
fi

# 5. Persistent Kernel Swappiness Tuning
cat << 'SYSCTL' > /etc/sysctl.d/99-swappiness.conf
vm.swappiness = 10
SYSCTL
sysctl -q -p /etc/sysctl.d/99-swappiness.conf
echo "[OK] Applied vm.swappiness=10 via /etc/sysctl.d/99-swappiness.conf."

# 6. Cron Access Control & Hourly Telemetry Job
cat << 'ALLOW' > /etc/cron.allow
root
netadmin
ALLOW
chmod 0640 /etc/cron.allow
chown root:root /etc/cron.allow

cat << 'CRON' > /etc/cron.d/sys-health-audit
SHELL=/bin/bash
PATH=/sbin:/bin:/usr/sbin:/usr/bin
0 * * * * root logger -t sys-health-cron "uptime=$(uptime -p) swap_used=$(free -m | awk '/Swap:/ {print $3}')MB"
CRON
chmod 0644 /etc/cron.d/sys-health-audit
chown root:root /etc/cron.d/sys-health-audit
systemctl enable --now crond >/dev/null
echo "[OK] Configured /etc/cron.allow and /etc/cron.d/sys-health-audit."

# 7. Read-Only Security & Package Integrity Summary
WORLD_WRITABLE_COUNT=$(find / -xdev -type f -perm -0002 2>/dev/null | wc -l)
SUID_SGID_COUNT=$(find /usr/bin /usr/sbin -type f \( -perm -4000 -o -perm -2000 \) 2>/dev/null | wc -l)
echo "[OK] Security Audit Complete: world_writable_files=${WORLD_WRITABLE_COUNT}, suid_sgid_binaries=${SUID_SGID_COUNT}."
