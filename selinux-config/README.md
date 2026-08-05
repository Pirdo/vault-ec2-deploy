# selinux-config

SELinux policy for Vault Enterprise on RHEL 9. Consolidates the policy files and the build/install
scripts in a single place.

## Structure

```
selinux-config/
├── package.sh            # Installs dependencies and runs vault.sh
├── vault.sh              # Builds and installs the SELinux modules
└── policies/
    ├── vault.te          # Main policy (vault_t domain)
    ├── vault.fc          # File contexts — map paths to SELinux types
    ├── vault.if          # Interface — exposes macros for other modules
    └── vault_rhel9_fix.te  # RHEL 9-specific fixes
```

---

## Files

### `package.sh`

Entry point. Responsible for:

1. Installing the build dependencies via `yum` (`policycoreutils-devel`, `setools-console`, `rpm-build`, `selinux-policy-devel`, `selinux-policy-targeted`)
2. Replacing the `#VERSION#` placeholder in `policies/vault.te` with the version set in `HC_VERSION`
3. Calling `vault.sh` to build and install the modules

### `vault.sh`

Runs the full build and install pipeline:

1. Builds `vault.te` -> `vault.pp` via `make`
2. Installs the main module with `semodule -i vault.pp`
3. Generates the man page with `sepolicy manpage`
4. Runs `restorecon` on the Vault directories (`/usr/bin/vault`, `/var/log/vault`, `/opt/vault`, `/etc/vault.d`)
5. Registers port 8201 with `semanage port`
6. Builds and installs `vault_rhel9_fix.te` via `checkmodule` + `semodule_package` + `semodule -i`

Supports the `--update` argument: looks for new AVCs in the audit log since `vault.te` was last modified and offers to add them to the policy via `audit2allow`.

### `policies/vault.te`

Main SELinux policy, HashiCorp upstream. Defines the `vault_t` domain and the base permissions for the Vault process: access to config files, Raft data, logs, systemd sockets and network booleans.

Contains the `#VERSION#` placeholder on the first line (`policy_module(vault, #VERSION#)`), replaced by `package.sh` before the build.

### `policies/vault.fc`

File Context — maps operating-system paths to SELinux types:

| Path                | SELinux type          |
| ------------------- | --------------------- |
| `/usr/bin/vault`    | `vault_exec_t`        |
| `/opt/vault/**`     | `vault_sys_content_t` |
| `/etc/vault.d/**`   | `vault_conf_t`        |
| `/var/log/vault/**` | `vault_log_t`         |

### `policies/vault.if`

SELinux interface — exposes macros for other modules to reference the `vault_t` domain:

- `vault_domtrans`: allows a domain transition into `vault_t`
- `vault_exec`: allows running the Vault binary without a domain transition

### `policies/vault_rhel9_fix.te`

Complementary module with fixes required for RHEL 9. The upstream policy (vault.te) was written for RHEL 7/8 and does not cover RHEL 9-specific behaviors. This module adds:

| Fix | Problem                                                          | Solution                                               |
| --- | --------------------------------------------------------------- | ------------------------------------------------------ |
| 1   | systemd cannot read `vault.env`                                 | `allow init_t vault_conf_t:file { read open getattr }` |
| 1b  | Vault cannot open `/etc/vault.d/`                               | `allow vault_t vault_conf_t:dir { getattr search }`    |
| 1c  | Vault cannot write Raft snapshots in `/opt/vault/data`, including removing (`rmdir`) or finalizing (`rename`) the temp snapshot **directories** (`raft/snapshots/<id>.tmp`) — the latter blocks a follower from finishing a full snapshot restore after catching up from empty | dir/file permissions on `vault_sys_content_t`, incl. `rmdir` and dir-class `rename` |
| 1d  | Vault cannot write to the audit log `/var/log/vault/`           | dir/file permissions on `vault_log_t`                  |
| 2   | Go uses `write()` instead of `sendto()` on the unix_dgram socket | `allow vault_t self:unix_dgram_socket write`           |
| 3   | `sd_notify` fails — systemd socket has type `init_var_run_t` on RHEL 9 | permissions on `init_t` and `init_var_run_t`     |
| 4   | Go runtime cannot read cgroups v2 (`cpu.max`)                   | `allow vault_t cgroup_t:file { read open getattr }`    |
| 5   | Vault cannot write to the rsyslog socket (`syslogd_var_run_t`)  | `allow vault_t syslogd_var_run_t:sock_file write`      |
| 6   | Vault Enterprise extracts CGO libs into `/tmp` at runtime       | full dir/file permissions on `tmp_t`                   |
| 7   | Vault cannot read `/etc/hosts` and `/etc/resolv.conf`           | `allow vault_t net_conf_t:file { getattr read open }`  |
| 8   | Go runtime cannot open a UDP socket for DNS resolution          | `allow vault_t self:udp_socket { create connect ... }` |
| 9   | AWS SDK cannot reach the EC2 instance metadata service (port 80) — breaks the instance-profile credential flow used by automated Raft snapshots to S3 | `allow vault_t http_port_t:tcp_socket name_connect` |

---

## How to run

### Prerequisites

- RHEL 9
- root access
- Vault installed at `/usr/bin/vault` (the script does not install Vault)

### Installation

Run from the repository root:

```bash
sudo bash selinux-config/package.sh
```

To specify a module version other than `0.0.1`:

```bash
sudo HC_VERSION=2.1 bash selinux-config/package.sh
```

### Verification

After installation, confirm that both modules are loaded:

```bash
sudo semodule -lfull | grep vault
```

Expected output:

```
200 vault             pp
200 vault_rhel9_fix   pp
```

### Update the policy with new AVCs

If the audit log records denials (`avc: denied`) after installation, add the missing permissions:

```bash
sudo bash selinux-config/vault.sh --update
```

The script looks for AVCs since `vault.te` was last modified, shows the rules generated by `audit2allow`, and asks whether to add them to the policy before rebuilding.
