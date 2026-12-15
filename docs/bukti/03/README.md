# Bukti tahap 03 · Router dan GNS3

Proyek `private-lab` di server GNS3 `2.2.61` menghubungkan Cloud node `R1-EC2` ke tiga segmen terpisah (`tap-client`, `tap-app`, `tap-db`). Kedua VM Ubuntu 24.04 minimal (`K3S-01` dan `DB-01`) menggunakan firmware UEFI (`uefi: true`), antarmuka disk `virtio` untuk disk sistem (`hda`) dan disk seed `CIDATA` (`hdb`), serta alamat statis melalui `cloud-init`.

| Port Cloud | Gateway | Node GNS3 | Alamat Guest | Status |
| --- | --- | --- | --- | --- |
| `tap-client` | `10.77.10.1/24` | `CLIENT-01` (`alpine:3.22`) | `10.77.10.10/24` | Berjalan dan teruji |
| `tap-app` | `10.77.20.1/24` | `K3S-01` (QEMU UEFI + VirtIO) | `10.77.20.10/24` | Berjalan dan teruji |
| `tap-db` | `10.77.30.1/24` | `DB-01` (QEMU UEFI + VirtIO) | `10.77.30.10/24` | Berjalan dan teruji |

## Uji gateway awal (probe VPCS)

- Waktu UTC dan commit yang diuji — `2026-12-15 07:17:38 UTC` (`85d2e9d`)
- Node, lingkungan dan versi — `PROBE-01` (VPCS), `R1-EC2`, GNS3 `2.2.61`
- Langkah atau perintah — `ip 10.77.10.10/24` lalu `ping 10.77.10.1 -c 3`
- Hasil yang diharapkan — Tiga balasan ICMP dari `10.77.10.1`.
- Hasil aktual dan tautan bukti — Tiga balasan ICMP diterima (`0.052`–`0.165 ms`). Playbook TAP lulus pengulangan dengan `ok=3 changed=0 failed=0`. [Keluaran ping asli](probe-gateway.txt) · [Tangkapan layar terminal R1](tap-r1.png) · [Playbook TAP](../../../infra/ansible/lab-taps.yml)
- Kesimpulan — lulus

## Boot VM guest dan SSH ProxyJump

- Waktu UTC dan commit yang diuji — `2026-12-15 07:50`–`07:56 UTC` (`85d2e9d` + pembaruan topologi UEFI/VirtIO)
- Node, lingkungan dan versi — `K3S-01`, `DB-01` (Ubuntu 24.04 minimal cloudimg), `R1`
- Langkah atau perintah — Mengubah properti QEMU `K3S-01` dan `DB-01` dari SeaBIOS/IDE (`uefi: false`, `hdb_disk_interface: ide`) menjadi `uefi: true` dan `hdb_disk_interface: virtio`, memboot ulang kedua VM, memeriksa `cloud-init status --wait`, serta menguji SSH dari `R1` dan SSH `ProxyJump` dari laptop operator melalui `R1`.
- Hasil yang diharapkan — Kedua VM boot tanpa error `This is not a bootable disk`, `cloud-init` selesai (`status: done`), alamat `10.77.20.10` dan `10.77.30.10` aktif di `lab0`, dan SSH `ProxyJump` berhasil.
- Hasil aktual dan tautan bukti — Kedua VM boot dengan OVMF (`OVMF_CODE_4M.fd`), `cloud-init` selesai, `df -h /` menunjukkan `20%` terpakai (`1.9G` kosong per VM), `free -h` di R1 menunjukkan `5.9Gi` `available`, dan SSH langsung dari R1 maupun `ProxyJump` dari laptop berhasil ke `k3s-01` dan `db-01`. [Skrip seed guest](../../../network/gns3/prepare-guest-seeds.sh) · [Ekspor topologi](../../../network/gns3/private-lab.gns3)
- Kesimpulan — lulus

## Matriks firewall antarsegmen pada R1

- Waktu UTC dan commit yang diuji — `2026-12-15 07:53:49`–`07:54:01 UTC` (`85d2e9d`)
- Node, lingkungan dan versi — `R1` (`nftables` tabel `inet lab2_segments`), `CLIENT-01`, `K3S-01`, `DB-01`
- Langkah atau perintah — Menjalankan pemeriksaan `ip -br -4 address show`, `ip route get`, `sysctl net.ipv4.ip_forward`, SSH kontrol dari `R1`, lalu menguji koneksi dari `CLIENT-01` (`443` ke `K3S-01` dengan listener sementara, `22` ke `K3S-01`, `5432` ke `DB-01`) dan dari `K3S-01` (`5432` dan `22` ke `DB-01` dengan listener sementara di `5432`), sambil membandingkan counter `nft list table inet lab2_segments` sebelum dan sesudah uji.
- Hasil yang diharapkan — `CLIENT-01` memilih gateway `10.77.10.1`, koneksi yang diizinkan (`CLIENT-01 -> K3S-01:443` dan `K3S-01 -> DB-01:5432`) berhasil, koneksi terlarang (`CLIENT-01 -> K3S-01:22`, `CLIENT-01 -> DB-01:5432`, `K3S-01 -> DB-01:22`) ditolak, dan counter `nftables` naik sesuai aturan.
- Hasil aktual dan tautan bukti — Semua jalur teruji sesuai matriks: `CLIENT-01 -> K3S-01:443` menerima `OK_K3S_443` (counter `accept` `+1`), `K3S-01 -> DB-01:5432` menerima `OK_DB_5432` (counter `accept` `+1`), `CLIENT-01 -> K3S-01:22` timeout (counter `lab2-client-ssh-denied` `+3` paket), dan `CLIENT-01 -> DB-01:5432` serta `K3S-01 -> DB-01:22` timeout (counter `iifname @ports drop` `+6` paket). [Log matriks router](router-matrix.txt) · [Playbook routing](../../../infra/ansible/lab-routing.yml) · [Aturan nftables](../../../infra/ansible/files/lab-forward.nft)
- Kesimpulan — lulus (pending bukti visual `03/gns3.png`, `03/router.png`, serta uji ulang setelah reboot host R1)

## Subnet router Tailscale (`10.77.20.10/32`)

- Waktu UTC dan commit yang diuji — `2026-12-15 07:52 UTC` (`85d2e9d`)
- Node, lingkungan dan versi — `R1` (`tailscaled`), laptop operator (`RouteAll: True`)
- Langkah atau perintah — Memeriksa `AdvertiseRoutes` di `R1`, `PrimaryRoutes` di peer laptop, `route print 10.77.20.10`, serta percobaan TCP dari laptop ke `10.77.20.10` port `443`, `22`, dan `6443`.
- Hasil yang diharapkan — Rute `10.77.20.10/32` disetujui di konsol admin Tailscale, TCP `443` diizinkan melalui grant, dan port `22`/`6443` ditolak.
- Hasil aktual dan tautan bukti — `R1` sudah mengiklankan `["10.77.20.10/32"]` dan laptop mengaktifkan `RouteAll: True`, namun `PrimaryRoutes` masih `None` dan `route print 10.77.20.10` kosong sehingga koneksi TCP ke `10.77.20.10` timeout dari laptop. Menunggu approval subnet route dan verifikasi grant TCP 443 di admin console Tailscale.
- Kesimpulan — tertunda
