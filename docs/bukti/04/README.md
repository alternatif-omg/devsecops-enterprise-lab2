# Bukti tahap 04 · PostgreSQL

PostgreSQL 16 (`16.16`) dipasang secara offline pada `DB-01` (`10.77.30.10`) dengan data persisten di `/var/lib/postgresql`, `listen_addresses = 'localhost, 10.77.30.10'`, TLS wajib (`ssl = on`, `TLSv1.2+`, sertifikat server dengan SAN `DNS:db-01.lab.internal`, `DNS:db-01`, `IP:10.77.30.10`, `IP:127.0.0.1`), dan `password_encryption = scram-sha-256`.

| Lingkungan | Database | Role migrasi | Role aplikasi | Produk `SKU-001` |
| --- | --- | --- | --- | --- |
| staging | `catalog_stg` | `migrator_stg` | `api_stg` | `Kopi Uji` |
| prod | `catalog_prod` | `migrator_prod` | `api_prod` | `Kopi Reguler` |

## Idempotensi konfigurasi Ansible

- Waktu UTC dan commit yang diuji — `2026-12-16 02:03`–`02:11 UTC` (basis `f06c4ca`)
- Node, lingkungan dan versi — `router` (`R1`), `db-01` (PostgreSQL `16.16`), `k3s-01` (`psql` `16.16`), WSL Ansible via `ProxyJump`
- Langkah atau perintah — Menjalankan [playbook PostgreSQL](../../../infra/ansible/db-postgres.yml) dua kali berturut-turut bersama [helper provisioning](../../../infra/ansible/files/pg-provision.py) dan [migrasi SQL](../../../app/migrations/001_create_products.sql). Kredensial dan sertifikat CA/server disimpan di luar Git (`local/pki/`, `local/stage04/`).
- Hasil yang diharapkan — Konfigurasi PostgreSQL, PKI TLS, `pg_hba.conf`, role migrasi vs role aplikasi, pencabutan `CONNECT` dari `PUBLIC`, migrasi, seed, serta profil klien `service=staging` dan `service=prod` (`sslmode=verify-full`) stabil tanpa perubahan pada run kedua.
- Hasil aktual dan tautan bukti — Run 2 selesai dengan `db-01: ok=8 changed=0 failed=0`, `k3s-01: ok=5 changed=0 failed=0`, `router: ok=2 changed=0 failed=0`.
- Kesimpulan — lulus

## Persistensi data setelah restart DB-01

- Waktu UTC dan commit yang diuji — `2026-12-16 02:12`–`02:14 UTC` (pasca-reboot `DB-01`, `up 1 min`)
- Node, lingkungan dan versi — `DB-01` (`10.77.30.10`), `K3S-01` (`10.77.20.10`), PostgreSQL `16.16`
- Langkah atau perintah — Mereboot `DB-01` (`systemctl reboot`), lalu dari `K3S-01` memeriksa listener `5432` dan menjalankan `psql "service=staging"` serta `psql "service=prod"` dengan `sslmode=verify-full`.
- Hasil yang diharapkan — `DB-01` hanya mendengarkan `127.0.0.1:5432` dan `10.77.30.10:5432`, dan kedua lingkungan membaca `SKU-001` masing-masing setelah restart.
- Hasil aktual dan tautan bukti — `DB-01` (`up 1 min`) mendengarkan `10.77.30.10:5432` dan `127.0.0.1:5432`; `service=staging` membaca `catalog_stg | api_stg | Kopi Uji` dan `service=prod` membaca `catalog_prod | api_prod | Kopi Reguler`. [Tangkapan layar persistensi](persistensi.png) · [Log verifikasi](verifikasi.txt)
- Kesimpulan — lulus

## Isolasi lintas lingkungan, pembatasan role, dan blokir klien

- Waktu UTC dan commit yang diuji — `2026-12-16 02:14:16 UTC`
- Node, lingkungan dan versi — `K3S-01` (`10.77.20.10`), `CLIENT-01` (`10.77.10.10`), `DB-01` (`10.77.30.10`)
- Langkah atau perintah — Menguji dari `K3S-01`: `psql "service=staging dbname=catalog_prod"`, `psql "service=prod dbname=catalog_stg"`, koneksi non-TLS `sslmode=disable`, `INSERT` sebagai `api_stg`, serta uji TCP `5432` dari `CLIENT-01` (`nc -vz -w 3 10.77.30.10 5432`).
- Hasil yang diharapkan — Kedua arah akses silang ditolak oleh `pg_hba.conf` setelah handshake TLS terverifikasi (bukan gagal sertifikat), koneksi tanpa TLS ditolak, hak tulis role aplikasi ditolak, dan `CLIENT-01` tidak bisa menjangkau `5432`.
- Hasil aktual dan tautan bukti — Kedua akses silang ditolak dengan `FATAL: pg_hba.conf rejects connection for host "10.77.20.10", user "...", database "...", SSL encryption`; `sslmode=disable` ditolak dengan `... no encryption`; `INSERT` ditolak dengan `ERROR: permission denied for table products`; `CLIENT-01` mengalami `Operation timed out`. [Tangkapan layar isolasi](isolasi.png) · [Log verifikasi](verifikasi.txt)
- Kesimpulan — lulus
