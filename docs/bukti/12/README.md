# Bukti Tahap 12 - High Availability 2-Site (*Warm Standby*) & Uji Keamanan Pasca-HA

Site 2 (`R2`, VPS Ubuntu 24.04 privat di Tailscale) diintegrasikan dalam isolasi penuh (`lab2-ha-net` `10.78.0.0/24`, direktori `/opt/lab2-ha` & `/var/backups/lab2-immutable`, tanpa menyentuh **26 container** project lain yang sudah berjalan di VPS tersebut).

## Ringkasan Arsitektur Isolasi di `R2`

- **Replikasi Lintas-Site:** PostgreSQL 16 *streaming replication* `DB-01` -> `DB-02` (`lab2-db-standby`, `postgres:16.15-bookworm`, loopback `127.0.0.1:15432`) melalui tunnel SSH terbatas (`lab2-repl` `/usr/sbin/nologin`, `restrict,port-forwarding,permitlisten="10.78.0.1:15433"`) dengan enkripsi *end-to-end* **TLSv1.3 `sslmode=verify-full` (`TLS_AES_256_GCM_SHA384`)**.
- **Immutable Pull-Backup:** *Systemd timer* `lab2-immutable-backup.timer` (tiap 6 jam) menarik `pg_dump -Fc` dari `DB-02` lokal, mengenkripsi AES-256-CBC PBKDF2, mencatat `.sha256` + `.meta` (`ordered_query_sha256`), lalu mengunci file dengan **`chattr +a`** (*append-only*).
- **Standby App & Edge:** `lab2-catalog-standby` (image identik Release C `sha256:85d1574e...`, non-root `uid=10001`, *read-only rootfs*, `cap_drop=ALL`) di belakang `lab2-edge-standby` (`localhost/lab2-edge-standby:1.0`, `nginx:alpine` + `apk upgrade`, non-root `uid=101`, *read-only rootfs*, `cap_drop=ALL`, Trivy `0` CRITICAL/HIGH) yang hanya *listen* di **`100.71.126.56:19443`** (Tailscale privat, `0` port publik baru dibuka; port `14443` yang sudah dipakai layanan lain di VPS tidak disentuh).

---

## 1. *Poisoned Replication* & *Cross-Site Recovery* dari Vault *Immutable* `R2` (Skenario 12.1)

- **Waktu UTC** — `2026-12-26T09:43:04Z` – `09:45:42Z`.
- **Hasil aktual** —
  - `catalog_stg` di `DB-01` dimodifikasi diam-diam (`SKU-001:POISONED_SILENT_TAMPER`, `SKU-RANSOM:PAY_TO_UNLOCK`) dan **ikut tereplikasi ke `DB-02` (`R2`)** (membuktikan replikasi bukan pengganti backup).
  - Operator menarik arsip bersih pra-insiden `catalog_stg-20261226T075825Z.dump.enc` dari vault *immutable* `R2` (`R1` tidak memiliki akses ke vault `R2`), memverifikasi SHA-256 (`fc672e5cd3dca914...`), mendekripsi dan me-restore ke `catalog_restore` di `DB-01`, memvalidasi paritas tepat terhadap `.meta` (`rows=1`, `ordered_query_sha256=8a40242b4ef15e0f...`), lalu *cutover* ke `catalog_stg` (**`CROSS_SITE_RECOVERY_OK | Duration=1s`**).
  - Data bersih `SKU-001|Kopi Uji` otomatis tereplikasi kembali ke `DB-02`, sementara `prod` di `R2` tetap `{"sku":"SKU-001","name":"Kopi Reguler"}`.
- **Kesimpulan** — Lulus.

![Uji poisoned replication dan cross-site recovery dari vault immutable R2](cross-site-recovery.png)

## 2. *Primary Blackout Failover* & *Split-Brain Guard / Failback* (Skenario 12.2 & 12.3)

- **Waktu UTC** — `2026-12-26T10:02:40Z` – `10:05:47Z`.
- **Hasil aktual** —
  - Link replikasi `R1` diputus (`lab2-repl-tunnel` dihentikan), lalu [failover-promote.sh](../../../ops/failover-promote.sh) dijalankan di `R2`: `DB-02` dipromosikan via `pg_promote()` ke **timeline `2`** (`pg_is_in_recovery=f`) dan lolos **3x probe `HTTP 200 OK` `Kopi Reguler`** pada **`RTO = 2s`**.
  - Transaksi baru `SKU-HA-01` (`Transaksi Failover R2`) berhasil ditulis ke `DB-02` dan dibaca lewat TLS `https://prod.lab.test:19443/products/SKU-HA-01`.
  - Saat `R1` dihidupkan kembali, `DB-01` terbukti masih *stale* (`timeline 1`, tanpa `SKU-HA-01`) dan **tidak menimpa `R2`**. Setelah transaksi `SKU-HA-01` direkonsiliasi ke `DB-01` (`RPO = 0` untuk transaksi *failover*), `DB-02` di-*reseat* ulang sebagai *hot standby* TLSv1.3 (`t|streaming|r2_standby`) dengan **`SKU-HA-01` utuh di kedua site (`CONTROLLED_FAILBACK_OK | ZERO_DATA_LOSS`)**. *(Marker uji `SKU-HA-01` dibersihkan sesudah verifikasi.)*
- **Kesimpulan** — Lulus.

![Uji failover saat R1 mati, pencegahan split-brain, dan controlled failback](failover.png)

## 3. Serangan Kredensial Replikasi & Anti-MITM TLS (Skenario 12.4)

- **Waktu UTC** — `2026-12-26T08:31:17Z`.
- **Hasil aktual** —
  - `pg_stat_replication` aktif (`state=streaming`, `sent=replay=0/4000148`, `ssl=true | TLSv1.3 | TLS_AES_256_GCM_SHA384`), role `replicator` hanya memiliki `rolcanlogin` dan `rolreplication` (non-superuser).
  - Marker uji `SKU-REPL-01:Replikasi OK` di `DB-01` langsung terbaca di `DB-02`.
  - Seluruh upaya penyalahgunaan kredensial `replicator` ditolak: `sslmode=disable` (`pg_hba.conf rejects ... no encryption`), CA palsu MITM (`SSL error: certificate verify failed`), `SELECT` & `DELETE` ke `catalog_prod` (`pg_hba.conf rejects ... catalog_prod`), serta tulis langsung ke `DB-02` ditolak.
- **Kesimpulan** — Lulus.

![Uji keamanan replikasi TLSv1.3 dan anti-MITM](replikasi.png)

## 4. *Lateral Movement Pivot*, Vault Anti-Tamper (`chattr +a`), & *Standby Parity* (Skenario 12.5)

- **Waktu UTC** — `2026-12-26T09:40:28Z`.
- **Hasil aktual** —
  - Dari `R1`, kunci tunnel `lab2-repl-ed25519` gagal membuka shell di `R2` (`This account is currently not available.`), dan seluruh koneksi dari `R1` ke port internal `R2` (`15432`, `18080`, `28080`, `28091`, `28095`) **`BLOCKED/CLOSED`**.
  - Arsip backup di `/var/backups/lab2-immutable/` memiliki flag `-----a--------e-------`: penghapusan oleh `ubuntu` (`Permission denied`), `root rm` (`Operation not permitted`), dan `truncate -s 0` (`Operation not permitted`) seluruhnya gagal; file tetap utuh (`2.5K`).
  - *Security parity* di `R2`: `uid=10001(appuser)`, *read-only rootfs*, `/metrics` (`HTTP 403`), `X-Forwarded-Host` (`HTTP 403`), `prod` TLS `200 OK` (`Kopi Reguler`), serta **`26` container project lain tetap berjalan tanpa gangguan**.
- **Kesimpulan** — Lulus.

![Uji lateral movement, anti-tamper chattr +a, dan security parity standby R2](keamanan-ha.png)

- **Ringkasan Log Lengkap:** [verifikasi.txt](verifikasi.txt)
- **Skrip Operasional:** [ops/failover-promote.sh](../../../ops/failover-promote.sh) & [ops/restore-verify.sh](../../../ops/restore-verify.sh) (kini mendukung `--expected-hash`, `--expected-rows`, `--hash-sep`).
