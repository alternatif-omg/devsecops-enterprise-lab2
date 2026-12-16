# Private Infrastructure Lab

Lab ini mengikuti satu permintaan dari klien di GNS3 sampai ke PostgreSQL. Klien membuka katalog melalui HTTPS, router Linux memeriksa tujuan, lalu K3s meneruskan permintaan ke aplikasi. Pengujian berakhir saat versi yang sama bisa dipromosikan ke prod, dikembalikan ke versi sebelumnya, dan datanya bisa dipulihkan.

[English README](README.en.md) · [Rancangan dasar (Tahap 01–08)](docs/rancangan.md) · [Rancangan lanjutan (Tahap 09–12)](docs/rancangan-lanjutan.md)

**Status — Tahap 01–11 selesai.** Lab end-to-end berjalan privat lewat Tailscale/nftables ke K3s (`staging` & `prod`) dan PostgreSQL `DB-01` ber-TLS penuh, lengkap dengan CI/CD + SBOM, skrip `ops/`, pertahanan L4 3-lapis + Traefik middleware, `CrowdSec` + `auditd`, monitoring `VictoriaMetrics` + `Grafana`, serta *Security Game Day* terukur (multi-IP, *agent hacking*, dan *ransomware* DB `TTD=5s / TTC=9s / RTO=27s / RPO=14s`).

![Kanvas GNS3 private-lab aktif](docs/bukti/03/gns3.png)

## Urutan implementasi

Centang tahap setelah uji lulus dan bukti asli sudah ditautkan di baris yang sama. Kolom terakhir menunjukkan bukti yang perlu diambil. Ganti teksnya dengan tautan saat berkas tersedia.

| Selesai | Tahap | Bukti utama |
| --- | --- | --- |
| [x] | [01 · Fondasi AWS](docs/rancangan.md#01-fondasi-aws) · [cara menjalankan Terraform](infra/terraform/README.md) | [Plan tanpa perubahan, Session Manager, dan KVM](docs/bukti/01/README.md) |
| [x] | [02 · Akses privat](docs/rancangan.md#02-akses-privat) | [Bukti SSH, GNS3 Desktop, kebijakan, dan security group](docs/bukti/02/README.md) |
| [x] | [03 · Router dan GNS3](docs/rancangan.md#03-router-dan-gns3) | [Kanvas GNS3, rute, counter firewall, dan subnet Tailscale](docs/bukti/03/README.md) |
| [x] | [04 · PostgreSQL](docs/rancangan.md#04-postgresql) | [Persistensi pasca-restart, isolasi lintas lingkungan, dan pembatasan role](docs/bukti/04/README.md) |
| [x] | [05 · API katalog](docs/rancangan.md#05-api-katalog) | [Tes kontrak, cek rahasia, scan Trivy, dan identitas image OCI](docs/bukti/05/README.md) |
| [x] | [06 · K3s staging](docs/rancangan.md#06-k3s-staging) | [Respons HTTPS dari klien, TLS database, NetworkPolicy, dan RBAC](docs/bukti/06/README.md) |
| [x] | [07 · Promosi ke prod](docs/rancangan.md#07-promosi-ke-prod) | [Digest yang sama, data berbeda dan rollback](docs/bukti/07/README.md) |
| [x] | [08 · Gangguan dan pemulihan](docs/rancangan.md#08-gangguan-dan-pemulihan) | [Gangguan terukur dan hasil restore ke database terpisah](docs/bukti/08/README.md) |
| [x] | [09 · CI/CD, `ops/`, dan dokumentasi EN](docs/rancangan-lanjutan.md#tahap-09--otomatisasi-cicd-supply-chain-ops-dan-dokumentasi-global) | [GitHub Actions hijau, skrip `ops/` lulus shellcheck, dan `README.en.md`](docs/bukti/09/README.md) |
| [x] | [10 · Pertahanan aktif & monitoring](docs/rancangan-lanjutan.md#tahap-10--pertahanan-aktif-multi-ip-crowdsec-dan-monitoring-ringan) | [`nftables` 3-lapis, Traefik, CrowdSec, dan VictoriaMetrics/Grafana](docs/bukti/10/README.md) |
| [x] | [11 · Security Game Day](docs/rancangan-lanjutan.md#tahap-11--simulasi-insiden-keamanan-nyata-security-game-day) | [Uji multi-IP brute-force, mini-DDoS, agent hacking, ransomware & postmortem](docs/bukti/11/README.md) |
| [ ] | [12 · HA 2-site dengan 1 VPS](docs/rancangan-lanjutan.md#tahap-12--high-availability-2-site-ringan-dengan-1-vps-r2) | Replikasi PostgreSQL TLS, pull-backup immutable, failover & cross-site recovery |

## Batas lab

- Satu EC2 `m7i.large` menjalankan router Linux, Tailscale dan GNS3 Server. Laptop menjalankan GNS3 GUI dan alat administrasi.
- Satu node K3s melayani `staging` dan `prod`. Keduanya berbagi mesin dan dipisahkan secara logis. Prod di sini adalah simulasi dengan data sintetis.
- Gunakan [aturan bukti](docs/rancangan.md#bukti-asli) untuk menyimpan hasil. Setelah tahap 03, tampilkan satu tangkapan layar kanvas GNS3 aktif di bagian atas halaman ini. Tautkan pengujian lain dari tabel.

## Letak berkas

Tambahkan direktori saat ada isinya. Simpan konfigurasi bersama di satu tempat dan letakkan perbedaan lingkungan di overlay.

| Lokasi | Isi |
| --- | --- |
| `infra/terraform/` | IAM dan security group untuk EC2 yang sudah ada |
| `infra/ansible/` | Konfigurasi host, TAP, firewall dan guest |
| `network/gns3/` | Ekspor topologi yang sudah dibersihkan dan pemetaan antarmuka |
| `app/` | API, pengujian, migrasi SQL dan Dockerfile |
| `deploy/base/` | Manifest K3s bersama |
| `deploy/overlays/{staging,prod}/` | Namespace, hostname, batas sumber daya dan digest rilis |
| `ops/` | Pemeriksaan layanan, backup dan restore yang benar-benar dipakai |
| `docs/rancangan.md` | Keputusan teknis, langkah kerja dan syarat lulus |
| `docs/bukti/NN/` | Gambar dan catatan pengujian untuk tahap NN |

Rujukan awal berasal dari [DevSecOps Enterprise Lab](https://github.com/alternatif-omg/devsecops-enterprise-lab/tree/e1f735a4560b50b8f3faae04546766e2c4450ef7). Semua hasil uji di sini harus berasal dari lab ini.
