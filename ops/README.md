# Operational Scripts (`ops/`)

Skrip operasional standar untuk pemeriksaan layanan, backup terenkripsi, verifikasi restore terisolasi, dan isolasi cepat saat insiden. Semua parameter koneksi diteruskan lewat argumen atau variabel lingkungan tanpa menyimpan kredensial di Git.

- `probe-catalog.sh` — Sampling HTTPS berkala ke `staging.lab.test` dan `prod.lab.test` (`direct` maupun lewat `CLIENT-01`) dengan validasi kode HTTP, latensi, dan isi `SKU-001`.
- `backup-db.sh` — Membuat `pg_dump -Fc`, mengenkripsi AES-256-CBC PBKDF2 di `DB-01`, menarik salinan terenkripsi ke luar EC2, dan memverifikasi SHA-256.
- `restore-verify.sh` — Memulihkan arsip backup terenkripsi ke database terpisah (`catalog_restore`, menolak menimpa database aktif) dengan `pg_restore --exit-on-error` serta memeriksa paritas baris, `SKU-001`, dan SHA-256 kueri terurut.
- `contain-incident.sh` — Mengambil cuplikan log/event, mengkarantina deployment (`replicas=0`), dan secara opsional me-redeploy pod bersih dari manifest Kustomize ber-digest tetap (`--redeploy`).
