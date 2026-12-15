# Bukti tahap 01 · Fondasi AWS

## Validasi Terraform di komputer lokal

- Waktu dan versi Terraform tercatat pada keluaran terminal.
- `terraform fmt -check` dan `terraform validate` keluar dengan kode 0.
- Satu pengujian dengan provider tiruan lulus. Uji memeriksa bahwa security group berada di VPC EC2 yang dipakai ulang, aturan masuk kosong dan policy SSM terpasang pada IAM role yang disiapkan.
- Keluaran disimpan sebagai teks karena validasi berjalan di terminal noninteraktif. [Log validasi lokal](validasi-lokal.txt)

## Pengujian pada AWS

Plan AWS menyiapkan empat resource akses. Setelah apply, plan ulang keluar dengan kode 0. [Tangkapan layar terminal CloudShell](plan.png)

Stack uji yang sempat membuat EC2 tambahan telah dihapus. Inventaris AWS setelah pembersihan menunjukkan EC2 lab lama tetap berjalan dengan volume root gp3 50 GiB yang sama. IAM profile SSM baru diasosiasikan ke EC2 lama. Security group privat tersedia untuk peralihan akses setelah akses SSM dan kebutuhan layanan lama diverifikasi.

Sesi Session Manager ke EC2 lama berhasil setelah SSM Agent disegarkan. Pemeriksaan di sesi menunjukkan `/dev/kvm` dengan grup `kvm`, RAM 7,6 GiB, dan ruang kosong root 12 GiB. Ruang itu menjadi batas awal sebelum menambah disk guest atau image. Cadangkan dan periksa data lama sebelum membersihkan ruang. [Tangkapan layar terminal Session Manager](kvm.png)

**Kesimpulan.** Fondasi lulus pemeriksaan Terraform, Session Manager, dan KVM. Peralihan security group dan pembersihan layanan lama dijadwalkan bersama pengujian akses privat.

## Cadangan data lama

Cadangan mencakup volume root EBS gp3 50 GiB pada `devsecops-lab`. Instance tetap berjalan selama pencadangan. Perintah `sync` berhasil lewat SSM sebelum snapshot diminta. Pemeriksaan host tidak menemukan proses PostgreSQL, guest QEMU, atau mount jaringan yang aktif.

Snapshot sumber diminta pada 15 Desember 2026 pukul 04.36 UTC. Karena volume sumber belum terenkripsi, snapshot disalin dengan enkripsi aktif di `us-east-1`. Salinan dapat ditemukan dengan tag `Name=lab2-r1-legacy-root-backup`. Pemeriksaan pada pukul 05.36 UTC menunjukkan status `completed` pada 100%, ukuran 50 GiB, dan daftar izin berbagi kosong. Snapshot sementara dihapus setelah salinan lulus pemeriksaan. EC2 lama tetap berjalan dan volume root yang sama masih terpasang. [Tangkapan layar verifikasi AWS](backup-ebs.png)

Snapshot menangkap blok yang sudah ditulis ke volume saat permintaan dibuat. Uji pemulihan file dan validasi aplikasi belum dilakukan. Pertahankan volume aktif ketika memeriksa cadangan. [Panduan snapshot EBS](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-creating-snapshot.html)
