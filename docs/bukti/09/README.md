# Bukti Tahap 09 - Otomatisasi CI/CD, `ops/`, dan Dokumentasi Global

Bukti verifikasi pipeline GitHub Actions (`.github/workflows/ci.yml`), standarisasi skrip operasional di `ops/`, dan penyusunan dokumentasi berbahasa Inggris (`README.en.md`).

## 1. GitHub Actions CI & Supply-Chain

- **Waktu UTC dan commit yang diuji** — `2026-12-16T05:02Z` (commit `c20d75c`).
- **Node, lingkungan dan versi** — GitHub Actions `ubuntu-latest` (`terraform ~1.12.0`, `ansible-core`, `shellcheck`, `kubectl`, Python `3.12`, `uv`, `gitleaks`, `trivy`).
- **Langkah atau perintah** — Push ke `origin/main` memicu workflow [ci.yml](../../../.github/workflows/ci.yml) dengan 3 job (`IaC, ShellCheck, and Kustomize`, `Secret Scan and API Tests`, `OCI Build, Trivy Scan, and SBOM`), tanpa membuka akses SSH publik ke EC2.
- **Hasil yang diharapkan** — Seluruh job CI lulus hijau dan mengunggah artefak SBOM (`spdx-json`) serta metadata digest OCI; pemeriksaan lokal pra-push juga lulus (`pytest` `5 passed`, `gitleaks` `27 commits no leaks`, `terraform fmt`, dan generasi lokal Trivy SBOM `107 packages`).
- **Hasil aktual dan tautan bukti** — Workflow **CI Security and Verification** pada commit `c20d75c` berstatus **hijau (lulus)** sesuai verifikasi langsung operator pada halaman GitHub Actions repositori privat. Catatan batas: karena repositori privat dan sesi non-interaktif tidak mengakses token web UI GitHub, berkas `ci.png` belum diambil dari browser (log ringkas tercatat di [verifikasi.txt](verifikasi.txt)).
- **Kesimpulan** — Lulus.

## 2. Skrip Operasional (`ops/`) & `shellcheck`

- **Waktu UTC dan commit yang diuji** — `2026-12-16T04:59:01Z`, commit `c20d75c` (persiapan).
- **Node, lingkungan dan versi** — Laptop operator (WSL) + lab `R1` / `K3S-01` / `DB-01`, `koalaman/shellcheck:stable`.
- **Langkah atau perintah** — Menjalankan `shellcheck` pada `ops/{probe-catalog,backup-db,restore-verify,contain-incident}.sh`, lalu menguji eksekusi nyata `probe-catalog.sh --mode direct`, `backup-db.sh`, `restore-verify.sh --target-db catalog_restore`, dan `contain-incident.sh --dry-run`.
- **Hasil yang diharapkan** — `shellcheck` `0` peringatan/error; probe `staging` & `prod` `200 OK`; backup terenkripsi & restore ke `catalog_restore` cocok SHA-256 dan paritas datanya.
- **Hasil aktual dan tautan bukti** — `shellcheck` keluar kode `0`; probe `staging.lab.test` (`Kopi Uji`) & `prod.lab.test` (`Kopi Reguler`) `200 OK`; backup `4528 bytes` terenkripsi & restore `11s` ke `catalog_restore` berstatus `EXACT MATCH` (`rows=1`, `SKU-001:Kopi Uji`). Lihat ![Verifikasi shellcheck dan eksekusi ops](ops.png).
- **Kesimpulan** — Lulus.

![Verifikasi shellcheck dan uji langsung skrip ops](ops.png)

## 3. Dokumentasi Bahasa Inggris (`README.en.md`)

- Tersedia di [README.en.md](../../../README.en.md) dengan diagram alur arsitektur, batas isolasi, tabel hasil terukur, dan penjelasan *trade-offs*, ditautkan dari [README.md](../../../README.md).
- Ringkasan verifikasi tersedia di [verifikasi.txt](verifikasi.txt).
