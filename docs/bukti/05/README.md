# Bukti tahap 05 · API katalog

Layanan FastAPI katalog ([main.py](../../../app/src/catalog_api/main.py), [db.py](../../../app/src/catalog_api/db.py)) dibangun dari satu kode sumber agar dapat dijalankan pada lingkungan `staging` maupun `prod` melalui konfigurasi variabel lingkungan (dengan pool koneksi maksimal `3` dan `sslmode=verify-full`).

- **Commit sumber artefak** — `e3ca187c290faa310a3137bc1b853bbbd29d40e9` (`e3ca187`, perbaikan `make_conninfo` dari build awal `5859001`)
- **Arsip OCI (di luar Git)** — `local/stage05/catalog-api-0.1.0-linux-amd64.oci.tar` (`linux/amd64`)
- **Checksum arsip tar (SHA-256)** — `446dbd07758c96f7935f8e6d0d6f27da895c22bf353bd30447289cf7f8a3e926` (memverifikasi integritas berkas `.tar` saat transfer ke host/VM)
- **Digest manifest OCI** — `sha256:cfacc3575bf8d7643d79eb7819ea35f77dd48233e30333c5891b4dfaf749aba8` (identitas konten manifest `application/vnd.oci.image.manifest.v1+json` yang dipakai runtime containerd/K3s untuk memastikan rilis yang sama persis)

## Tes otomatis dan pemeriksaan rahasia

- Waktu UTC dan commit yang diuji — `2026-12-16 02:30:54 UTC` (`5859001`)
- Node, lingkungan dan versi — Laptop operator (WSL Ubuntu 24.04, Python `3.12.3`, `pytest 8.4.2`, `gitleaks`)
- Langkah atau perintah — Menjalankan `pytest -v` pada [test_api.py](../../../app/tests/test_api.py) (menguji `/livez`, `/readyz` sehat dan terputus `503`, `/products/{sku}` ditemukan `200`, tidak ditemukan `404`, DB terputus `503`, batas pool `3`, dan format log JSON UTC tanpa kredensial) serta `gitleaks git /repo --no-banner`.
- Hasil yang diharapkan — Seluruh 5 pengujian kontrak dan logging lulus, serta 0 kebocoran rahasia pada riwayat Git.
- Hasil aktual dan tautan bukti — `5 passed in 4.95s`; `gitleaks` memindai `15 commits` (`~184.32 KB`) dengan hasil `no leaks found`. [Tangkapan layar tes](tes.png) · [Log verifikasi](verifikasi.txt)
- Kesimpulan — lulus

## Build image OCI Linux amd64, verifikasi non-root, dan pemindaian Trivy

- Waktu UTC dan commit yang diuji — `2026-12-16 02:26`–`02:32 UTC` (`5859001`)
- Node, lingkungan dan versi — Laptop operator (WSL `podman 4.9.3`, `aquasec/trivy`, multi-stage [Dockerfile](../../../app/Dockerfile))
- Langkah atau perintah — Membangun image OCI `linux/amd64` dengan label `org.opencontainers.image.revision`, mengecek user kontainer (`id`), mengekspor arsip OCI (`podman save --format oci-archive`), menghitung SHA-256 arsip, membaca digest manifest dari `index.json`, dan memindai image dengan `trivy image --severity CRITICAL,HIGH --ignore-unfixed`.
- Hasil yang diharapkan — Kontainer berjalan sebagai pengguna non-root, image terlacak ke commit sumber, arsip OCI serta digest manifest tercatat, dan tidak ada temuan `CRITICAL`/`HIGH`.
- Hasil aktual dan tautan bukti — Scan awal pada `b11e0dc` menemukan 1 `HIGH` (`CVE-2025-47273` pada `setuptools 70.3.0` di bundel `ensurepip` base image). Setelah [Dockerfile](../../../app/Dockerfile) diperbarui pada `5859001` untuk menghapus `ensurepip` dan `pip` dari tahap `runtime`, build ulang menghasilkan `uid=10001(appuser)`, `arch=amd64 os=linux`, `rev=5859001ef2b3313d0e4c51ddd463764e34b3d86e`, checksum tar `3d232d59...`, digest manifest `sha256:d151f3caf41fe8f30624c96ccd3e051e0cb1d6a0b6ad3c7d676e51c4423f1233`, dan Trivy `Targets=2 CRITICAL/HIGH_Vulns=0 Secrets=0 EXIT=0`. Pada perbaikan `make_conninfo` (`e3ca187`, `2026-12-16 03:10 UTC`), `pytest` (`5 passed`), `gitleaks` (`17 commits`, `no leaks found`), dan Trivy (`0 CRITICAL/HIGH`) kembali lulus dengan checksum tar `446dbd07...` dan digest manifest `sha256:cfacc3575bf8d7643d79eb7819ea35f77dd48233e30333c5891b4dfaf749aba8`. [Tangkapan layar image](image.png) · [Log verifikasi](verifikasi.txt)
- Kesimpulan — lulus
