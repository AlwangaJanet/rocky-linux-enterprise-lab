# Project 04: Automated Backups, Systemd Timers, Live LVM Expansion & Diagnostics

## Overview
Implemented and automated online LVM storage expansion, metadata-preserving `tar` backups with 7-day retention, native `systemd` timer scheduling, and system/network health diagnostics on **Rocky Linux 10**.

## Operations & Automation Architecture
- **Live Online LVM Extension (`lvextend -r`, `xfs_growfs`):**
  - Extended `/dev/vg_app/lv_data` live from `12.00 GiB` to `14.00 GiB` (`3584` extents) with `-r` (`--resizefs`), expanding the mounted XFS filesystem at `/srv/app-data` with zero service interruption to `app-web.service`.
  - Automated size guard in `configure_backups_lvm_diag.sh` checks current byte capacity via `lvs --units b` so re-runs are safely idempotent.
- **Metadata-Preserving Archiving & Retention (`tar`, `find`):**
  - Built `/usr/local/sbin/backup-app-data.sh` to archive `www` and `releases` under `/srv/app-data` using `--selinux --acls --xattrs`, ensuring SELinux contexts (`httpd_sys_content_t`) and POSIX ACLs (`bob_auditor:r-x`) survive backup/restore cycles.
  - Enforced `0640` archive permissions inside `0750` `/var/backups/app-data` and automated 7-day pruning (`find ... -mtime +7 -delete`).
- **Scheduled Automation via `systemd` Timers (`app-backup.timer` / `app-backup.service`):**
  - Paired a `Type=oneshot` worker service with a daily `OnCalendar=daily` timer configured with `RandomizedDelaySec=5m` and `Persistent=true` so missed runs execute automatically after a reboot.
- **System, Socket & Process Diagnostics (`ss`, `journalctl`, `ps`):**
  - Verified zero failed `systemd` units (`systemctl --failed`), audited bound sockets (`ss -tulpn` confirming only `sshd` `:22`, `app-web.service` `:8080`, and loopback `chronyd` `:323`), and profiled memory usage (`ps --sort=-%mem`).

## Engineering & Troubleshooting Notes
1. **Offline `tar` Tooling (Minimal ISO):** Installed `tar` from the Rocky Linux 10 Minimal ISO mounted at `/mnt/disc/Minimal` (`dnf --disablerepo="*" --enablerepo="local-minimal" install -y tar`).
2. **Root-Scoped Glob Expansion (`0750` Backup Directory):** Because `/var/backups/app-data` is restricted to `root:root` (`0750`), unprivileged shell wildcards fail prior to `sudo` execution; resolved latest archives inside root-scoped subshells (`ls -1t ... | head -n 1`).
3. **Service Account Advisory (`journalctl -u app-web.service`):** Noted `systemd`'s advisory regarding `User=nobody` (`Special user nobody configured, this is not safe!`), highlighting the best practice of dedicated system service accounts (`useradd -r -s /sbin/nologin`) in hardened deployments.

## Repository Structure
- `scripts/configure_backups_lvm_diag.sh` — Idempotent Bash script that checks/expands `lv_data`, deploys `/usr/local/sbin/backup-app-data.sh`, installs and enables `app-backup.service` + `app-backup.timer`, and verifies SELinux/ACL restore integrity in an isolated `mktemp` directory.
- `outputs/backups_timers_lvm_diag_verification.txt` — Captured verification artifact covering `vgs`/`lvs`/`df -hT`, `systemctl list-timers`, `journalctl -u app-backup.service`, `ss -tulpn`, `systemctl --failed`, and `ps`.

## Usage
    chmod +x scripts/configure_backups_lvm_diag.sh
    sudo ./scripts/configure_backups_lvm_diag.sh
