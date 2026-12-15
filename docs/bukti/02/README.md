# Bukti tahap 02 · Akses privat

## Perubahan pada 15 Desember 2026

- R1 sudah terdaftar di tailnet. GNS3 Server dan GUI Windows memakai versi `2.2.61`. API server mendengarkan pada alamat tailnet di port 3080 dan memerlukan autentikasi. Dua proyek lama terdeteksi.
- Grant dari alamat Tailscale laptop operator ke alamat Tailscale R1 ditambah TCP 22. Akses yang sudah ada ke TCP 3080, 5000, 5005, 5007, dan 5009 dipertahankan. [Referensi grants](https://tailscale.com/docs/features/access-control/grants)
- Kunci publik operator ditambahkan ke akun `ubuntu`. Host key diverifikasi melalui Session Manager dan disimpan sebagai entri khusus R1 di luar Git.
- Security group `lab2-reuse-router` dipasang pada R1 setelah SSH privat berhasil dan pemeriksaan listener TCP 80 serta 443 kosong. Security group lama dilepas dari R1. Security group baru memiliki nol aturan masuk. Session Manager tetap online. [Tangkapan layar AWS CloudShell](akses-aws.png)

## Pengujian

Dua sesi SSH independen dari laptop lulus setelah peralihan security group. Akun operator bisa mengakses `/dev/kvm`. Permintaan dari laptop tanpa kredensial ke API proyek menghasilkan HTTP 401. Permintaan dengan kredensial melalui sesi SSH menghasilkan HTTP 200 dan membaca jumlah proyek. [Keluaran terminal asli](akses-lokal.txt)

HTTP 401 membuktikan autentikasi GNS3 aktif. Uji kebijakan Tailscale juga tersimpan dan lulus saat disimpan. Uji itu mengharuskan satu identitas nonoperator ditolak menuju R1 pada port 22 dan 3080. Identitasnya sudah terdaftar pada tailnet. [Referensi uji kebijakan](https://tailscale.com/docs/features/access-control/grants/grants-explained)

Uji jaringan langsung dari perangkat tailnet lain masih tertunda karena perangkat yang terlihat dari laptop sedang offline. Uji kebijakan memeriksa hasil evaluasi grant.

GNS3 Desktop berhasil membuka proyek lama **Phase 1 - VLAN staging** sebagai sarana uji akses. Hanya VPCS `CLIENT-01` yang dinyalakan untuk uji. Konsol Solar-PuTTY menampilkan prompt `CLIENT-01>` lewat TCP 5016. Setelah uji, VPCS kembali berhenti dan TCP 5016 dicabut dari grant laptop operator. Topologi lama tetap tersimpan. [Kanvas GNS3 Desktop](operator.png) · [Konsol VPCS](konsol.png)

Playbook dijalankan dua kali dari WSL lewat SSH Tailscale. Kedua run menghasilkan `ok=3 changed=0 unreachable=0 failed=0`. Untuk mengulang, gunakan inventaris lokal dengan grup `r1`, host bernama `router`, alamat tailnet R1, dan pengguna `ubuntu`. Simpan kunci SSH dan inventaris di luar Git. [Playbook akses privat](../../../infra/ansible/private-access.yml)

Uji restore snapshot Tahap 01 dilewati sesuai arahan. Snapshot tetap tersedia.
