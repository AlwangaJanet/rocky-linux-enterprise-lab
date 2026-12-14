# Project 05: Networking (`nmcli`), Swap Management, `cron` Scheduling & Integrity Auditing

## Overview
Implemented and automated multi-IP network aliasing via NetworkManager, persistent swapfile provisioning with kernel `vm.swappiness` tuning, `cron` job scheduling and access controls, and filesystem/RPM integrity auditing on **Rocky Linux 10**.

## Operations & Automation Architecture
- **NetworkManager Secondary IPv4 Aliasing (`nmcli`, `/etc/hosts`):**
  - Appended secondary static IPv4 address `192.168.63.150/24` onto active profile `ens160` (`+ipv4.addresses`) while preserving the primary DHCP address (`192.168.63.128/24`) and active SSH session.
  - Mapped `app-vip.local` in `/etc/hosts` and verified HTTP reachability (`200 OK`) against `app-web.service` on port `8080`.
- **Swap Provisioning & Kernel Memory Tuning (`dd`, `mkswap`, `swapon`, `sysctl`):**
  - Allocated a contiguous `1024 MiB` `/swapfile` with strict `0600` permissions, SELinux type `swapfile_t`, and persistent `/etc/fstab` mounting alongside the primary LVM swap volume (`/dev/dm-1`).
  - Configured persistent `vm.swappiness = 10` via `/etc/sysctl.d/99-swappiness.conf` to prioritize keeping active application pages in RAM.
- **`cron` Job Scheduling & Access Control (`/etc/cron.d`, `/etc/cron.allow`):**
  - Restricted personal `crontab` creation to `root` and `netadmin` via `/etc/cron.allow` (`0640`).
  - Deployed `/etc/cron.d/sys-health-audit` (`0644`, `root:root`) to log hourly uptime and swap telemetry to `syslog`/`journald`.
- **Security & Package Integrity Auditing (`find`, `rpm -Va`):**
  - Audited `/` (`-xdev`) for unauthorized world-writable files (`0` found) and cataloged all SUID/SGID binaries across `/usr/bin` and `/usr/sbin`.
  - Verified installed system binaries against the RPM cryptographic database (`rpm -Va --nomtime`), confirming only intentional SELinux local policy configuration (`file_contexts.local`) differed from vendor defaults.

## Engineering & Troubleshooting Notes
1. **Minimal ISO `NetworkManager-tui` Installation:** Installed `NetworkManager-tui` offline from the mounted Rocky Linux 10 Minimal ISO (`dnf --disablerepo="*" --enablerepo="local-minimal" install -y NetworkManager-tui`) while keeping `nmcli` as the reproducible automation interface.
2. **Contiguous Swap Allocation:** Used `dd if=/dev/zero` rather than `fallocate` to guarantee hole-free block allocation required by the Linux kernel swap subsystem.

## Repository Structure
- `scripts/configure_net_swap_cron_audit.sh` — Idempotent Bash script configuring the `ens160` secondary IPv4 alias, `/etc/hosts`, `/swapfile`, `vm.swappiness=10`, `/etc/cron.allow`, `/etc/cron.d/sys-health-audit`, and permission counts.
- `outputs/net_swap_cron_audit_verification.txt` — Captured verification log covering `ip -brief`, `curl -I`, `swapon --show`, `sysctl`, `crond`, `find` permission audits, and `rpm -Va`.

## Usage
    chmod +x scripts/configure_net_swap_cron_audit.sh
    sudo ./scripts/configure_net_swap_cron_audit.sh
