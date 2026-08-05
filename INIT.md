# Vault Enterprise — Cluster Initialization & Unseal (PGP)

One-time bring-up of a Vault cluster using **PGP-protected** unseal keys and root token, followed by
enabling **automated snapshots to S3**. Each unseal key share is encrypted to a different operator's
GPG key, so no single person can unseal alone.

**Where this fits:** provision (Terraform) → install (`ansible-external/` or `ansible-linux/`) →
**init + unseal (this guide)** → DR replication (`DR.md`).

## Prerequisites

- Vault installed and **running but sealed** on the nodes (the service sits in `activating`).
- The `vault` CLI available, with the environment pointed at the **active** node:
  ```bash
  export VAULT_ADDR="https://127.0.0.1:8200"   # on the node, or a tunnel from your workstation
  export VAULT_SKIP_VERIFY=true                 # local self-signed cert; or set VAULT_CACERT
  ```
- `gpg` (GnuPG 2.x) on the workstation where keys are generated/decrypted.
- One key-share holder per person. This guide uses **5 holders** (threshold **3**):
  Alice, Gabriel, Bob, Josh, Natie.

---

## 1. Create the GPG keypairs (run once per holder)

Each holder gets their own keypair. Example for **Alice** — repeat for every holder, changing
`Name-Real`, `Name-Comment`, `Name-Email` and `Passphrase`:

```bash
cat > alice_key.conf << EOF
%echo Generating a basic OpenPGP key for Alice
Key-Type: 1
Key-Length: 4096
Subkey-Type: 1
Subkey-Length: 4096
Name-Real: Alice
Name-Comment: Alice is a Vault PGP user
Name-Email: alice@example.com
Expire-Date: 1
Passphrase: recede-yard-unwilling-shrouded
%commit
%echo done
EOF

gpg --full-gen-key --batch alice_key.conf

# Export the PUBLIC key — this is what Vault uses at init time
gpg --output alice_key.pub --export alice@example.com
```

Repeat so you end up with the five public keys:

| Holder  | Public key file   | Email               |
| ------- | ----------------- | ------------------- |
| Alice   | `alice_key.pub`   | alice@example.com   |
| Gabriel | `gabriel_key.pub` | gabriel@example.com |
| Bob     | `bob_key.pub`     | bob@example.com     |
| Josh    | `josh_key.pub`    | josh@example.com    |
| Natie   | `natie_key.pub`   | natie@example.com   |

> **Notes**
> - `Expire-Date: 1` means the key expires in **1 day** — fine for a lab/simulation; use a longer
>   value (e.g. `2y`) or `0` (never) for real use.
> - Each holder keeps their **private key + passphrase** secret. Only the `*.pub` files are shared
>   with whoever runs `vault operator init`.

---

## 2. Initialize the cluster with PGP

### 2.1 Before you init — check every node and find the leader

On a **brand-new** Raft cluster **no node is initialized and there is no leader yet** — `init` creates
the cluster and makes the node you run it on the first leader. So the goal here is not to "pick" a
leader, but to make sure a cluster **doesn't already exist** and to know which node will become the
leader (running `init` on the wrong node is exactly what breaks the join — see the warning below).

Check the state of **every** node (reach each through the bastion):

```bash
export VAULT_ADDR="https://127.0.0.1:8200"; export VAULT_SKIP_VERIFY=true
vault status        # look at: Initialized, HA Mode, Leader Address
```

- **All nodes `Initialized: false`** → fresh cluster. Pick **one** node and init it there (2.2); it
  becomes the leader.
- **Any node `Initialized: true`** → the cluster **already exists**. Do **NOT** run `init` again —
  find the active leader (below) and only unseal + join the remaining nodes (Step 3).

Identify the active/leader node (the `/sys/leader` endpoint needs no auth):

```bash
# on any node — even while sealed, the address fields are populated once a leader exists:
curl -sk https://127.0.0.1:8200/v1/sys/leader | python3 -m json.tool
#   "is_self": true                         -> THIS node is the leader
#   "leader_address": "https://<ip>:8200"   -> which node is the leader

# or, once unsealed, from the active node:
vault status                       # HA Mode: active  (standby = follower)
vault operator raft list-peers     # lists every node and marks the leader
```

> ⚠️ **This is the mistake to avoid.** If you run `init` on node X while the real leader is node Y,
> you create a second, empty single-node cluster on X. The other nodes point their `retry_join` at
> the real cluster, so unsealing them returns **`Vault is not initialized`** — they never joined the
> empty cluster you made. Always confirm the state of all nodes first, init **one**, and make that
> node the active leader before touching the others.

### 2.2 Initialize one node

Run **once**, on the single node chosen in 2.1, with the five public keys in a fixed order. The root
token is encrypted to Alice's key:

```bash
vault operator init \
  -pgp-keys "alice_key.pub,gabriel_key.pub,bob_key.pub,josh_key.pub,natie_key.pub" \
  -root-token-pgp-key "alice_key.pub"
```

This produces (save the whole output — e.g. to `secrets/prod-secret.txt`):
- **Unseal Key 1…5** — base64, PGP-encrypted; **key N is encrypted to the Nth `-pgp-keys` entry**
  (Key 1 → Alice, Key 2 → Gabriel, …). Give each key share to its holder.
- **Initial Root Token** — base64, PGP-encrypted to Alice.

Defaults here: `key-shares=5` (from the 5 pgp-keys), `key-threshold=3`.

> ⚠️ `vault operator init` is **destructive/one-time** — running it against an already-initialized
> cluster is refused. Only run it on a brand-new cluster. After you unseal this node (Step 3.1),
> confirm it reports `HA Mode: active` — that is now **the leader** the other nodes will join.

---

## 3. Unseal the cluster

Every node seals **independently** and must be unsealed with **threshold (3)** of the same shares.
The unseal keys are cluster-wide (Shamir shares of one master key), so a decrypted share value is
**identical on every node** — decrypt once, reuse everywhere.

### 3.1 Unseal the first node (where you ran `init`)

Each holder decrypts **their** key share with **their** passphrase. Example for share 1 (Alice):

```bash
# paste the "Unseal Key 1" value from the init output:
echo "<KEY_SHARE>" > encoded-encrypted-keyshare1
cat encoded-encrypted-keyshare1 | base64 --decode > encrypted-keyshare1

gpg --pinentry-mode loopback --passphrase recede-yard-unwilling-shrouded \
    --decrypt encrypted-keyshare1 > keyshare1

vault operator unseal $(cat keyshare1)
```

Repeat with shares 2 and 3 (each holder, their passphrase) until:

```bash
vault status        # Sealed: false — this node is now the active leader
```

### 3.2 Unseal the remaining nodes (Raft followers)

The other 5 nodes are **not** initialized — they only need to be **unsealed**. Once unsealed they
join the cluster automatically via the `retry_join` blocks in their `config.hcl`. You do **not**
re-run `init`, and you do **not** re-decrypt the shares — the `keyshareN` files from step 3.1 work on
every node.

For **each** remaining node, connect to it and submit the same threshold of shares against its local
API. The nodes are private, so reach them through the bastion:

```bash
# from your workstation, for each node IP (get them from: terraform output vault_node_details)
ssh -J ec2-user@<BASTION_IP> ec2-user@<NODE_PRIVATE_IP>

# on the node — its own API is local; skip TLS verify for 127.0.0.1
export VAULT_ADDR="https://127.0.0.1:8200"
export VAULT_SKIP_VERIFY=true

# submit 3 shares (the same decrypted values used on the first node)
vault operator unseal <keyshare1-value>
vault operator unseal <keyshare2-value>
vault operator unseal <keyshare3-value>

vault status        # Sealed: false, HA Mode: standby
```

> Each holder still submits **their own** share — collect the three decrypted values (or have each
> holder run their `vault operator unseal` on the node in turn). The share value is the same one they
> produced in 3.1; only the target node changes.

### 3.3 Verify the cluster formed

From the **active** node (with a valid token):

```bash
vault operator raft list-peers
# all 6 nodes listed; one 'leader', the rest 'follower'; voter/non-voter per the config
vault status        # one node Active, the others Standby — all Sealed: false
```

> "Principal" = the **active** (leader) node. The others are **standby**: unsealed and part of the
> cluster, forwarding client requests to the leader. If a node stays `Sealed: true`, you simply
> haven't run `vault operator unseal` on it yet — repeat 3.2 for that node.

> **Error `Vault is not initialized` while unsealing a follower** — that node has not **joined** the
> cluster. Causes, in order:
> 1. `init` was run on the **wrong node** (a second, empty cluster) — see the warning in 2.1. Check
>    `vault status` on every node; there must be exactly **one** initialized leader.
> 2. The follower's `retry_join` in `/etc/vault.d/config.hcl` points at **stale peer IPs** (e.g. after
>    an instance replacement). Confirm the `leader_api_addr` values match the current node IPs, fix,
>    then `sudo systemctl restart vault` and unseal again.
> 3. The follower can't reach the leader — test `nc -zv <leader-ip> 8200` and `8201` from it, and
>    check `sudo journalctl -u vault | grep -i join` for the retry_join errors.

---

## 4. Decrypt the root token (for admin use)

The root token is encrypted to Alice, so Alice decrypts it with her private key:

```bash
echo "<root-token-base64-criptografado>" | base64 -d | gpg --decrypt
# or non-interactively:
# echo "<root-token-base64>" | base64 -d | \
#   gpg --pinentry-mode loopback --passphrase recede-yard-unwilling-shrouded --decrypt
```

Use it to authenticate for the initial setup:

```bash
export VAULT_TOKEN="hvs.XXXXXXXX"
vault token lookup
```

> **Best practice:** the root token is for bootstrap only. After configuring auth methods/policies,
> **revoke** it (`vault token revoke <token>`) and re-generate on demand with
> `vault operator generate-root` when needed.

---

## 5. Configure automated snapshots to S3

With the cluster unsealed and a privileged token, enable native automated Raft snapshots to the S3
bucket provisioned by Terraform (`terraform/environments/production/snapshots.tf`). Authentication
uses the EC2 **instance profile** — no AWS keys go into Vault. Full details in
[`DR.md`](DR.md#automated-snapshots-to-s3-production).

```bash
# 1. Get the destination from Terraform
cd terraform/environments/production
terraform output snapshot_bucket_name snapshot_bucket_region snapshot_kms_key_id

# 2. On the ACTIVE node, create the schedule (AWS keys left EMPTY → instance profile)
vault write sys/storage/raft/snapshot-auto/config/prod-hourly \
  interval=1h \
  retain=24 \
  storage_type=aws-s3 \
  path_prefix=production \
  aws_s3_bucket=<snapshot_bucket_name> \
  aws_s3_region=us-east-1 \
  aws_s3_enable_kms=true \
  aws_s3_kms_key=<snapshot_kms_key_id>

# 3. Verify
vault read sys/storage/raft/snapshot-auto/status/prod-hourly   # last/next snapshot, no error
aws s3 ls s3://<snapshot_bucket_name>/production/               # *.snap objects after the 1st interval
```

### Troubleshooting

**`last_snapshot_error: NoCredentialProviders: no valid providers in chain`**
The AWS SDK couldn't fetch instance-profile credentials from the EC2 metadata service
(`169.254.169.254:80`). This is almost always SELinux blocking the outbound connection — confirm with:
```bash
sudo ausearch -m avc -ts recent | grep http_port_t
#   avc: denied { name_connect } ... scontext=...vault_t tcontext=...http_port_t dest=80
```
Fixed by `selinux-config/policies/vault_rhel9_fix.te` **Fix 9** (`allow vault_t http_port_t:tcp_socket
name_connect`), included from module version **2.2**. Reinstall the module on every node (see
[selinux-config/README.md](selinux-config/README.md)) — don't rely on the equivalent
`vault_outbound_http` tunable in `vault.te` (`setsebool`), since it does not survive node replacement
and only some of the nodes may have it.

> ⚠️ **This error can go quiet without being fixed.** The AWS SDK caches instance-profile credentials
> in memory until they near expiry (`Expiration` field, ~6h). If the SELinux fix is applied *after* a
> credential was already cached, snapshots will keep succeeding for hours — masking a still-broken
> node — then fail again silently when the SDK tries to refresh. Always verify with a fresh AVC search
> (no denials since the fix) rather than trusting a few successful snapshots.

**`last_snapshot_error: ... dial tcp <ip>:443: i/o timeout` (reaching `*.s3.amazonaws.com`)**
The nodes are in a private subnet with **no NAT/internet route** — only VPC-local and peering routes.
Fixed by the **S3 Gateway VPC Endpoint** in `terraform/modules/networking/main.tf`
(`aws_vpc_endpoint.s3`), which routes S3 traffic over the AWS backbone without needing internet
egress. Apply with `terraform apply` in the environment — no instance replacement needed.

> If KMS calls (`aws_s3_enable_kms=true`) also time out, the same private-subnet limitation applies to
> `kms.<region>.amazonaws.com` — that needs a separate **Interface Endpoint** for KMS (not covered by
> the S3 Gateway Endpoint).

---

## Cleanup & security

- **Shred the plaintext intermediates** created during unseal:
  ```bash
  shred -u keyshare* encrypted-keyshare* encoded-encrypted-keyshare* *_key.conf
  ```
  (`*_key.conf` contains the passphrase in cleartext.)
- Keep the init output (encrypted shares + encrypted root token) safe — e.g. `secrets/` (gitignored).
  Distribute each **Unseal Key N** only to holder N.
- Each holder guards their private key + passphrase. Losing >2 of 5 (below threshold) makes the
  cluster unrecoverable without a restore.
