# Bukti tahap 01 · Fondasi AWS

## Validasi Terraform di komputer lokal

- Waktu dan versi Terraform tercatat pada keluaran terminal.
- `terraform fmt -check` dan `terraform validate` keluar dengan kode 0.
- Satu pengujian dengan provider tiruan lulus. Uji memeriksa IMDSv2, aturan masuk, jenis instance, nested virtualization dan enkripsi disk.
- Keluaran disimpan sebagai teks karena validasi berjalan di terminal noninteraktif. [Log validasi lokal](validasi-lokal.txt)

## Pengujian pada AWS

Plan akun AWS, koneksi Session Manager dan pemeriksaan `/dev/kvm` masih tertunda. Tangkapan layar akan diambil saat pengujian langsung berjalan.
