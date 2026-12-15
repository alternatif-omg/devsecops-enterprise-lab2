# Bukti tahap 03 · Jaringan awal

Proyek `private-lab` dibuat dari kanvas kosong di server GNS3 yang sama. Cloud node `R1-EC2` memetakan tiga TAP milik router Linux. VPCS `PROBE-01` terhubung ke `tap-client` untuk memeriksa sambungan awal. Proyek lama tetap tersimpan.

| Port Cloud | Gateway | Keadaan saat uji awal |
| --- | --- | --- |
| `tap-client` | `10.77.10.1/24` | Link aktif ke `PROBE-01` |
| `tap-app` | `10.77.20.1/24` | Gateway terpasang, tanpa guest |
| `tap-db` | `10.77.30.1/24` | Gateway terpasang, tanpa guest |

`PROBE-01` memakai `10.77.10.10/24` dan menerima tiga balasan ICMP dari gateway di segmen yang sama. Probe belum diberi default route. Pemeriksaan dijalankan dari sesi SSH melalui konsol VPCS. [Keluaran ping asli](probe-gateway.txt) · [Tangkapan layar terminal R1](tap-r1.png)

Ansible memasang konfigurasi TAP persisten melalui systemd-networkd. Pengulangan menghasilkan `ok=3 changed=0 unreachable=0 failed=0`. [Playbook TAP](../../../infra/ansible/lab-taps.yml)

**Status.** Sambungan segmen klien lulus. Firewall antarsegmen, guest aplikasi dan database, serta subnet route Tailscale belum diuji. [Ekspor topologi awal](../../../network/gns3/private-lab.gns3)
