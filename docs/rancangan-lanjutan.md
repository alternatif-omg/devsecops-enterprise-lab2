# Rancangan Lanjutan Final (Tahap 09–12)

[Kembali ke indeks](../README.md) · [Rancangan dasar Tahap 01–08](rancangan.md)

Dokumen ini adalah **spesifikasi final** lanjutan dari Tahap 01–08 untuk menyempurnakan proyek menjadi portofolio DevSecOps/SRE siap *full-time* maupun perusahaan teknologi skala global (seperti Apple). Seluruh pilihan alat telah dikunci pada kombinasi **paling ringan, nyata dipakai di industri, dan bebas *over-engineering*** sesuai kapasitas aktual lab (`R1` EC2 `m7i.large` 2 vCPU / 8 GiB RAM, dengan pemakaian baseline Tahap 08 sebesar `4,75 GiB / 7,77 GiB`, plus 1 VPS tambahan `R2` untuk Tahap 12).

---

## Keputusan Arsitektur Final

| Aspek | Keputusan Final | Alasan & *Trade-Off* |
| --- | --- | --- |
| **Model Akses** | **100% Privat (tanpa Cloudflare)** | Menjaga *zero-inbound attack surface* (Security Group nol aturan masuk; akses lewat AWS SSM + Tailscale). Di produksi publik nyata, lapisan *Edge* (Cloudflare Tunnel/WAF) cukup diletakkan di depan `R1`/`R2` tanpa mengubah arsitektur origin. |
| **CI/CD & Supply-Chain** | **GitHub Actions + `gitleaks` + `Trivy` + SBOM** | Berjalan sepenuhnya di runner GitHub (0 beban RAM di EC2). Mengotomatiskan tes, linting IaC, pemindaian rahasia/CVE, dan SBOM tanpa membuka SSH publik ke lab. |
| **Pertahanan Jaringan (L4)** | **`nftables` 3 lapis** (per-IP, per-subnet `/24`, global cap) | Fitur bawaan kernel Linux (0 MiB RAM ekstra); menahan flood/scan dari 1 IP maupun banyak IP berbeda. |
| **Pertahanan Aplikasi (L7)** | **Traefik Middlewares** (per-IP anti-spoofing + global cap + `inFlightReq` + security headers) | Fitur bawaan Traefik K3s (0 kontainer tambahan); mengabaikan header `X-Forwarded-For` palsu dan melindungi pool DB (`DB_POOL_MAX=3`). |
| **Deteksi Intrusi & Auto-Ban** | **CrowdSec + `crowdsec-firewall-bouncer` (`nftables`) + `auditd`** | Jauh lebih ringan (~120–160 MiB RAM gabungan) dibanding Wazuh/OpenSearch (4–8 GiB RAM yang akan memicu OOM di `R1`). Mendeteksi brute-force, enumerasi 404, dan pola *agent hacking* lalu memblokir otomatis di `nftables`. |
| **Monitoring Resource & Security** | **`node_exporter` + `/metrics` internal + `VictoriaMetrics` + `Grafana`** | Total < 250 MiB RAM (lebih hemat dari Prometheus + ELK). Menampilkan 2 dashboard inti (Resource/App & Security/CrowdSec) beserta alert dasar. Saat Tahap 12 aktif, stack monitoring dapat ditaruh di `R2` agar tetap memantau saat `R1` diuji mati. |
| **SIEM Skala Besar (Wazuh/ELK)** | **Tidak dipasang di `R1`** | Dicatat jujur sebagai batas kapasitas 8 GiB. Log `auditd`, Traefik, CrowdSec, dan JSON app sudah terstruktur dan siap dikirim via *lightweight shipper* (`Fluent Bit`/`Vector`, ~30 MiB) ke SIEM eksternal di lingkungan produksi besar. |
| **High Availability (1 VPS `R2`)** | **Active-Passive (*Warm Standby*) 2-Site** | Menghindari 2-node `etcd`/auto-failover yang rentan *split-brain* (kuorum butuh >= 3 node). Memakai PostgreSQL TLS Streaming Replication (`DB-01` -> `DB-02`), *pull-based immutable backup* (`chattr +a`), digest OCI identik, dan *controlled failover* terukur. |

---

## Arsitektur Target Final (Tahap 09–12)

```mermaid
flowchart LR
    OP["Operator Laptop / CI (GitHub Actions)"] -->|"Tailscale ACL (SSH + 443)"| R1["Site 1: EC2 R1 (us-east-1)"]
    OP -.->|"Failover & Monitoring saat R1 mati"| R2["Site 2: VPS R2 (Region/Provider Berbeda)"]

    subgraph S1["Site 1 — EC2 m7i.large (Aktif)"]
        R1["R1: nftables 3-Lapis + CrowdSec Bouncer"] --> K1["K3S-01: Traefik (RateLimit/InFlight) + staging/prod + auditd"]
        C1["CLIENT-01 (10.77.10.10..15): Uji Normal & Game Day"] -->|"443 saja"| R1
        K1 -->|"TLSv1.3 verify-full"| DB1["DB-01: PostgreSQL 16 Primary + auditd"]
    end

    subgraph S2["Site 2 — VPS R2 (Warm Standby + Observability + Backup)"]
        R2 --> K2["Standby App Runtime (Digest OCI Identik)"]
        K2 -.->|"TLSv1.3 (saat promote)"| DB2["DB-02: PostgreSQL 16 Hot Standby"]
        BKP["Immutable Pull-Backup (AES-256 + chattr +a)"]
        MON["VictoriaMetrics + Grafana (Resource & Security)"]
    end

    DB1 -->|"WAL Streaming Replication (Tailscale + TLS)"| DB2
    BKP -.->|"Pull pg_dump -Fc (bukan push!)"| DB2
    MON -.->|"Scrape node_exporter, Traefik, /metrics, CrowdSec"| S1
```

### Pagu Sumber Daya Tambahan
- **Di `R1` (`m7i.large`, sisa RAM aman ~1,5–2 GiB sebelum ambang `MemAvailable < 1,5 GiB`):**
  - `nftables` 3-lapis + Traefik middleware: `~0 MiB` tambahan.
  - `auditd` + `node_exporter` (di `R1`, `K3S-01`, `DB-01`): `~50–70 MiB` total.
  - `CrowdSec` + `crowdsec-firewall-bouncer`: `~120–160 MiB`.
  - `VictoriaMetrics` + `Grafana` (selama Tahap 10–11 sebelum `R2` aktif): `~180–220 MiB`.
  - **Total tambahan maksimal di `R1`:** `~350–450 MiB` (masih jauh di atas batas aman `MemAvailable >= 1,5 GiB`).
- **Di VPS `R2` (Tahap 12):**
  - **Opsi 2 vCPU / 4 GiB RAM:** `DB-02` (Hot Standby) + `K3s` single-node standby + `VictoriaMetrics`/`Grafana` + Pull-Backup.
  - **Opsi 1–2 vCPU / 2 GiB RAM:** `DB-02` (Hot Standby) + `Podman + Caddy` (digest OCI identik) + Pull-Backup (total terpakai `< 900 MiB`).

---

## Aturan Dokumentasi Wajib (Berlaku untuk Setiap Tahap 09–12)

Setiap tahap **dinyatakan selesai hanya setelah seluruh poin berikut terpenuhi**:
1. Tersedia `docs/bukti/NN/README.md` mengikuti format resmi di [docs/rancangan.md](rancangan.md#bukti-asli) (waktu UTC, commit, node/versi, perintah, ekspektasi, hasil aktual, kesimpulan, dan catatan perbaikan bila ada).
2. Tersedia tangkapan layar PNG asli dan log teks tersanitasi (bebas password, token, kunci privat, IP publik, dan nama tailnet), diverifikasi langsung sebelum komit.
3. Tabel urutan implementasi di [README.md](../README.md) (dan `README.en.md` setelah Tahap 09) diperbarui dengan centang `[x]` dan tautan bukti.
4. Seluruh perubahan dikomit ke Git dan lulus pemindaian `gitleaks` (`0 leaks`).

---

## Tahap 09 · Otomatisasi CI/CD, Supply-Chain, `ops/`, dan Dokumentasi Global

**Tujuan** — mengotomatiskan seluruh pemeriksaan kualitas & keamanan di GitHub Actions, merapikan skrip operasional nyata ke `ops/`, dan menyediakan dokumentasi Inggris profesional.

1. **GitHub Actions CI (`.github/workflows/ci.yml`)**
   - Berjalan otomatis pada `push` dan `pull_request` ke `main`:
     - **IaC Check:** `terraform fmt -check`, `terraform validate`, `terraform test` di `infra/terraform/`, serta `ansible-playbook --syntax-check` / `ansible-lint` di `infra/ansible/`.
     - **App Test:** `pytest -v` di `app/`.
     - **Secret Scan:** `gitleaks` pada riwayat repo.
     - **Container & Supply-Chain:** build image OCI `linux/amd64`, scan `Trivy` (gagal jika ada kerentanan `HIGH`/`CRITICAL` yang punya perbaikan), hasilkan **SBOM** (`trivy image --format spdx-json`) dan unggah sebagai *workflow artifact* beserta digest.
   - CI tidak membuka akses SSH publik ke EC2; jalur deploy ke cluster privat tetap dikendalikan operator lewat Tailscale.
2. **Standarisasi Direktori `ops/`**
   - Buat skrip bersih, *reusable*, bebas kredensial hardcoded, dan lulus `shellcheck`:
     - `ops/probe-catalog.sh` — sampling periodik `staging` & `prod` (UTC, status HTTP, latensi, validasi isi `SKU-001`).
     - `ops/backup-db.sh` — `pg_dump -Fc` terenkripsi AES-256-CBC PBKDF2 + verifikasi SHA-256.
     - `ops/restore-verify.sh` — restore terisolasi ke `catalog_restore` + verifikasi paritas baris, `SKU-001`, dan SHA-256 kueri terurut.
     - `ops/contain-incident.sh` — prosedur isolasi cepat pod/namespace terdampak saat insiden (dipakai pada Tahap 11).
3. **Dokumentasi Inggris (`README.en.md`) + Diagram Arsitektur**
   - Susun `README.en.md` berisi ringkasan arsitektur (Mermaid), metrik hasil uji nyata (MTTR, RTO, RPO, 0 CVE, 0 leaks), *design trade-offs* (alasan tetap privat, batas 1 EC2, desain HA 2-site), dan indeks bukti. Tautkan dari bagian atas `README.md`.

**Syarat Lulus Tahap 09:**
- Pipeline `.github/workflows/ci.yml` berstatus **hijau (lulus)** di GitHub Actions.
- Semua skrip `ops/*.sh` lulus `shellcheck` dan teruji berjalan normal.
- `README.en.md` selesai dan bersih dari data sensitif.
- **Bukti wajib:** `docs/bukti/09/ci.png`, `docs/bukti/09/ops.png`, `docs/bukti/09/verifikasi.txt`, dan `docs/bukti/09/README.md`.

---

## Tahap 10 · Pertahanan Aktif Multi-IP, CrowdSec, dan Monitoring Ringan

**Tujuan** — memasang proteksi aktif terhadap brute-force (single-IP maupun multi-IP), header spoofing, mini-DDoS, dan anomali OS, dilengkapi dashboard monitoring resource & keamanan yang hemat RAM.

1. **Firewall L4 3-Lapis di `R1` (`infra/ansible/files/lab-forward.nft`)**
   - Tambahkan aturan pada trafik baru menuju `10.77.20.10:443`:
     - **Per-IP meter (`ip saddr`):** batas koneksi baru per IP sumber.
     - **Per-subnet `/24` & Global cap:** batas total koneksi baru lintas banyak IP (menahan serangan *rotating multi-IP* / *botnet*).
     - **Counter & rate-limited log:** `drop_ratelimit` agar penurunan paket terukur tanpa memenuhi disk.
   - Terapkan lewat Ansible dan buktikan idempoten (`changed=0`) serta persisten pasca-reboot.
2. **Proteksi L7 & Anti-Spoofing di Traefik (`deploy/base/middlewares.yaml`)**
   - Pasang kombinasi Traefik Middleware pada `staging` dan `prod`:
     - **Per-IP RateLimit (anti `X-Forwarded-For` spoofing):** hanya menggunakan alamat koneksi langsung (`ipStrategy` tanpa mempercayai header `X-Forwarded-For` dari klien sembarangan).
     - **Global Route RateLimit + `InFlightReq`:** membatasi total request gabungan lintas seluruh IP dan koneksi bersamaan (mis. maks 10 *in-flight*) untuk melindungi `DB_POOL_MAX=3` -> mengembalikan `429 Too Many Requests`.
     - **Security Headers:** `Strict-Transport-Security`, `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`.
   - Tambahkan batas *ephemeral storage* pada pod aplikasi di `deploy/base/deployment.yaml`.
3. **CrowdSec + `crowdsec-firewall-bouncer` (`nftables`) + `auditd`**
   - Pasang **CrowdSec** di `R1` dengan **`crowdsec-firewall-bouncer`** yang terhubung ke tabel `nftables`, membaca log akses Traefik (dikirim/diambil secara terstruktur dari `K3S-01` atau *forward* ringan) dan log SSH `R1`.
   - Aktifkan skenario deteksi lokal (`http-probing`, `http-crawl-non_statics`, serta skenario kustom brute-force/enumerasi API) untuk memblokir otomatis IP penyerang secara sementara (*timeout* 5 menit).
   - Pasang **`auditd`** ringan di `K3S-01` dan `DB-01` untuk memantau modifikasi `/etc/nftables.conf`, direktori konfigurasi PostgreSQL, dan `~/.ssh/authorized_keys`.
4. **Monitoring Resource & Security (`VictoriaMetrics` + `Grafana` + `node_exporter`)**
   - Tambahkan endpoint `/metrics` (format Prometheus: counter HTTP `2xx/4xx/5xx`, histogram latensi, status DB pool) di `app/` — hanya bisa diakses di jaringan internal cluster dan **diblokir di Ingress eksternal**.
   - Pasang `node_exporter` di `R1`, `K3S-01`, dan `DB-01`.
   - Jalankan **`VictoriaMetrics`** (retensi 7 hari) + **`Grafana`** ringan dengan 2 dashboard:
     1. **Infrastructure & App Health:** CPU, `MemAvailable`, disk, RPS, latensi p95, error `5xx`, koneksi DB.
     2. **Security & Threat Activity:** lonjakan `429`, `404` scanning, jumlah *ban* aktif CrowdSec, dan *counter drop* `nftables`.
   - Aktifkan aturan alert dasar (`5xx` > 5%, lonjakan `429`/ban, `MemAvailable < 1,5 GiB`, disk < 15%).

**Syarat Lulus Tahap 10:**
- Trafik normal mendapat `200 OK` dengan header keamanan lengkap; `/metrics` terbaca internal dan gagal/ditolak dari Ingress publik.
- `CrowdSec` + `crowdsec-firewall-bouncer` aktif (`cscli metrics` & `cscli bouncers list` sehat), `auditd` mencatat perubahan uji, dan `R1` tetap memenuhi `MemAvailable >= 1,5 GiB`.
- Dashboard Grafana menampilkan metrik nyata untuk resource dan security.
- **Bukti wajib:** `docs/bukti/10/hardening.png`, `docs/bukti/10/crowdsec.png`, `docs/bukti/10/monitoring.png`, `docs/bukti/10/verifikasi.txt`, dan `docs/bukti/10/README.md`.

---

## Tahap 11 · Simulasi Insiden Keamanan Nyata (*Security Game Day*)

**Tujuan** — menguji efektivitas seluruh kontrol Tahap 01–10 terhadap 4 skenario serangan modern (termasuk *multi-IP brute-force*, *mini-DDoS*, *automated agent hacking*, dan *ransomware*) secara aman di `staging`, sementara `prod.lab.test` terus dipantau `200 OK`.

### Skenario 11.1 — Brute-Force Single-IP, Multi-IP Rotating, Header Spoofing & Port Scan
- **Uji A (Single-IP Scan & Enumeration):** Dari `CLIENT-01` (`10.77.10.10`), scan port `22`/`5432`/`6443` dan enumerasi cepat `/admin`, `/.env`, `SKU-001`..`SKU-999` ke `staging.lab.test`.
- **Uji B (Header Spoofing):** Burst dari 1 IP sambil memalsukan `X-Forwarded-For` acak di setiap request -> **harus tetap terkena `429`** (anti-spoofing lulus).
- **Uji C (Multi-IP Rotating Brute-Force):** Tambah IP sekunder `10.77.10.11`–`10.77.10.15` di segmen klien lalu kirim serangan bergilir (*low-and-slow* di bawah batas per-IP) -> **harus tetap terpotong oleh global rate-limit, subnet `/24`, `inFlightReq`, dan/atau auto-ban CrowdSec**.
- **Verifikasi:** Counter drop `nftables` naik, keputusan ban muncul di `cscli decisions list`, alert/panel Grafana mencatat lonjakan, dan `prod.lab.test` tetap `200 OK`.

### Skenario 11.2 — Mini DDoS / HTTP Flood Terkendali (L4 & L7)
- **Uji:** Kirim banjir request paralel (mis. 50 koneksi serentak selama 20 detik) dari segmen klien ke `staging.lab.test`.
- **Verifikasi:** Traefik (`429`/`503`) dan `nftables` menahan lonjakan; koneksi `api_stg` di `DB-01` tetap `<= 3`; `K3S-01` tidak mengalami OOMKill; dan `prod.lab.test` tetap merespons `200 OK` dengan latensi normal.

### Skenario 11.3 — Simulasi *Pod Compromise / Automated Agent Hacking* (*Post-Exploitation*)
- **Uji:** Simulasikan penyerang/agent mendapat shell di dalam pod `staging` (`kubectl -n staging exec`) lalu mencoba 4 aksi otomatis:
  1. Menulis payload/ransomware ke `/app` atau `/usr/local/bin` -> **gagal** (`Read-only file system`).
  2. Menjalankan `UPDATE`/`DELETE`/`DROP` pada tabel `products` memakai kredensial `api_stg` -> **gagal** (`permission denied`, karena role hanya `SELECT`).
  3. Melakukan koneksi balik (*reverse shell* / eksfiltrasi) ke IP luar -> **gagal** (diblokir `NetworkPolicy` + `nftables`).
  4. Membaca token ServiceAccount atau menghubungi API K3s `6443` -> **gagal** (`automountServiceAccountToken: false` + non-root `10001`).
- **Containment:** Jalankan `ops/contain-incident.sh staging` untuk mengkarantina pod dan me-redeploy bersih dari digest OCI terverifikasi.

### Skenario 11.4 — Simulasi *Ransomware* Database (*Worst-Case Compromised Migrator*) & Pemulihan
- **Uji:** Simulasikan kebocoran kredensial tulis (`migrator_stg`) sehingga seluruh baris `products` di `catalog_stg` diubah menjadi payload terenkripsi + catatan tebusan.
- **Alur Respons Terukur:**
  1. **Deteksi (TTD):** `ops/probe-catalog.sh` langsung menandai kegagalan validasi konten (`SKU-001 != Kopi Uji`).
  2. **Isolasi (TTC):** Hentikan trafik `staging`, **rotasi kata sandi** `migrator_stg` dan `api_stg`, pastikan `catalog_prod` tidak terdampak.
  3. **Pemulihan (RTO & RPO):** Ambil backup terenkripsi eksternal yang utuh, verifikasi SHA-256, pulihkan ke `catalog_restore` -> validasi paritas -> *cutover* bersih ke `catalog_stg` -> aktifkan kembali `staging` dengan kredensial baru.
  4. **Post-Mortem:** Dokumentasikan kronologi UTC, akar masalah, metrik TTD/TTC/RTO/RPO, dan tindakan pencegahan di `docs/bukti/11/postmortem.md`.

**Syarat Lulus Tahap 11:**
- Seluruh 4 skenario berhasil diverifikasi dengan bukti nyata dan metrik TTD/TTC/RTO/RPO tercatat lengkap.
- Seluruh sampel `prod.lab.test` selama 4 simulasi tetap `200 OK` (`Kopi Reguler`).
- **Bukti wajib:** `docs/bukti/11/serangan-jaringan.png`, `docs/bukti/11/agent-containment.png`, `docs/bukti/11/ransomware-recovery.png`, `docs/bukti/11/postmortem.md`, `docs/bukti/11/verifikasi.txt`, dan `docs/bukti/11/README.md`.

---

## Tahap 12 · High Availability 2-Site Ringan dengan 1 VPS (`R2`)

**Tujuan** — menghilangkan *Single Point of Failure* pada EC2 `R1` dengan memanfaatkan 1 VPS tambahan (`R2`) secara ringan (pola *Warm Standby*), lengkap dengan replikasi PostgreSQL TLS, *pull-based immutable backup*, dan uji *site failover* terukur.

1. **Integrasi VPS `R2` Privat (Tailscale + Firewall Ketat)**
   - Bergabung ke Tailnet dengan ACL minimal (`R2` <-> `DB-01:5432` khusus replikasi; operator -> `R2`).
   - Tutup seluruh port masuk publik VPS (`ufw`/`nftables` default deny).
2. **PostgreSQL 16 Streaming Replication (`DB-01` -> `DB-02` via TLS)**
   - Tambah role khusus `replicator` (`WITH REPLICATION LOGIN`, `scram-sha-256`) dan aturan `hostssl replication replicator` di `DB-01`.
   - Inisialisasi `DB-02` di `R2` lewat `pg_basebackup` dengan `sslmode=verify-full`; pastikan `pg_stat_replication` berstatus `streaming`.
   - Uji tulis 1 baris uji di `DB-01` dan verifikasi langsung terbaca di `DB-02` (*hot standby read-only*).
3. **Pull-Based Immutable Backup Anti-Ransomware di `R2`**
   - Jadwalkan *systemd timer* di `R2` untuk **menarik** `pg_dump -Fc` dari `DB-02` lokal, mengenkripsi AES-256-CBC PBKDF2, menulis `.sha256`, dan mengunci file dengan `chattr +a` (*append-only* sehingga tidak bisa diubah/dihapus dari `R1`/`DB-01` maupun user non-root biasa).
4. **Standby App Runtime & Migrasi Monitoring ke `R2`**
   - Pasang runtime standby di `R2` (`K3s` bila RAM >= 4 GiB, atau `Podman + Caddy` bila RAM 2 GiB) dengan **digest OCI yang persis sama** dan sertifikat CA lab yang sama.
   - *(Bila RAM `R2` >= 4 GiB)* Pindahkan `VictoriaMetrics` + `Grafana` ke `R2` agar monitoring tetap hidup ketika `R1` diuji mati total.
5. **Uji *Site Outage* (`R1` Mati) -> *Controlled Failover* -> *Failback***
   - Jalankan probe `prod.lab.test` tiap 5 detik dari laptop operator.
   - Simulasikan `R1` mati total (hentikan layanan/rute `R1`).
   - Jalankan `ops/failover-promote.sh` di `R2`: `pg_ctl promote` pada `DB-02`, aktifkan aplikasi `prod` di `R2`, dan alihkan target `prod.lab.test` ke `R2`.
   - Ukur **RTO** (sampai 3x `200 OK` `Kopi Reguler` berturut-turut dari `R2`) dan **RPO** (selisih transaksi).
   - Nyalakan kembali `R1` dan uji prosedur *failback* terkendali (`pg_rewind` / resinkronisasi bersih) agar bebas *split-brain*.
6. **Uji Kerusakan Data di Server 1 (`DB-01`) -> *Cross-Site Recovery* dari Immutable Backup Server 2 (`R2`)**
   - *Catatan arsitektur:* Replikasi streaming (`DB-01` -> `DB-02`) melindungi dari **server/disk mati**, tetapi **tidak** melindungi dari kerusakan logis (*accidental `DROP/DELETE`* atau *ransomware*) karena perubahan rusak ikut tereplikasi dalam hitungan milidetik ke `DB-02`. Untuk kasus ini, penyelamatnya adalah **arsip *immutable pull-backup* historis yang tersimpan di Server 2 (`R2`)**.
   - **Simulasi:** Rusakkan data `catalog_stg` di Server 1 (`DB-01`) hingga kerusakannya ikut terlihat di replika `DB-02` (sementara `catalog_prod` tetap utuh dan dipantau `200 OK`).
   - **Pemulihan lintas server:** Tarik arsip terenkripsi terakhir yang bersih dari direktori *immutable* di Server 2 (`R2`) -> verifikasi SHA-256 -> dekripsi dan restore ke database uji `catalog_restore` di `DB-01` -> verifikasi paritas baris, `SKU-001`, dan checksum kueri terurut -> lakukan *cutover* bersih ke `catalog_stg` di `DB-01` -> verifikasi data bersih tersebut otomatis ter-replikasi kembali ke `DB-02` di `R2`.

**Syarat Lulus Tahap 12:**
- `pg_stat_replication` membuktikan replikasi TLS `streaming` berjalan stabil.
- Uji *pull-backup immutable* di `R2` lulus checksum SHA-256 dan menolak penghapusan (*append-only*).
- Failover saat `R1` mati berhasil melayani `prod.lab.test` (`Kopi Reguler`) dari `R2` dengan RTO dan RPO terukur, serta *failback* kembali bersih.
- Kerusakan data pada `catalog_stg` di Server 1 (`DB-01`) berhasil dipulihkan penuh dari arsip *immutable backup* di Server 2 (`R2`), lolos verifikasi paritas, dan kembali tersinkronisasi ke `DB-02`.
- **Bukti wajib:** `docs/bukti/12/replikasi.png`, `docs/bukti/12/failover.png`, `docs/bukti/12/cross-site-recovery.png`, `docs/bukti/12/verifikasi.txt`, dan `docs/bukti/12/README.md`.

---

## Ringkasan Urutan Pelaksanaan

| Urutan | Tahap | Prasyarat Infrastruktur | Dampak Utama ke Portofolio |
| --- | --- | --- | --- |
| 1 | **Tahap 09** · CI/CD, `ops/`, `README.en.md` | Repo GitHub saja (EC2 tidak perlu menyala) | CI hijau, SBOM, repo siap baca *recruiter* global |
| 2 | **Tahap 10** · `nftables` 3-lapis, Traefik, CrowdSec, VictoriaMetrics + Grafana | EC2 `R1` aktif | Pertahanan multi-IP aktif + dashboard resource & security |
| 3 | **Tahap 11** · *Security Game Day* (4 skenario + *post-mortem*) | EC2 `R1` + Tahap 10 selesai | Bukti nyata tahan brute-force multi-IP, mini-DDoS, *agent hacking*, & *ransomware* |
| 4 | **Tahap 12** · HA 2-Site *Warm Standby* | EC2 `R1` + 1 VPS `R2` (2–4 GiB RAM) | Bebas SPOF, replikasi DB TLS, *immutable backup*, & uji failover terukur |
