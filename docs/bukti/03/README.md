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

- Waktu UTC dan commit yang diuji — `2026-12-15 07:50`–`07:56 UTC` (`0af41fb`)
- Node, lingkungan dan versi — `K3S-01`, `DB-01` (Ubuntu 24.04 minimal cloudimg), `R1`
- Langkah atau perintah — Mengubah properti QEMU `K3S-01` dan `DB-01` dari SeaBIOS/IDE (`uefi: false`, `hdb_disk_interface: ide`) menjadi `uefi: true` dan `hdb_disk_interface: virtio`, memboot ulang kedua VM, memeriksa `cloud-init status --wait`, serta menguji SSH dari `R1` dan SSH `ProxyJump` dari laptop operator melalui `R1`.
- Hasil yang diharapkan — Kedua VM boot tanpa error `This is not a bootable disk`, `cloud-init` selesai (`status: done`), alamat `10.77.20.10` dan `10.77.30.10` aktif di `lab0`, dan SSH `ProxyJump` berhasil.
- Hasil aktual dan tautan bukti — Kedua VM boot dengan OVMF (`OVMF_CODE_4M.fd`), `cloud-init` selesai, `df -h /` menunjukkan `20%` terpakai (`1.9G` kosong per VM), `free -h` di R1 menunjukkan `5.9Gi` `available`, dan SSH langsung dari R1 maupun `ProxyJump` dari laptop berhasil ke `k3s-01` dan `db-01`. [Skrip seed guest](../../../network/gns3/prepare-guest-seeds.sh) · [Ekspor topologi](../../../network/gns3/private-lab.gns3)
- Kesimpulan — lulus

## Subnet router Tailscale (`10.77.20.10/32`)

- Waktu UTC dan commit yang diuji — `2026-12-15 08:35`–`08:41 UTC` (`0af41fb`)
- Node, lingkungan dan versi — `R1` (`tailscaled`), laptop operator (`RouteAll: True`), `K3S-01`
- Langkah atau perintah — Menyetujui rute subnet `10.77.20.10/32` pada `R1`, menambahkan aturan `grants` (`tcp:443`) dan `tests` pada policy Tailscale, memeriksa tabel rute laptop, lalu menguji koneksi TCP dari laptop ke `10.77.20.10` port `443` (dengan listener uji sementara), `22`, dan `6443`.
- Hasil yang diharapkan — Rute `10.77.20.10/32` diterima laptop, TCP `443` berhasil menuju `K3S-01` dengan sumber SNAT router `10.77.20.1`, counter `tailscale0 -> tap-app 443` naik, serta port `22` dan `6443` ditolak.
- Hasil aktual dan tautan bukti — `PrimaryRoutes` bernilai `['10.77.20.10/32']`, tabel rute laptop memuat `10.77.20.10/32` lewat Tailscale, TCP `443` berhasil menerima `OK_TS_443` / `OK_K3S_443 src=10.77.20.1` (`0.49`–`0.53s`), counter `tailscale0 -> tap-app 443` naik `0 -> 1`, sedangkan port `22` dan `6443` timeout (`3.01`–`3.02s`). [Log matriks router](router-matrix.txt)
- Kesimpulan — lulus

## Matriks firewall antarsegmen dan ketahanan reboot R1

- Waktu UTC dan commit yang diuji — `2026-12-15 07:53`–`07:54 UTC` (pra-reboot) dan `2026-12-15 08:39`–`08:41 UTC` (pasca-reboot `R1`, `up 2 min`) (`0af41fb`)
- Node, lingkungan dan versi — `R1` (`systemd-networkd`, `lab2-forward.service`, `nftables` `inet lab2_segments`), `CLIENT-01`, `K3S-01`, `DB-01`
- Langkah atau perintah — Mereboot host `R1`, memastikan ketiga TAP, `net.ipv4.ip_forward = 1`, `lab2-forward`, `gns3server`, dan `tailscaled` aktif otomatis, menyalakan ulang seluruh node `private-lab`, lalu menguji ulang seluruh matriks: `R1 -> guest` SSH, `CLIENT-01 -> K3S-01:443` (izinkan), `K3S-01 -> DB-01:5432` (izinkan), `CLIENT-01 -> K3S-01:22` (tolak), `CLIENT-01 -> DB-01:5432` (tolak), dan `K3S-01 -> DB-01:22` (tolak).
- Hasil yang diharapkan — Setelah reboot `R1`, semua konfigurasi jaringan dan firewall aktif otomatis; klien memilih gateway `10.77.10.1`, koneksi yang diizinkan berhasil, koneksi terlarang ditolak, dan seluruh counter `nftables` naik sesuai aturan.
- Hasil aktual dan tautan bukti — Pasca-reboot `R1`, seluruh layanan aktif otomatis dengan counter awal `0`. Uji ulang menunjukkan `CLIENT-01 -> K3S-01:443` (`+1` accept), `tailscale0 -> K3S-01:443` (`+1` accept), `K3S-01 -> DB-01:5432` (`+1` accept), `CLIENT-01 -> K3S-01:22` timeout (`+3` paket pada `lab2-client-ssh-denied`), serta `CLIENT-01 -> DB-01:5432` dan `K3S-01 -> DB-01:22` timeout (`+6` paket pada `iifname @ports drop`). [Kanvas GNS3 aktif](gns3.png) · [Tangkapan layar rute dan counter](router.png) · [Log matriks router](router-matrix.txt) · [Playbook routing](../../../infra/ansible/lab-routing.yml) · [Aturan nftables](../../../infra/ansible/files/lab-forward.nft)
- Kesimpulan — lulus
