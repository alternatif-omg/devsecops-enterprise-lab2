# Bukti tahap 06 · K3s staging

K3s `v1.37.3+k3s1` dipasang secara air-gap di `K3S-01` (`10.77.20.10`) dengan disk guest diperbesar ke `10G` (`8.7G` rootfs, `6.8G` tersedia setelah instalasi) dan Traefik bawaan aktif. Manifest bersama diletakkan di [deploy/base/](../../../deploy/base/kustomization.yaml) dan overlay staging di [deploy/overlays/staging/](../../../deploy/overlays/staging/kustomization.yaml).

- **Image lokal yang diimpor** — `localhost/catalog-api@sha256:cfacc3575bf8d7643d79eb7819ea35f77dd48233e30333c5891b4dfaf749aba8` (dari arsip `e3ca187`, SHA-256 tar terverifikasi `446dbd07758c96f7935f8e6d0d6f27da895c22bf353bd30447289cf7f8a3e926`).
- **Catatan perbaikan temuan awal** — Rollout awal pada `5859001` gagal pada `/readyz` (`503 PoolTimeout`) karena `options=-c statement_timeout=2000` pada `conninfo` tidak dikutip untuk libpq. Diperbaiki memakai `psycopg.conninfo.make_conninfo(...)` pada `e3ca187`, diuji ulang (`5 passed`, `gitleaks` 0 kebocoran, Trivy `0 CRITICAL/HIGH`), lalu dideploy ulang hingga `deployment/catalog` berhasil rollout (`1/1 Running`).

## Jalur penuh HTTPS staging (`CLIENT-01` dan laptop)

- Waktu UTC dan commit yang diuji — `2026-12-16 03:22:24`–`03:22:27 UTC` (`e3ca187` + manifest `deploy/`)
- Node, lingkungan dan versi — `CLIENT-01` (`curl 8.14.1`), laptop operator (`curl` via Tailscale `10.77.20.10/32`), `K3S-01` (`v1.37.3+k3s1`, Traefik `3.7.19`), `DB-01` (PostgreSQL `16.16`)
- Langkah atau perintah — Menerapkan `k3s kubectl apply -k deploy/overlays/staging`, menunggu rollout `deployment/catalog`, lalu menjalankan `curl --fail --show-error --cacert lab-ca.crt --resolve staging.lab.test:443:10.77.20.10 https://staging.lab.test/products/SKU-001` dari `CLIENT-01` dan laptop.
- Hasil yang diharapkan — Kedua klien memverifikasi TLS lewat `lab-ca.crt` dan menerima `{"sku":"SKU-001","name":"Kopi Uji"}`, sedangkan HTTP port `80` tetap ditolak oleh firewall `R1`.
- Hasil aktual dan tautan bukti — Kedua klien menerima `HTTP/2 200` dengan body `{"sku":"SKU-001","name":"Kopi Uji"}` dan header `x-app-version: 0.1.0`; port `80` dari `CLIENT-01` timeout (`EXIT=28`). [Tangkapan layar HTTPS](https.png) · [Log verifikasi](verifikasi.txt)
- Kesimpulan — lulus

## Verifikasi TLS database (`pg_stat_ssl`), NetworkPolicy, dan RBAC non-admin

- Waktu UTC dan commit yang diuji — `2026-12-16 03:22:36 UTC`
- Node, lingkungan dan versi — `DB-01` (`pg_stat_ssl` & `pg_stat_activity`), `K3S-01` (`kube-router` NetworkPolicy & `staging-deployer` RBAC)
- Langkah atau perintah — Memeriksa sesi `api_stg` pada `DB-01`, menjalankan pod tanpa label `app: catalog` (`netpol-probe`, `mirrored-library-busybox:1.38.0`) untuk menguji akses ke `10.77.30.10:5432` dan `catalog:80`, serta menguji hak `staging-deployer.kubeconfig`.
- Hasil yang diharapkan — PostgreSQL mencatat koneksi `api_stg` memakai TLS (`ssl = t`), pod tanpa izin gagal mengakses DB dan service `catalog`, serta kubeconfig `staging-deployer` dibatasi ke resource deploy di `staging` tanpa akses `secrets` atau namespace lain.
- Hasil aktual dan tautan bukti — `DB-01` mencatat `datname=catalog_stg`, `usename=api_stg`, `client_addr=10.77.20.10`, `ssl=t`, `version=TLSv1.3`, `cipher=TLS_AES_256_GCM_SHA384`. Pod `netpol-probe` (setelah `kube-router` selesai sinkronisasi aturan pod) ditolak ke `10.77.30.10:5432` (`EXIT=1`) dan ke `catalog` (`EXIT=1`). Kubeconfig `staging-deployer` bisa membaca `deployment/catalog` di `staging` tetapi mendapat `Forbidden` pada `secrets` maupun `default`. Sumber daya host `R1` saat beban staging aktif: `MemAvailable` `3.1Gi`, CPU idle `92%–96%`, disk host tersisa `8.9G` (catatan: di bawah ambang 10 GiB karena direktori lab lama di `/home/ubuntu`). [Tangkapan layar DB TLS & isolasi](db-tls.png) · [Log verifikasi](verifikasi.txt)
- Kesimpulan — lulus
