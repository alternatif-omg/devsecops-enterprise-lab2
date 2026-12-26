# Private Infrastructure Lab (DevSecOps End-to-End)

Lab infrastruktur privat dan DevSecOps *end-to-end* yang mengikuti alur permintaan dari klien di GNS3 hingga PostgreSQL, lengkap dengan **zero-inbound EC2**, **active defense**, **observability ringan**, **Security Game Day**, dan **High Availability 2-site (*Warm Standby*)** antara AWS EC2 (`R1`) dan VPS terisolasi (`R2`).

[English README](README.en.md) · [Rancangan dasar (Tahap 01–08)](docs/rancangan.md) · [Rancangan lanjutan (Tahap 09–12)](docs/rancangan-lanjutan.md)

**Ringkasan — Tahap 01–12 telah diimplementasikan dan diverifikasi.**
Seluruh layanan berjalan privat lewat AWS SSM, Tailscale, dan `nftables` ke K3s (`staging` & `prod`) serta PostgreSQL 16 ber-TLS penuh—ditambah CI/CD + SBOM, CrowdSec + `auditd`, monitoring `VictoriaMetrics` + `Grafana` (login wajib, gzip aktif), *Security Game Day* (`TTD=5s / TTC=9s / RTO=27s / RPO=14s`), serta *warm standby* `R2` dengan replikasi TLSv1.3, backup *immutable* (`chattr +a`), *failover* **`RTO=2s`**, dan *cross-site recovery* (`RPO=0` pada rekonsiliasi *failback*).

![Kanvas GNS3 private-lab aktif](docs/bukti/03/gns3.png)

## Arsitektur

```mermaid
flowchart LR
    OP["Operator Laptop / CI (GitHub Actions)"] -->|"Tailscale ACL (SSH + 443)"| R1["Site 1 · EC2 R1 (nftables 3-lapis + CrowdSec + Grafana)"]
    OP -->|"Tailscale privat (19443 saat failover)"| R2["Site 2 · VPS R2 (lab2-ha-net terisolasi)"]

    subgraph S1["Site 1 — GNS3 Private Lab"]
        C1["CLIENT-01 (10.77.10.10)"] -->|"TCP 443"| R1
        R1 -->|"443 saja; 22/5432/6443 diblokir"| K1["K3S-01 (10.77.20.10) · Traefik TLS + staging/prod"]
        K1 -->|"TCP 5432 · TLSv1.3 verify-full"| DB1["DB-01 (10.77.30.10) · PostgreSQL 16"]
    end

    subgraph S2["Site 2 — Warm Standby (R2)"]
        E2["lab2-edge-standby (Caddy TLS)"] --> A2["lab2-catalog-standby (Digest identik)"]
        A2 --> DB2["lab2-db-standby (PostgreSQL 16 Hot Standby)"]
        DB2 --> BK["Vault Immutable (/var/backups/lab2-immutable · chattr +a)"]
    end

    DB1 -->|"Streaming replication · TLSv1.3 verify-full"| DB2
```

## Tahap & Hasil

| Tahap | Hasil |
| --- | --- |
| [01 · Fondasi AWS](docs/rancangan.md#01-fondasi-aws) · [Terraform](infra/terraform/README.md) | [Plan idempoten, `terraform test` lulus, `0` aturan masuk SG, SSM & KVM siap, snapshot EBS terenkripsi](docs/bukti/01/README.md) |
| [02 · Akses privat](docs/rancangan.md#02-akses-privat) | [SSH, API, dan konsol GNS3 berjalan lewat Tailscale; uji kebijakan ACL lulus; Ansible `changed=0`](docs/bukti/02/README.md) |
| [03 · Router dan GNS3](docs/rancangan.md#03-router-dan-gns3) | [Topologi 3 segmen TAP persisten pasca-reboot; akses klien ke `22`/`5432`/`6443` ditolak counter `nftables`](docs/bukti/03/README.md) |
| [04 · PostgreSQL TLS](docs/rancangan.md#04-postgresql) | [TLS wajib + `scram-sha-256`, isolasi `catalog_stg` vs `catalog_prod`, pembatasan role, data persisten pasca-restart](docs/bukti/04/README.md) |
| [05 · API katalog](docs/rancangan.md#05-api-katalog) | [`pytest` kontrak lulus, `gitleaks` 0 temuan, Trivy 0 `HIGH/CRITICAL`, image OCI non-root terverifikasi](docs/bukti/05/README.md) |
| [06 · K3s staging](docs/rancangan.md#06-k3s-staging) | [K3s air-gap + Traefik HTTPS, koneksi DB TLSv1.3, `NetworkPolicy` default-deny, dan RBAC per namespace](docs/bukti/06/README.md) |
| [07 · Promosi ke prod](docs/rancangan.md#07-promosi-ke-prod) | [Promosi digest OCI `0.2.0` tanpa rebuild (`Kopi Uji` vs `Kopi Reguler`) dan rollback bersih ke `0.1.0`](docs/bukti/07/README.md) |
| [08 · Gangguan dan pemulihan](docs/rancangan.md#08-gangguan-dan-pemulihan) | [Gangguan `staging` pulih **MTTR 27s** (`prod` tetap `200 OK`); restore AES-256 ke DB terpisah **9s** (SHA-256 identik)](docs/bukti/08/README.md) |
| [09 · CI/CD, `ops/`, & dokumentasi EN](docs/rancangan-lanjutan.md#tahap-09--otomatisasi-cicd-supply-chain-ops-dan-dokumentasi-global) | [GitHub Actions hijau (Terraform, Ansible, `pytest`, `gitleaks`, Trivy + SBOM), `ops/` lulus ShellCheck, & `README.en.md`](docs/bukti/09/README.md) |
| [10 · Pertahanan aktif & monitoring](docs/rancangan-lanjutan.md#tahap-10--pertahanan-aktif-multi-ip-crowdsec-dan-monitoring-ringan) | [`nftables` 3-lapis, Traefik L7 anti-spoof, blokir `/metrics` (`403`), CrowdSec + `auditd`, VictoriaMetrics + Grafana](docs/bukti/10/README.md) |
| [11 · Security Game Day](docs/rancangan-lanjutan.md#tahap-11--simulasi-insiden-keamanan-nyata-security-game-day) | [Multi-IP brute-force & mini-DDoS tertahan; 6/6 aksi *agent hacking* gagal; ransomware DB `TTD=5s / TTC=9s / RTO=27s / RPO=14s`; audit log, auto-ban CrowdSec, dashboard & alert Grafana aktif](docs/bukti/11/README.md) |
| [12 · HA 2-site (*Warm Standby*)](docs/rancangan-lanjutan.md#tahap-12--high-availability-2-site-ringan-dengan-1-vps-r2) | [Replikasi TLSv1.3 `DB-01` -> `DB-02`, vault *immutable* (`chattr +a`), *cross-site recovery*, failover **`RTO=2s`**, *split-brain guard* + *failback* nol kehilangan data, uji anti-MITM & isolasi VPS (`26` container lain tidak terganggu)](docs/bukti/12/README.md) |

## Keputusan Desain & Batas Lab

- **100% privat (tanpa port publik / Cloudflare):** EC2 Security Group memiliki `0` aturan masuk. Pada VPS `R2`, layanan lab berjalan di Docker network terisolasi (`lab2-ha-net` `10.78.0.0/24`), port DB hanya `127.0.0.1:15432`, dan edge Caddy hanya terikat ke IP Tailscale privat (`19443`) tanpa mengubah DNS, rute NetBird, maupun layanan lain yang sudah ada di VPS.
- **Pemisahan logis `staging` dan `prod` di `R1`:** satu EC2 `m7i.large` (2 vCPU / 8 GiB RAM) menjalankan router Linux, Tailscale, GNS3 Server, `K3S-01` (dipisahkan lewat namespace, RBAC, `NetworkPolicy`, dan kredensial DB terpisah dengan data sintetis), serta `DB-01`.
- **Promosi berbasis digest & *pull-based immutable backup*:** artifact OCI Release C (`@sha256:85d1574e...`) identik di `K3S-01` dan `R2`, sedangkan vault backup di `R2` dikunci `chattr +a` sehingga tidak dapat dihapus atau ditimpa dari `R1` maupun user aplikasi.
- **Keamanan akses monitoring & alert:** `lab2-grafana` menonaktifkan akses anonim (`GF_AUTH_ANONYMOUS_ENABLED=false`) dengan gzip aktif dan diakses lewat tunnel SSH; penerima webhook alert internal (`lab2-alert-receiver`) dibatasi hanya ke `172.17.0.1:9099`.

## Struktur Repositori

| Lokasi | Isi |
| --- | --- |
| `.github/workflows/` | CI otomatis (Terraform, Ansible syntax, ShellCheck, Kustomize, `pytest`, `gitleaks`, Trivy + SBOM) |
| `infra/terraform/` | IAM/SSM profile dan security group zero-inbound untuk EC2 `R1` beserta `terraform test` |
| `infra/ansible/` | Konfigurasi host idempoten, interface TAP, `nftables`, dan provisioning PostgreSQL TLS |
| `network/gns3/` | Ekspor topologi `private-lab.gns3` yang telah dibersihkan dan skrip *seed* guest |
| `app/` | FastAPI (`GET /products/{sku}`, `/livez`, `/readyz`, `/metrics` internal), migrasi SQL, tes kontrak, dan Dockerfile non-root |
| `deploy/base/` | Manifest K3s bersama (Deployment hardened, Traefik Middlewares, `NetworkPolicy`) |
| `deploy/overlays/{staging,prod}/` | Namespace, hostname, RBAC, batas sumber daya, dan digest rilis tetap |
| `deploy/monitoring/` | Konfigurasi `vmagent` untuk scraping host, aplikasi, Traefik, dan CrowdSec |
| `ops/` | Skrip operasional (`probe-catalog.sh`, `backup-db.sh`, `restore-verify.sh`, `contain-incident.sh`, `failover-promote.sh`) |
| `docs/` | Rancangan teknis dasar (`rancangan.md`) & lanjutan (`rancangan-lanjutan.md`) |
| `docs/bukti/NN/` | Tangkapan layar, catatan verifikasi, dan *post-mortem* tiap tahap (`01`–`12`) |

Rujukan awal berasal dari [DevSecOps Enterprise Lab](https://github.com/alternatif-omg/devsecops-enterprise-lab/tree/e1f735a4560b50b8f3faae04546766e2c4450ef7). Seluruh konfigurasi dan hasil pengujian di repositori ini berasal langsung dari lab ini.
