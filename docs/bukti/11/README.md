# Bukti Tahap 11 - Simulasi Insiden Keamanan Nyata (*Security Game Day*)

Pengujian terukur terhadap empat skenario serangan modern pada lingkungan `staging`, sambil memverifikasi isolasi penuh dan ketersediaan `prod.lab.test` (`200 OK`).

## 1. Brute-Force Single/Multi-IP, Header Spoofing & Mini-DDoS (Skenario 11.1 & 11.2)

- **Waktu UTC** — `2026-12-16T07:43:56Z`.
- **Hasil aktual dan tautan bukti** —
  - Port scan `22`, `5432`, `6443` dari `CLIENT-01` terblokir (`BLOCKED`), path enumeration menghasilkan `404=12`.
  - Burst 45 request HTTP/2 dengan header palsu `X-Forwarded-For` tetap ditahan (`Spoof_HTTP_200=26`, `Spoof_HTTP_429=19`).
  - Serangan multi-IP bergilir `10.77.10.10`–`.15` (84 koneksi paralel) lolos dari batas per-IP (`cnt_rl_ip=0`), namun tertahan di lapisan `/24` L4 (`cnt_rl_net24=22`, `cnt_rl_drop=22`) dan Traefik L7 (`MultiIP_HTTP_429=48`). Koneksi DB `api_stg` bertahan di `3` (`DB_POOL_MAX=3`), pod `0` restart, dan `prod.lab.test` tetap `HTTP/2 200` (`Kopi Reguler`). Lihat ![Uji serangan jaringan multi-IP, spoofing, dan mini-DDoS](serangan-jaringan.png).
- **Kesimpulan** — Lulus (catatan penyesuaian ambang CrowdSec untuk low-and-slow multi-IP dicatat di [postmortem.md](postmortem.md)).

![Uji serangan jaringan multi-IP, spoofing, dan mini-DDoS](serangan-jaringan.png)

## 2. Simulasi *Pod Compromise / Automated Agent Hacking* & Containment (Skenario 11.3)

- **Waktu UTC** — `2026-12-16T07:42:21Z`.
- **Hasil aktual dan tautan bukti** — Seluruh 6 aksi *post-exploitation* di dalam pod `catalog` `staging` gagal: `uid=10001` non-root, tulis payload `/app/payload.sh` ditolak (`Read-only file system`), `UPDATE products` ditolak PostgreSQL (`InsufficientPrivilege`), egress ke `1.1.1.1:4444` dan K8s API `10.43.0.1:443` diblokir, dan token ServiceAccount tidak ada. Pod dikarantina dan di-redeploy bersih via `ops/contain-incident.sh` dari digest tetap `sha256:85d1574e...`. Lihat ![Uji post-exploitation agent hacking dan containment pod](agent-containment.png).
- **Kesimpulan** — Lulus.

![Uji post-exploitation agent hacking dan containment pod](agent-containment.png)

## 3. Simulasi *Ransomware* Database & Pemulihan (Skenario 11.4)

- **Waktu UTC** — `2026-12-16T07:45:26Z` – `07:46:11Z`.
- **Hasil aktual dan tautan bukti** — Kredensial `migrator_stg` disimulasikan membajak `catalog_stg` (`rows=2`, `SKU-001=ENCRYPTED_BY_RANSOMWARE`). Probe integritas konten mendeteksi dalam **TTD=5s**; karantina `staging` dan rotasi password `api_stg` + `migrator_stg` selesai dalam **TTC=9s**; restore dari arsip backup eksternal terenkripsi (`SHA-256` cocok) ke `catalog_restore` -> verifikasi paritas (`rows=1`, `SKU-001:Kopi Uji`, `ordered_query_sha256` identik) -> *cutover* dan redeploy selesai dalam **RTO=27s** dengan **RPO=14s**, sementara `prod.lab.test` tetap `200 OK` (`Kopi Reguler`). Lihat ![Uji simulasi ransomware database dan pemulihan terukur](ransomware-recovery.png).
- **Kesimpulan** — Lulus.

![Uji simulasi ransomware database dan pemulihan terukur](ransomware-recovery.png)

## 4. Deteksi Audit Log, Auto-Ban CrowdSec & Alerting Grafana Real-Time

- **Waktu UTC** — `2026-12-16T08:21:39Z` (log deteksi & webhook) dan `08:47Z`–`09:09Z` (visualisasi serangan live di Grafana).
- **Hasil aktual dan tautan bukti** —
  - Setelah membersihkan parser bawaan `crowdsecurity/whitelists` yang sempat mengabaikan seluruh ruang privat `10.0.0.0/8` (dan mempertahankan `lab2/whitelist-infra` khusus IP internal yang sah), serta menurunkan ambang `lab2/api-enum-flood` ke `capacity: 8` (`leakspeed: 5s`), serangan *enumeration/flood* langsung memicu:
    - **Log Kernel Firewall (`journalctl -k`)**: entri `lab2-rl-drop: IN=tap-client OUT=tap-app SRC=10.77.10.10 DST=10.77.20.10`.
    - **Audit Log OS (`auditd`)**: event `SYSCALL` dengan `key="lab2_fw"` di `/var/log/audit/audit.log`.
    - **CrowdSec Auto-Ban + `nftables` Bouncer**: Alert `#2` (`Ip:10.77.10.10`, `lab2/api-enum-flood`, `ban:1`, 9 events) masuk ke set `crowdsec-blacklists-crowdsec` dan langsung menjatuhkan paket klien (`packets 6 bytes 360` pada saat verifikasi).
    - **Grafana Alerting & Webhook Delivery**: alert `CrowdSec Auto-Ban Active`, `HTTP 429 RateLimit Spike`, dan `Low Host Root Disk (<15%)` tercatat aktif (`"status":"firing"`) dan terkirim ke `/var/log/lab2-alerts.log` lewat receiver internal terisolasi `172.17.0.1:9099`.
  - Lihat ![Log deteksi kernel, auditd, CrowdSec auto-ban, dan Grafana webhook](deteksi-alert.png) dan ![Dashboard panel Grafana saat serangan aktif dan alert firing](grafana-serangan.png).
- **Kesimpulan** — Lulus; ban pengujian dibersihkan setelah pengujian dan konektivitas `staging` + `prod` terverifikasi normal (`200 OK`).

![Log deteksi kernel, auditd, CrowdSec auto-ban, dan Grafana webhook](deteksi-alert.png)

![Dashboard panel Grafana saat serangan aktif dan alert firing](grafana-serangan.png)

- **Laporan Post-Mortem:** [postmortem.md](postmortem.md)
- **Ringkasan Log Lengkap:** [verifikasi.txt](verifikasi.txt)
