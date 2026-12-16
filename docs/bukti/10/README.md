# Bukti Tahap 10 - Pertahanan Aktif Multi-IP, CrowdSec, dan Monitoring Ringan

Bukti penerapan pertahanan jaringan L4 3-lapis (`nftables`), proteksi aplikasi L7 + anti-spoofing (Traefik Middlewares), pengamanan `/metrics`, audit OS (`auditd`), deteksi & *auto-ban* (`CrowdSec` + `crowdsec-firewall-bouncer`), serta monitoring ringan (`node_exporter` + `vmagent` + `VictoriaMetrics` + `Grafana`).

## 1. Hardening Jaringan L4, Traefik L7, `/metrics` & `auditd`

- **Waktu UTC** — `2026-12-16T07:25:10Z` (branch `feat/stage-10`).
- **Komponen & Versi** — `R1` (`nftables` table `inet lab2_segments`), `K3S-01` (`Traefik 3.7.19` + `catalog-api 0.3.0` digest `sha256:85d1574e...`), `DB-01` (`auditd`).
- **Langkah atau perintah** — Mengaktifkan 3-lapis rate limit L4 (`cnt_rl_ip`, `cnt_rl_net24`, `cnt_rl_global`), memasang Traefik Middlewares (`rl-per-ip` `depth:0`, `rl-global` `requestHost`, `inflight-cap` 10, `sec-headers`, `block-external-metrics`), membatasi `ephemeral-storage` pod, menambah `/metrics` internal, dan mengaktifkan `auditd` di ketiga node.
- **Hasil aktual dan tautan bukti** — Trafik sah ke `staging.lab.test` dan `prod.lab.test` mengembalikan `HTTP/2 200` beserta header `Strict-Transport-Security`, `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, dan `X-App-Version: 0.3.0`. Akses eksternal `/metrics` ditolak `HTTP 403`, sedangkan scrape internal mengembalikan metrik Prometheus valid. Uji burst 45 request HTTP/2 dengan header palsu `X-Forwarded-For: 198.51.100.77` menghasilkan `HTTP_200=34 HTTP_429=11` (anti-spoofing lulus). Lihat ![Verifikasi hardening L4, L7, metrics, dan auditd](hardening.png).
- **Kesimpulan** — Lulus.

![Verifikasi hardening L4, L7, metrics, dan auditd](hardening.png)

## 2. CrowdSec, Bouncer `nftables` & Kapasitas Host

- **Waktu UTC** — `2026-12-16T07:27:46Z`.
- **Komponen & Versi** — `crowdsec 1.8.3`, `crowdsec-firewall-bouncer v0.0.38` (`nftables`), `lab2-traefik-log-shipper`, `Traefik externalTrafficPolicy=Local`.
- **Langkah atau perintah** — Mengubah `Service traefik` ke `externalTrafficPolicy: Local` agar `ClientHost` mencatat IP asli klien (`10.77.10.10`), mengalirkan JSON access log Traefik ke `CrowdSec`, memasang skenario `lab2/api-enum-flood`, serta mendaftarkan `lab2-nft-bouncer` pada hook `input` dan `forward` di `nftables`.
- **Hasil aktual dan tautan bukti** — `lab2-nft-bouncer` berstatus valid pada LAPI, `table ip crowdsec` aktif memproses paket pada kedua hook `input` dan `forward`, `cscli metrics` menunjukkan parser `traefik-logs` memproses log nyata dari `/var/log/lab2-traefik.log`, dan `MemAvailable` di `R1` tetap **`3606 MiB`** (jauh di atas ambang `1,5 GiB`). Lihat ![Verifikasi CrowdSec, bouncer nftables, dan RAM R1](crowdsec.png).
- **Kesimpulan** — Lulus.

![Verifikasi CrowdSec, bouncer nftables, dan RAM R1](crowdsec.png)

## 3. Monitoring Ringan (`VictoriaMetrics` + `vmagent` + `Grafana`)

- **Waktu UTC** — `2026-12-16T07:26:56Z`.
- **Komponen & Versi** — `node_exporter 1.9.1` (pada `R1`, `K3S-01`, `DB-01`), `VictoriaMetrics v1.115.0`, `vmagent v1.115.0` (namespace `monitoring`), dan `Grafana OSS 11.6.0` (terikat ke Tailscale + loopback saja).
- **Hasil aktual dan tautan bukti** — Seluruh 5 target scrape VictoriaMetrics (`node` x3, `crowdsec`, `victoriametrics`) dan 3 target `vmagent` (`catalog-staging`, `catalog-prod`, `traefik`) sehat; query PromQL aktif (`node_memory_MemAvailable_bytes`, `catalog_app_info`, `traefik_entrypoint_requests_total`, `cs_lapi_bouncer_requests_total`); Grafana memuat 2 dashboard (`lab2-infra`, `lab2-sec`) dan 4 aturan alert (`lab2-high-5xx`, `lab2-rl-spike`, `lab2-low-mem`, `lab2-low-disk`). Lihat ![Verifikasi target VictoriaMetrics, metrik PromQL, dashboard dan alert Grafana](monitoring.png).
- **Kesimpulan** — Lulus.

![Verifikasi target VictoriaMetrics, metrik PromQL, dashboard dan alert Grafana](monitoring.png)

Ringkasan log lengkap tersedia di [verifikasi.txt](verifikasi.txt).
