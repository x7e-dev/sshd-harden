# sshd-harden

[![CI](https://github.com/x7e-dev/sshd-harden/actions/workflows/ci.yml/badge.svg)](https://github.com/x7e-dev/sshd-harden/actions/workflows/ci.yml)
[![Shell: POSIX sh](https://img.shields.io/badge/shell-POSIX%20sh-green.svg)](#requirements)
[![OpenSSH: 8.0+](https://img.shields.io/badge/OpenSSH-8.0%2B-blue.svg)](#requirements)
[![License: BSD 3-Clause](https://img.shields.io/badge/license-BSD%203--Clause-lightgrey.svg)](LICENSE)

A single-file, strictly POSIX `/bin/sh` tool for hardening the OpenSSH daemon (`sshd`) across **OpenBSD**, **FreeBSD**, **NetBSD**, and **Linux** (Debian, Ubuntu, RHEL, Rocky, AlmaLinux, Fedora, Alpine, Arch, Gentoo).

`sshd-harden` probes your local OpenSSH build for supported options and modern cryptography (including post-quantum hybrid key exchange and host keys), verifies SSH key access before disabling passwords, validates staged files with `sshd -t`, applies changes atomically, and automatically rolls back if anything fails.

> [!WARNING]
> `sshd-harden` disables password and keyboard-interactive authentication. Make sure you have a working SSH public key in `~/.ssh/authorized_keys` before running it live, and always test a new SSH session before closing your current one.

---

## Requirements

- **Shell:** Standard POSIX `/bin/sh` (`dash`, `ash`/BusyBox, OpenBSD `ksh`, `bash`, etc.)
- **OpenSSH:** 8.0+ (`sshd`, `ssh-keygen`, and optionally `ssh -Q`)
- **Privileges:** Root via `doas` or `sudo` for live runs (`--dry-run` works as a regular user)

---

## Installation

### From a cloned repository (recommended)

```sh
git clone https://github.com/x7e-dev/sshd-harden.git
cd sshd-harden

# OpenBSD:
doas install -m 0755 sshd-harden /usr/local/sbin/sshd-harden

# Linux / FreeBSD / NetBSD:
sudo install -m 0755 sshd-harden /usr/local/sbin/sshd-harden
```

### Direct single-file download

```sh
curl -fsSL https://raw.githubusercontent.com/x7e-dev/sshd-harden/main/sshd-harden -o sshd-harden
# Inspect the script before installing:
less sshd-harden

sudo install -m 0755 sshd-harden /usr/local/sbin/sshd-harden
```

Verify the installation:

```sh
sshd-harden --version
```

To uninstall:

```sh
sudo rm -f /usr/local/sbin/sshd-harden
```

---

## Quick Start

### 1. Preview changes with a non-destructive dry run

Inspect the detected platform settings, cryptographic negotiation, unified diff, and host key fingerprints without touching any files:

```sh
# Can be run as a regular user or root:
sshd-harden --dry-run --diff
```

### 2. Apply hardening interactively

```sh
# OpenBSD:
doas sshd-harden

# Linux / FreeBSD / NetBSD:
sudo sshd-harden
```

### 3. Unattended / provisioning usage

Safe for `install.site`, cloud-init, Ansible, or automated images (`-y` skips prompts while still enforcing all lockout safety gates and defaulting to keeping existing host keys):

```sh
# OpenBSD install.site example:
sshd-harden -y --no-regen-keys -g wheel -p 22

# Linux cloud-init / provisioning example:
sudo sshd-harden -y \
  --port 2222 \
  --allow-group sshusers \
  --no-regen-keys \
  --strict-terrapin
```

---

## Supported Platforms & Init Systems

| Platform | Service Manager | Reload / Restart | Notes |
| :--- | :--- | :--- | :--- |
| **OpenBSD** (7.0+) | `rcctl(8)` | `rcctl reload\|restart sshd` | Omits PAM; PF firewall guide included |
| **FreeBSD** (13.0+) | `service(8)` / `rc.d` | `service sshd reload\|restart` | Probes `UsePAM` and `VersionAddendum` |
| **NetBSD** (9.0+) | `/etc/rc.d/sshd` | `/etc/rc.d/sshd reload\|restart` | Strict POSIX `/bin/sh` |
| **Debian / Ubuntu** | `systemd` | `systemctl reload-or-restart ssh` | Handles `ssh.service` & `ssh.socket` activation |
| **RHEL / Rocky / Alma / Fedora** | `systemd` | `systemctl reload-or-restart sshd` | Runs `restorecon -F` for SELinux; kernel FIPS aware |
| **Alpine Linux** | OpenRC (`rc-service`) | `rc-service sshd reload\|restart` | BusyBox `ash` compatible; omits PAM |
| **Arch / Gentoo** | `systemd` or OpenRC | Auto-detected | Supports both init systems |

---

## Command-Line Options

Options that take a value also accept `--option=value` syntax (e.g. `--port=2222`).

| Option | Argument | Description |
| :--- | :--- | :--- |
| `-h`, `--help` | — | Show help message and exit. |
| `-V`, `--version` | — | Print `sshd-harden` version and exit. |
| `-y`, `--yes` | — | Non-interactive mode (assume yes to confirmations; keeps existing host keys unless `--regen-keys` is passed). |
| `-n`, `--dry-run` | — | Generate and validate configuration (`sshd -t`) without modifying live files. |
| `-d`, `--diff` | — | Display a colorized unified diff against the existing `sshd_config`. |
| `-q`, `--quiet` | — | Suppress informational output (warnings and errors still print to stderr). |
| `--no-color` | — | Disable ANSI colors (also honors `NO_COLOR=1` and non-TTY streams). |
| `-c`, `--config` | `PATH` | Target `sshd_config` path (default: `/etc/ssh/sshd_config`). |
| `-p`, `--port` | `PORT` | Set SSH listening port `1`–`65535` (default: preserves effective existing port, or `22`). |
| `-L`, `--listen-address` | `ADDR` | Bind `sshd` to `ADDR` (repeatable; default preserves explicit bindings or binds all interfaces). |
| `-g`, `--allow-group` | `GROUP` | Restrict logins via `AllowGroups` (verified to exist and contain at least one keyed user). |
| `--max-sessions` | `N` | Set `MaxSessions` limit `1`–`100` (default: `5`). |
| `--permit-root-login` | — | Permit key-based root login (`PermitRootLogin prohibit-password`). |
| `--allow-root-only` | — | Permit key-based root login **only** if no regular user has an authorized key. |
| `--allow-tcp-forwarding` | — | Enable TCP port forwarding (`ssh -L` / `-D`). Disabled by default. |
| `--allow-agent-forwarding` | — | Enable SSH agent forwarding (`ssh -A`). Disabled by default. |
| `--strict-terrapin`, `--no-chacha20` | — | Omit `chacha20-poly1305@openssh.com` to eliminate Terrapin risk against unpatched peers. |
| `--compat-kex` | — | Append classical KEX fallbacks (`curve25519-sha256*`, safe-prime DH) after PQ KEX for legacy clients. |
| `--regen-keys` | — | Force regeneration of host keys (ML-DSA-44+Ed25519 if supported, Ed25519, RSA-4096). |
| `--no-regen-keys` | — | Keep existing Ed25519/RSA host keys (still adds missing required or ML-DSA hybrid keys). |
| `--list-backups` | — | List timestamped backups in `/etc/ssh/backups/` and exit. |
| `--rollback` | `[TIMESTAMP]` | Restore `sshd_config` (and matching host keys) from backup (default: latest) and refresh `sshd`. |
| `--firewall-guide` | — | Print OS-specific firewall rate-limiting rules for the active SSH port and exit. |

---

## Safety & Atomicity Architecture

1. **Multi-Stage Lockout Prevention**
   - Scans `getent passwd` (covering local and LDAP/SSSD/NSS users) with `/etc/passwd` and `/home/*` fallbacks for non-comment public keys in `~/.ssh/authorized_keys` (and preserves `authorized_keys2` only if in use).
   - Tracks membership in admin groups (`wheel`, `sudo`, `admin`) and warns if no keyed user can elevate.
   - Refuses to apply `--allow-group` unless the group exists **and** contains at least one keyed user.
   - Detects `AuthorizedKeysCommand` and `/etc/ssh/sshd_config.d/*.conf` drop-ins and warns explicitly (hardened `sshd_config` intentionally omits `Include sshd_config.d/*.conf` so stale cloud-init snippets cannot re-enable passwords).
   - Aborts live runs when no keys exist; requires explicit confirmation or `--allow-root-only` / `--permit-root-login` on root-only hosts.

2. **Temporary Files: RAM-Backed Scratch vs. Same-Filesystem Atomic Staging**
   - **Ephemeral scratch files** (`sshd -t` option probes, `getent passwd` snapshots, dry-run configs, and dry-run dummy keys) automatically use RAM-backed `tmpfs` (`/run` when root or `/dev/shm` on Linux, respecting explicit `$TMPDIR` and falling back to `/tmp` on BSD/macOS) so scratch data stays off persistent storage.
   - **Live replacement files** (staged `sshd_config` and regenerated host keys in a `0700` staging directory) are intentionally staged inside `/etc/ssh` on the **same filesystem** so `mv -f` performs an atomic `rename(2)` rather than a cross-filesystem copy that could leave truncated files on crash or disk-full errors.
   - `umask 077` is enforced globally, backups live in `0700` `/etc/ssh/backups/` (`0600` files), and an `EXIT`/`INT`/`TERM`/`HUP` trap always cleans up every temporary file and directory.

3. **Validation, SELinux & Self-Healing Rollback**
   - Validates the staged config via `sshd -t -f <temp>` before touching `/etc/ssh/sshd_config`, restores SELinux contexts (`restorecon -F`), re-validates the live path, and reloads (or restarts when host keys change) `sshd`.
   - If live validation or the service reload/restart fails, `sshd-harden` automatically restores the previous `sshd_config` and host keys and refreshes the daemon.

---

## Applied Configuration Directives

| Directive | Applied Value | Purpose |
| :--- | :--- | :--- |
| `Port` | *Preserved / CLI / `22`* | Preserves active port via `sshd -T` or applies `-p`. |
| `AddressFamily` | `any` | Allows IPv4 and IPv6. |
| `ListenAddress` | *Preserved / CLI / omitted* | Preserves explicit bindings; omits wildcard pairs (`0.0.0.0` + `::`) so single-stack hosts never fail to bind. |
| `HostKey` | `ssh_host_mldsa44_ed25519_key` *(OpenSSH 10.6+)*, `ssh_host_ed25519_key`, `ssh_host_rsa_key` | Enables modern PQ hybrid, Ed25519, and 4096-bit RSA host keys; excludes DSA and NIST ECDSA. |
| `SyslogFacility` / `LogLevel` / `PrintLastLog` | `AUTH` / `VERBOSE` / `yes` | Logs public key fingerprints on login for audit trails. |
| `LoginGraceTime` / `MaxAuthTries` / `MaxSessions` | `30s` / `3` / `5` *(configurable)* | Curbs slow-loris and brute-force attempts. |
| `PermitRootLogin` | `no` *(or `prohibit-password`)* | Disables direct root login by default. |
| `StrictModes` | `yes` | Enforces strict ownership/permission checks on `~/.ssh`. |
| `AuthenticationMethods` / `PubkeyAuthentication` | `publickey` / `yes` | Enforces public key authentication exclusively. |
| `AuthorizedKeysFile` | `.ssh/authorized_keys` *(+ `authorized_keys2` if found)* | Standard authorized key path without breaking legacy files in active use. |
| `PasswordAuthentication` / `PermitEmptyPasswords` / `KbdInteractiveAuthentication` | `no` | Disables password and keyboard-interactive auth (falls back to `ChallengeResponseAuthentication` on OpenSSH < 8.7). |
| `HostbasedAuthentication` / `IgnoreUserKnownHosts` / `IgnoreRhosts` | `no` / `yes` / `yes` | Disables legacy host-based / `.rhosts` trust. |
| `GSSAPIAuthentication` / `UsePAM` | `no` / `yes` *(probed)* | Included only when compiled into `sshd`. |
| `AllowAgentForwarding` / `AllowTcpForwarding` | `no` *(opt-in `yes`)* | Disabled by default to reduce lateral movement. |
| `AllowStreamLocalForwarding` / `GatewayPorts` / `PermitTunnel` / `X11Forwarding` | `no` | Disables Unix socket, remote bind, tun/tap, and X11 forwarding. |
| `PermitTTY` / `PermitUserEnvironment` / `Compression` / `TCPKeepAlive` | `yes` / `no` / `no` / `no` | Prevents `~/.ssh/environment` injection, compression side channels, and spoofable TCP keepalives. |
| `VersionAddendum` | `none` *(probed)* | Strips OS/package banner suffixes where supported. |
| `ClientAliveInterval` / `ClientAliveCountMax` | `300` / `2` | Drops unresponsive sessions after 10 minutes via encrypted probes. |
| `MaxStartups` / `UseDNS` / `PerSourcePenalties` | `10:30:60` / `no` / `yes` *(probed, 9.8+)* | Throttles unauthenticated floods and skips reverse DNS lookups. |
| `Subsystem sftp` | `internal-sftp -l VERBOSE` | In-process, chroot-safe SFTP with transfer audit logging. |
| `HostKeyAlgorithms` / `KexAlgorithms` / `Ciphers` / `MACs` | *Probed via `ssh -Q`* | Selects strongest supported modern suites (details below). |
| `AllowGroups` | *Optional (`-g`)* | Restricts SSH logins to a validated group. |

---

## Cryptographic Policy

`sshd-harden` queries `ssh -Q` so it only enables algorithms supported by the host's OpenSSH build:

- **Key Exchange (`KexAlgorithms`):** Enforces post-quantum hybrid KEX (`mlkem768x25519-sha256`, `sntrup761x25519-sha512`, `sntrup761x25519-sha512@openssh.com`) exclusively by default when supported to prevent harvest-now-decrypt-later downgrades. Pass `--compat-kex` to append classical `curve25519-sha256*` and 4096/8192-bit safe-prime DH (`group16`/`group18`) for legacy clients (OpenSSH < 8.5).
- **Host Keys (`HostKeyAlgorithms`):** Prioritizes ML-DSA-44+Ed25519 (`ssh-mldsa44-ed25519` on OpenSSH 10.6+ or `ssh-mldsa44-ed25519@openssh.com` on 10.4–10.5), followed by `ssh-ed25519`, `rsa-sha2-512`, and `rsa-sha2-256`. Missing ML-DSA hybrid keys are added automatically without touching existing Ed25519/RSA keys. Falls back to `ssh -Q sig` on OpenSSH 8.0–8.6.
- **Ciphers:** AEAD-first with `aes256-gcm@openssh.com` ahead of `chacha20-poly1305@openssh.com` (AES-GCM is immune to Terrapin `CVE-2023-48795` even with unpatched peers and uses AES-NI), then `aes128-gcm` and AES-CTR. ChaCha20 is omitted under `--strict-terrapin` or Linux kernel FIPS mode.
- **MACs:** Encrypt-then-MAC (`hmac-sha2-512-etm@openssh.com`, `hmac-sha2-256-etm@openssh.com`, `umac-128-etm@openssh.com`) only, omitting UMAC under FIPS mode.
- **Excluded:** DSA, NIST ECDSA, SHA-1 `ssh-rsa`, CBC/RC4/3DES ciphers, and non-EtM / MD5 / SHA-1 MACs.

---

## Rollback & Firewall Guidance

```sh
# List available timestamped backups:
sudo sshd-harden --list-backups

# Roll back to the latest backup (or pass a specific YYYYMMDD-HHMMSS timestamp):
sudo sshd-harden --rollback
sudo sshd-harden --rollback 20261205-231500

# Print OS-specific firewall rate-limiting rules (PF, NPF/blocklistd, nftables/fail2ban):
sshd-harden --firewall-guide
```

---

## Testing & Repository Structure

```text
sshd-harden/
├── .github/workflows/ci.yml   # ShellCheck (POSIX sh), dash/BusyBox/bash checks & test suite
├── tests/test_sshd_harden.sh  # Unit and non-destructive CLI test suite
├── sshd-harden                # Standalone POSIX OpenSSH daemon hardening tool
├── LICENSE                    # BSD 3-Clause License
└── README.md
```

Run the test suite locally:

```sh
sh tests/test_sshd_harden.sh
```

---

## License

BSD 3-Clause License. See [LICENSE](LICENSE).
