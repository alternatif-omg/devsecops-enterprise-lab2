# Bukti Tahap 08 - Gangguan dan pemulihan

Bukti pengujian dampak gangguan replika aplikasi `staging`, pemulihan otomatis, serta backup `pg_dump -Fc` terenkripsi di luar EC2 dan restore ke database terpisah `catalog_restore`.

## Uji Gangguan Terukur (`staging`)

- **Waktu UTC dan commit yang diuji** — `2026-12-16T04:14:18Z`–`04:15:05Z`, commit `465b62e`.
- **Node, lingkungan dan versi** — `CLIENT-01` (sumber probe HTTPS tiap 5 detik), `K3S-01` (`staging` Rilis B `0.2.0`, `prod` Rilis A `0.1.0`), `R1` (`lab2_segments` aktif).
- **Langkah atau perintah** — Sampling HTTPS `staging.lab.test` dan `prod.lab.test` dari `CLIENT-01` tiap 5 detik; `kubectl -n staging scale deployment/catalog --replicas=0` selama dua interval (`04:14:23Z`–`04:14:33Z`), lalu `kubectl apply -k deploy/overlays/staging` untuk mengembalikan 1 replika.
- **Hasil yang diharapkan** — `staging` mengembalikan error saat replika nol lalu pulih ke `200 OK` (`Kopi Uji`), sementara seluruh sampel `prod` tetap `200 OK` (`Kopi Reguler`).
- **Hasil aktual dan tautan bukti** — `staging` mencatat 3 sampel `503` (`no available server`) pada `04:14:28Z`, `04:14:33Z`, `04:14:40Z` dan kembali stabil 3 sampel `200 OK` (`Kopi Uji`) berturut-turut pada `04:14:55Z` (**waktu pulih 27 detik** sejak kegagalan pertama), cocok dengan event `ScalingReplicaSet`/`SuccessfulCreate`/`Started` pada pod `catalog-799f6b5b5c-srs9w` serta log JSON UTC aplikasi. Seluruh 10 sampel `prod.lab.test` selama uji tetap `200 OK` (`Kopi Reguler`). Penggunaan host saat uji: `R1` `MemUsed=4756/7776Mi` (`DiskAvail=8.8G`), `K3S-01` `MemUsed=1110/2966Mi` (`DiskAvail=6.5G`). Lihat ![Uji gangguan dan pemulihan staging](gangguan.png).
- **Kesimpulan** — Lulus.

![Uji gangguan terukur dan pemulihan staging](gangguan.png)

## Backup Terenkripsi & Restore ke Database Terpisah (`catalog_restore`)

- **Waktu UTC dan commit yang diuji** — `2026-12-16T04:13:09Z`–`04:13:34Z`, commit `465b62e`.
- **Node, lingkungan dan versi** — `DB-01` (PostgreSQL `16.16`), `R1` (jalur transfer privat), laptop operator (penyimpanan eksternal terenkripsi di `local/stage08/`, di luar Git), serta `CLIENT-01` & laptop untuk verifikasi `prod`.
- **Langkah atau perintah** — `pg_dump -Fc catalog_stg` lalu enkripsi AES-256-CBC PBKDF2 (`4528 B`), transfer ke luar EC2 (`local/stage08/catalog_stg.dump.enc`) dan verifikasi SHA-256 (`fa1583e09aa66c7ca91f9e1ce010bd8b0450a7d3cdd55a5c2779049879de9ebe`), transfer kembali dan verifikasi SHA-256 di `DB-01`, lalu `pg_restore --exit-on-error --dbname=catalog_restore` pada database kosong terpisah.
- **Hasil yang diharapkan** — Checksum arsip terenkripsi cocok di seluruh transfer, `catalog_restore` cocok dengan `catalog_stg` (jumlah baris, `SKU-001`, dan checksum hasil kueri terurut), dan `prod` tetap melayani `Kopi Reguler`.
- **Hasil aktual dan tautan bukti** — Usia backup saat restore: **13 detik**; durasi restore hingga validasi selesai: **9 detik**. Sumber `catalog_stg` maupun target `catalog_restore` sama-sama mencatat `rows=1`, `SKU-001:Kopi Uji`, dan prefix SHA-256 kueri terurut `e94be36a193db003...`. Endpoint `prod.lab.test` tetap mengembalikan `HTTP/2 200` `x-app-version: 0.1.0` `{"sku":"SKU-001","name":"Kopi Reguler"}` dari `CLIENT-01` dan laptop. Lihat ![Backup terenkripsi dan restore terisolasi](restore.png).
- **Kesimpulan** — Lulus.

![Backup terenkripsi dan restore ke catalog_restore](restore.png)

Catatan: Cakupan Tahap 08 terbatas pada gangguan aplikasi `staging` dan pemulihan database ke `catalog_restore` terpisah; `R1` tetap merupakan single point of failure bagi jalur jaringan lab. Log lengkap tersedia di [verifikasi.txt](verifikasi.txt).
