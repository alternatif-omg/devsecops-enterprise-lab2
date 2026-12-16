# Private Infrastructure Lab (DevSecOps End-to-End)

[Bahasa Indonesia](README.md) · [Baseline Plan (Stages 01–08)](docs/rancangan.md) · [Extended Roadmap (Stages 09–12)](docs/rancangan-lanjutan.md)

An end-to-end **private infrastructure and DevSecOps engineering lab** built from scratch on a single AWS `m7i.large` instance (`R1`) running Linux routing (`nftables`), Tailscale subnet routing, GNS3/KVM virtualization, air-gapped Kubernetes (`K3s`), TLS-enforced PostgreSQL `16`, and immutable OCI digest promotion/rollback—with **zero public inbound Security Group rules**.

**Status — Stages 01–11 complete.** Includes automated GitHub Actions CI + SBOM, 3-layer L4 `nftables` + Traefik L7 anti-spoof rate limiting, `CrowdSec` + `auditd`, lightweight `VictoriaMetrics` + `Grafana` observability, and measured Security Game Day drills (multi-IP brute-force, mini-DDoS, container post-exploit containment, and DB ransomware recovery `TTD=5s / TTC=9s / RTO=27s / RPO=14s`).

---

## Architecture Overview

```mermaid
flowchart LR
    OP["Operator Laptop / CI (GitHub Actions)"] -->|"Tailscale ACL (SSH + 443 only)"| R1["EC2 R1 (Ubuntu + nftables + GNS3 Server)"]
    subgraph GNS3["GNS3 Private Lab (R1-EC2 Cloud Bridge)"]
        C1["CLIENT-01 (10.77.10.10) — tap-client"] -->|"TCP 443 only"| R1
        R1 -->|"443 allowed; 22/5432/6443 dropped"| K1["K3S-01 (10.77.20.10) — K3s + Traefik TLS + staging/prod"]
        K1 -->|"TCP 5432 + TLSv1.3 verify-full"| DB1["DB-01 (10.77.30.10) — PostgreSQL 16 (catalog_stg / catalog_prod)"]
    end
```

### Traffic & Isolation Boundaries
1. **Zero Public Exposure (`infra/terraform/`)**: EC2 Security Group has `0` inbound rules; initial administration uses AWS SSM Session Manager, followed by Tailscale ACL grants.
2. **Segmented L4 Firewall (`infra/ansible/files/lab-forward.nft`)**: `CLIENT-01` (`10.77.10.10`) can reach `K3S-01:443`, cannot reach `DB-01:5432` or `K3S-01:22/6443`, and direct drops are verified via `nftables` packet counters.
3. **Database Least Privilege (`infra/ansible/db-postgres.yml`)**: `DB-01` requires `TLSv1.2+` + `scram-sha-256` and strict `(database, role)` pairing in `pg_hba.conf`. `api_stg` (`Kopi Uji`) and `api_prod` (`Kopi Reguler`) are `SELECT`-only and cannot cross-access each other's database.
4. **Hardened Container & K3s Runtime (`app/`, `deploy/`)**: `catalog-api` runs non-root (`10001`) with `readOnlyRootFilesystem`, dropped Linux capabilities, `automountServiceAccountToken: false`, `default-deny-all` `NetworkPolicy`, and namespace-scoped RBAC (`staging-deployer` vs `prod-deployer`).

---

## Verified Metrics & Test Results

| Stage | Capability Proven | Key Measured Result | Evidence |
| --- | --- | --- | --- |
| **01 · AWS Foundation** | Reusable EC2 `m7i.large`, SSM, KVM, encrypted EBS snapshot | `terraform test` pass, 0 inbound SG rules, KVM ready | [01](docs/bukti/01/README.md) |
| **02 · Private Access** | Tailscale SSH/GNS3 API/console + Ansible idempotency | Re-run `changed=0`, ACL denies unauthorized peers | [02](docs/bukti/02/README.md) |
| **03 · Router & GNS3** | 3-segment TAP routing, `nftables`, Tailscale `/32` subnet | Reboot persistent; client -> DB `5432` & SSH `22` blocked | [03](docs/bukti/03/README.md) |
| **04 · PostgreSQL TLS** | `catalog_stg` vs `catalog_prod` role + `pg_hba` isolation | Cross-env `FATAL`, `CLIENT-01 -> 5432` blocked | [04](docs/bukti/04/README.md) |
| **05 · Catalog API** | FastAPI contract tests, secret scan, non-root OCI build | `5 passed` pytest, `gitleaks` 0 leaks, Trivy 0 `HIGH/CRITICAL` | [05](docs/bukti/05/README.md) |
| **06 · K3s Staging** | Air-gap K3s `v1.37.3`, Traefik HTTPS, `NetPol`, `RBAC` | End-to-end `TLSv1.3` DB (`Kopi Uji`), unpermitted pod blocked | [06](docs/bukti/06/README.md) |
| **07 · Prod Promotion** | Promote exact OCI digest `0.2.0` -> `prod`, Git rollback | `prod` `Kopi Reguler` vs `staging` `Kopi Uji`; clean rollback to `0.1.0` | [07](docs/bukti/07/README.md) |
| **08 · Fault & Restore** | Timed replica-0 fault + encrypted off-EC2 restore | Staging MTTR **27s** (`prod` 100% `200 OK`); restore **9s** (exact SHA-256 parity) | [08](docs/bukti/08/README.md) |
| **09 · CI/CD & Ops** | GitHub Actions CI + SBOM + `shellcheck`-clean `ops/` scripts | Automated Terraform/Ansible/pytest/Gitleaks/Trivy/SBOM checks | [09](docs/bukti/09/README.md) |
| **10 · Active Defense & Monitoring** | 3-layer `nftables`, Traefik L7 guard, `CrowdSec` + `auditd`, `VictoriaMetrics` + `Grafana` | Anti-spoof `429`, `/metrics` external `403`, bouncer `input`+`forward`, 2 dashboards + 4 alerts | [10](docs/bukti/10/README.md) |
| **11 · Security Game Day** | Multi-IP brute-force, mini-DDoS, agent post-exploit, & DB ransomware drill | L4 `/24` drop + `429`; 6/6 post-exploit blocked; ransomware `TTD=5s, TTC=9s, RTO=27s, RPO=14s`; `prod` 100% `200 OK` | [11](docs/bukti/11/README.md) |

---

## Intentional Design Trade-Offs

- **Why Private (No Public Ingress / No Cloudflare)?** Keeping `0` EC2 inbound rules eliminates internet scanning exposure and allows stopping the lab between sessions. In public production, an edge proxy/WAF (e.g., Cloudflare Tunnel/WAF) would sit in front of `R1` without altering origin segmentation.
- **Why Single EC2 + Shared K3s Node?** Designed within an `m7i.large` (2 vCPU / 8 GiB RAM) budget; `staging` and `prod` share `K3S-01` using logical isolation (namespaces, RBAC, NetworkPolicies, separate DB roles) and synthetic data. Production HA removes the `R1` single point of failure via the 2-site Warm Standby architecture (`R1` + `R2` VPS) defined in [docs/rancangan-lanjutan.md](docs/rancangan-lanjutan.md).
- **Why Digest Pinning & Kustomize Over `:latest`?** Ensuring byte-identical promotion from `staging` to `prod` without rebuilding artifacts, enabling instant GitOps rollback.

---

## Repository Layout

| Path | Purpose |
| --- | --- |
| `.github/workflows/` | Automated CI (Terraform, Ansible syntax, ShellCheck, Kustomize, `pytest`, `gitleaks`, Trivy + SBOM) |
| `infra/terraform/` | Reusable EC2 IAM/SSM profile, zero-inbound Security Group, and mock provider tests |
| `infra/ansible/` | Idempotent host config, TAP gateways, `nftables` filtering, and TLS PostgreSQL provisioning |
| `network/gns3/` | Sanitized GNS3 topology (`private-lab.gns3`) and guest cloud-init seed scripts |
| `app/` | FastAPI service (`GET /products/{sku}`, `/livez`, `/readyz`, internal `/metrics`), SQL migrations, tests, and hardened Dockerfile |
| `deploy/` | Kustomize `base` (with Traefik Middlewares), `staging`/`prod` overlays pinned by `@sha256:...` digests, and `monitoring/vmagent.yaml` |
| `ops/` | Operational scripts (`probe-catalog.sh`, `backup-db.sh`, `restore-verify.sh`, `contain-incident.sh`) |
| `docs/bukti/NN/` | Sanitized terminal captures, GNS3 screenshots, verification logs, and test reports per stage |
