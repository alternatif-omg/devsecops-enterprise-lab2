# Post-Mortem Latihan Insiden (Security Game Day — Tahap 11)

- **Tanggal & Waktu UTC:** `2026-12-16` (`07:41:08Z` – `07:46:11Z`)
- **Layanan Terdampak:** `staging` (`staging.lab.test`, `catalog_stg`) — disimulasikan sengaja
- **Layanan Terisolasi (Tetap Sehat):** `prod` (`prod.lab.test`, `catalog_prod`) — `100% 200 OK` (`Kopi Reguler`)
- **Metrik Pemulihan Skenario Ransomware (11.4):**
  - **TTD (*Time to Detect*):** `5 detik`
  - **TTC (*Time to Contain*):** `9 detik` (karantina `replicas=0` + rotasi kredensial DB `api_stg` & `migrator_stg`)
  - **RTO (*Recovery Time Objective*):** `27 detik` (sejak deteksi hingga `staging.lab.test` pulih `200 OK` `Kopi Uji`)
  - **RPO (*Recovery Point Objective*):** `14 detik` (usia backup eksternal terenkripsi sebelum insiden)

---

## Ringkasan Kejadian & Temuan Utama

Latihan menguji empat vektor serangan nyata secara berurutan terhadap lingkungan `staging`:
1. **Brute-force Single-IP, Spoofing `X-Forwarded-For`, & Multi-IP Rotating + Mini-DDoS (`07:43:56Z`):**
   - Scan port terlarang (`22`, `5432`, `6443`) diblokir `nftables`.
   - Burst HTTP/2 dengan header palsu `X-Forwarded-For` tetap terpotong oleh Traefik (`HTTP_200=26`, `HTTP_429=19`), membuktikan aturan `ipStrategy.depth: 0` anti-spoofing bekerja.
   - Serangan bergilir dari **6 IP berbeda (`10.77.10.10`–`.15`, 84 koneksi paralel)** sengaja dibuat berada di bawah batas per-IP (`cnt_rl_ip=0`), namun tetap berhasil ditahan oleh **limit `/24` L4 (`cnt_rl_net24=22`, `cnt_rl_drop=22`)** dan **rate-limit global/in-flight L7 Traefik (`MultiIP_HTTP_429=48`)**. Pool koneksi `api_stg` di `DB-01` bertahan di `3` (`DB_POOL_MAX=3`), pod `0` restart, dan `prod.lab.test` tetap `200 OK`.
   - *Temuan observasi:* CrowdSec tidak memicu auto-ban (`No active alerts`) saat burst dibagi rata ke 6 IP karena tiap IP mengirim `<= 14` request gagal (di bawah `capacity: 15` per-IP pada skenario `lab2/api-enum-flood`), sehingga lapisan `/24` `nftables` dan `rl-global` Traefik-lah yang menjadi penahan utama.
2. **Simulasi *Pod Compromise / Automated Agent Hacking* (`07:42:21Z`):**
   - Seluruh 6 langkah *post-exploitation* dari dalam pod `catalog` gagal: berjalan sebagai `uid=10001`, gagal menulis payload ke `/app` (`Read-only file system`), gagal `UPDATE products` via `api_stg` (`InsufficientPrivilege`), gagal reverse shell ke `1.1.1.1:4444` (`ConnectionRefusedError`), tidak ada token ServiceAccount (`FileNotFoundError`), dan gagal menjangkau API K3s `10.43.0.1:443`.
   - Pod lalu dikarantina dan di-redeploy bersih dari digest tetap `sha256:85d1574e...` lewat `ops/contain-incident.sh`.
3. **Simulasi *Ransomware* Database (`07:45:26Z` – `07:46:11Z`):**
   - Kredensial tulis (`migrator_stg`) disimulasikan bocor sehingga `SKU-001` diubah menjadi `ENCRYPTED_BY_RANSOMWARE` dan ditambahkan baris tebusan (`rows=2`).
   - Meski aplikasi tetap mengembalikan `HTTP 200`, `ops/probe-catalog.sh` langsung mendeteksi anomali integritas konten (`TTD=5s`). Operator mengkarantina `staging`, merotasi password `api_stg` + `migrator_stg` beserta K8s Secret, lalu memulihkan `catalog_stg` dari arsip backup eksternal terenkripsi (`SHA-256` cocok, paritas `rows=1`, `SKU-001:Kopi Uji`, `ordered_query_sha256` identik) dalam total `RTO=27s`.

---

## Akar Masalah & Celah yang Ditemukan (Action Items)

| No | Temuan Saat Game Day | Tindakan Perbaikan & Status |
| --- | --- | --- |
| 1 | Rotating multi-IP bervolume rendah per IP tidak memicu ban CrowdSec per-IP (`capacity: 15`) dan `crowdsecurity/whitelists` bawaan masih mengabaikan seluruh rentang privat `10.0.0.0/8`. | **Selesai (`2026-12-16T08:21Z`):** `crowdsecurity/whitelists` dihapus dengan tetap mempertahankan `lab2/whitelist-infra`, `lab2/api-enum-flood` diturunkan ke `capacity: 8` (`leakspeed: 5s`), dan terbukti langsung memicu CrowdSec Alert `#2` (`ban:1`), `nftables` `crowdsec-blacklists-crowdsec`, serta alert + webhook Grafana `CrowdSec Auto-Ban Active` (`status=firing`). |
| 2 | `ops/restore-verify.sh` membandingkan hasil restore terhadap `SOURCE_DB` aktif; saat `SOURCE_DB` sudah rusak terkena ransomware, verifikasi paritas harus membandingkan terhadap metadata/hash saat backup (`--expected-hash`). | Tambahkan mode `--expected-hash` pada `ops/restore-verify.sh` di pembaruan berikutnya agar bisa digunakan langsung dalam insiden *ransomware* tanpa skrip terpisah. |
| 3 | Replikasi `R1` masih merupakan *single point of failure* bila host EC2 mati total (serta disk root `R1` menyentuh `86%` used / `7.0G` free yang terdeteksi oleh rule `Low Host Root Disk (<15%)`). | Lanjutkan implementasi **Tahap 12 (HA 2-site Warm Standby + Pull-Backup Immutable di VPS `R2`)** dan rapikan utilisasi disk `R1`. |
