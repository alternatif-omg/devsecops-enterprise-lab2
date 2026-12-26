# Private Infrastructure Lab (DevSecOps End-to-End)

[Bahasa Indonesia](README.md) · [Baseline Plan (Stages 01–08)](docs/rancangan.md) · [Extended Roadmap (Stages 09–12)](docs/rancangan-lanjutan.md)

An end-to-end **private infrastructure and DevSecOps engineering lab** spanning **AWS EC2 (`R1`)** and an isolated **Ubuntu 24.04 VPS (`R2`)** over Tailscale—featuring zero public inbound Security Group rules, GNS3/KVM segmentation, air-gapped Kubernetes (`K3s`), TLSv1.3 PostgreSQL `16`, immutable OCI digest promotion/rollback, active defense (`nftables` + Traefik + CrowdSec + `auditd`), lightweight observability (`VictoriaMetrics` + `Grafana`), measured Security Game Day drills, and **2-site Warm Standby High Availability**.

**Summary — Stages 01–12 are implemented and verified.** Key measured outcomes include CI/CD + SBOM automation, ransomware DB recovery (`TTD=5s / TTC=9s / RTO=27s / RPO=14s`), `TLSv1.3` cross-site streaming replication with `chattr +a` immutable pull-backups, controlled failover (**`RTO=2s`**), and zero-data-loss failback reconciliation.

---

## Architecture Overview

```mermaid
flowchart LR
    OP["Operator Laptop / CI (GitHub Actions)"] -->|"Tailscale ACL (SSH + 443)"| R1["Site 1 · EC2 R1 (nftables 3-layer + CrowdSec + Grafana)"]
    OP -->|"Private Tailscale (19443 on failover)"| R2["Site 2 · VPS R2 (isolated lab2-ha-net)"]

    subgraph S1["Site 1 — GNS3 Private Lab"]
        C1["CLIENT-01 (10.77.10.10)"] -->|"TCP 443"| R1
        R1 -->|"443 allowed; 22/5432/6443 dropped"| K1["K3S-01 (10.77.20.10) · Traefik TLS + staging/prod"]
        K1 -->|"TCP 5432 · TLSv1.3 verify-full"| DB1["DB-01 (10.77.30.10) · PostgreSQL 16"]
    end

    subgraph S2["Site 2 — Warm Standby (R2)"]
        E2["lab2-edge-standby (Caddy TLS)"] --> A2["lab2-catalog-standby (Same OCI digest)"]
        A2 --> DB2["lab2-db-standby (PostgreSQL 16 Hot Standby)"]
        DB2 --> BK["Immutable Vault (/var/backups/lab2-immutable · chattr +a)"]
    end

    DB1 -->|"Streaming replication · TLSv1.3 verify-full"| DB2
```

### Traffic & Isolation Boundaries
1. **Zero Public Exposure (`infra/terraform/`)**: EC2 Security Group has `0` inbound rules; access uses AWS SSM Session Manager and Tailscale ACLs. On `R2`, lab containers stay inside an isolated Docker network (`lab2-ha-net` `10.78.0.0/24`) with zero public ports added and `26` co-hosted containers left untouched.
2. **Segmented L4 Firewall (`infra/ansible/files/lab-forward.nft`)**: `CLIENT-01` (`10.77.10.10`) can reach `K3S-01:443` only; `22/5432/6443` are dropped and verified with `nftables` counters.
3. **Database Least Privilege (`infra/ansible/db-postgres.yml`)**: `DB-01` enforces `TLSv1.2+`, `scram-sha-256`, and strict `(database, role)` pairing in `pg_hba.conf`. The `replicator` role allows `REPLICATION` only and cannot query or modify application tables.
4. **Hardened Runtime & Monitoring (`app/`, `deploy/`)**: `catalog-api` runs non-root (`10001`), read-only rootfs, dropped capabilities, `default-deny` `NetworkPolicy`, and namespace-scoped RBAC. Grafana disables anonymous access (`GF_AUTH_ANONYMOUS_ENABLED=false`, gzip enabled), and the internal alert webhook receiver binds strictly to `172.17.0.1:9099`.

---

## Stages & Results

| Stage | Capability | Result |
| --- | --- | --- |
| **01 · AWS Foundation** | Reusable EC2 `m7i.large`, SSM, KVM, encrypted EBS snapshot | [`terraform test` pass, `0` inbound SG rules, KVM ready](docs/bukti/01/README.md) |
| **02 · Private Access** | Tailscale SSH/GNS3 API/console + Ansible idempotency | [Re-run `changed=0`, ACL denies unauthorized peers](docs/bukti/02/README.md) |
| **03 · Router & GNS3** | 3-segment TAP routing, `nftables`, Tailscale `/32` subnet | [Reboot-persistent; client -> `22`/`5432`/`6443` blocked](docs/bukti/03/README.md) |
| **04 · PostgreSQL TLS** | `catalog_stg` vs `catalog_prod` role + `pg_hba` isolation | [Cross-env `FATAL`, `CLIENT-01 -> 5432` blocked](docs/bukti/04/README.md) |
| **05 · Catalog API** | FastAPI contract tests, secret scan, non-root OCI build | [`5 passed` pytest, `gitleaks` 0 leaks, Trivy 0 `HIGH/CRITICAL`](docs/bukti/05/README.md) |
| **06 · K3s Staging** | Air-gap K3s `v1.37.3`, Traefik HTTPS, `NetPol`, `RBAC` | [End-to-end `TLSv1.3` DB (`Kopi Uji`), unpermitted pod blocked](docs/bukti/06/README.md) |
| **07 · Prod Promotion** | Promote exact OCI digest `0.2.0` -> `prod`, Git rollback | [`prod` `Kopi Reguler` vs `staging` `Kopi Uji`; rollback to `0.1.0`](docs/bukti/07/README.md) |
| **08 · Fault & Restore** | Timed replica-0 fault + encrypted off-EC2 restore | [Staging **MTTR 27s** (`prod` `200 OK`); restore **9s** (SHA-256 match)](docs/bukti/08/README.md) |
| **09 · CI/CD & Ops** | GitHub Actions CI + SBOM + ShellCheck-clean `ops/` | [Automated Terraform/Ansible/pytest/gitleaks/Trivy/SBOM](docs/bukti/09/README.md) |
| **10 · Active Defense & Monitoring** | 3-layer `nftables`, Traefik L7 guard, CrowdSec + `auditd`, VictoriaMetrics + Grafana | [Anti-spoof `429`, `/metrics` `403`, bouncer `input`+`forward`, dashboards & alerts](docs/bukti/10/README.md) |
| **11 · Security Game Day** | Multi-IP brute-force, mini-DDoS, agent post-exploit, DB ransomware & alerting | [L4 `/24` drop + `429`; 6/6 post-exploit blocked; `TTD=5s / TTC=9s / RTO=27s / RPO=14s`; CrowdSec auto-ban & Grafana firing alerts](docs/bukti/11/README.md) |
| **12 · 2-Site Warm Standby HA** | `TLSv1.3` streaming replication (`DB-01` -> `DB-02`), `chattr +a` vault, failover & HA security drills | [Failover **`RTO=2s`**, split-brain guard & zero-loss failback, cross-site recovery, anti-MITM & lateral pivot blocked, `26` VPS containers untouched](docs/bukti/12/README.md) |

---

## Intentional Design Trade-Offs

- **Private Only (No Public Ingress / No Cloudflare):** Keeping `0` EC2 inbound rules eliminates internet scanning exposure and lets the lab stop between sessions. Public production would place a WAF/edge proxy in front of `R1` without changing origin segmentation.
- **Logical `staging` / `prod` Separation on `R1`:** Both share `K3S-01` inside an `m7i.large` budget using namespaces, RBAC, `NetworkPolicy`, separate DB roles, and synthetic data.
- **Digest Pinning & Operator-Orchestrated Recovery:** Both `K3S-01` and `R2` run the exact same OCI digest (`@sha256:85d1574e...`). `R1` holds no shell or read access into `R2`'s `chattr +a` backup vault; cross-site recovery is orchestrated by the operator laptop.

---

## Repository Layout

| Path | Purpose |
| --- | --- |
| `.github/workflows/` | Automated CI (Terraform, Ansible syntax, ShellCheck, Kustomize, `pytest`, `gitleaks`, Trivy + SBOM) |
| `infra/terraform/` | Reusable EC2 IAM/SSM profile, zero-inbound Security Group, and mock provider tests |
| `infra/ansible/` | Idempotent host config, TAP gateways, `nftables` filtering, and TLS PostgreSQL provisioning |
| `network/gns3/` | Sanitized GNS3 topology (`private-lab.gns3`) and guest cloud-init seed scripts |
| `app/` | FastAPI service (`GET /products/{sku}`, `/livez`, `/readyz`, internal `/metrics`), SQL migrations, tests, and hardened Dockerfile |
| `deploy/` | Kustomize `base` (Traefik Middlewares), `staging`/`prod` overlays pinned by `@sha256:...` digests, and `monitoring/vmagent.yaml` |
| `ops/` | Operational scripts (`probe-catalog.sh`, `backup-db.sh`, `restore-verify.sh`, `contain-incident.sh`, `failover-promote.sh`) |
| `docs/` | Technical baseline (`rancangan.md`) and extended roadmap (`rancangan-lanjutan.md`) |
| `docs/bukti/NN/` | Sanitized terminal captures, GNS3/Grafana screenshots, verification logs, and post-mortems (`01`–`12`) |
