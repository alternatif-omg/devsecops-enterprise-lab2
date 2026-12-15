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
