# Topologi GNS3

`private-lab.gns3` adalah ekspor proyek yang berjalan di GNS3 2.2.61. Ekspor ini memuat Cloud node `R1-EC2` (daftar antarmuka dibatasi pada tiga TAP lab yang ada di port mapping) dan tiga node segmen terpisah: `CLIENT-01` (`alpine:3.22`), `K3S-01` (Ubuntu 24.04 minimal, UEFI + VirtIO), dan `DB-01` (Ubuntu 24.04 minimal, UEFI + VirtIO).

Siapkan TAP dan firewall R1 melalui [playbook TAP](../../infra/ansible/lab-taps.yml) dan [playbook routing](../../infra/ansible/lab-routing.yml), serta buat disk seed cloud-init guest melalui [skrip seed guest](prepare-guest-seeds.sh). Cloud harus berjalan pada compute yang memiliki ketiga TAP. Jangan hubungkan Cloud ke antarmuka publik EC2. [Hasil uji tahap 03](../../docs/bukti/03/README.md)
