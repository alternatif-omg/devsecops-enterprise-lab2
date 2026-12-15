# Rancangan dan urutan pengerjaan

[Kembali ke indeks dan progres](../README.md) · [Bukti asli](#bukti-asli) · [Batas sumber daya](#batas-sumber-daya)

**Hasil yang dituju** adalah satu lab privat yang bisa dibangun ulang. Dari `CLIENT-01`, ambil produk `SKU-001` lewat HTTPS. Pastikan hasilnya berasal dari database lingkungan yang dipilih, buktikan koneksi langsung ke database ditolak, lalu uji satu rilis dan satu pemulihan.

Semua alamat, angka kapasitas dan hasil yang diharapkan di bawah merupakan rancangan. Jalankan tahap secara berurutan. Jika uji gagal, catat hasil aktual dan perbaiki tahap itu sebelum melanjutkan.

## Peran dan jaringan

EC2 bernama `R1` menjalankan Ubuntu, GNS3 Server, Tailscale dan routing IPv4 Linux. R1 merutekan paket antarsegmen melalui tiga antarmuka TAP. R1 juga menjadi *subnet router* untuk satu alamat layanan. Tidak perlu VM router tambahan, exit node atau perubahan rute VPC untuk jaringan internal GNS3.

Di GNS3, buat **satu proyek** bernama `private-lab`. Gunakan [Cloud node dengan tiga port TAP](https://docs.gns3.com/docs-3.1-en/web-ui/template-preferences-builtin) bernama `R1-EC2` pada server EC2. Hubungkan tiap port langsung ke satu node di tabel. Cloud mewakili koneksi ke host. Linux di host yang menjalankan fungsi router. Jangan hubungkan Cloud ke antarmuka publik EC2.

| Segmen | Port R1 dan gateway | Node di GNS3 | Fungsi |
| --- | --- | --- | --- |
| Klien | `tap-client` · `10.77.10.1/24` | `CLIENT-01` · `10.77.10.10` | Kontainer Linux dengan curl, CA lab dan alat uji TCP |
| Aplikasi | `tap-app` · `10.77.20.1/24` | `K3S-01` · `10.77.20.10` | VM Linux, K3s server satu node, Traefik dan API |
| Data | `tap-db` · `10.77.30.1/24` | `DB-01` · `10.77.30.10` | VM Linux, satu PostgreSQL dengan disk persisten |

Pakai mask `/24` dan gateway pada baris masing-masing. Sebelum menetapkan alamat, periksa konflik dengan LAN laptop, VPC, rute tailnet, jaringan Docker, Pod CIDR dan Service CIDR. Tetapkan alamat statis agar pengujian bisa diulang. Gunakan nama host yang sama pada kanvas, inventaris Ansible dan bukti terminal.

### Matriks akses

| Sumber | Tujuan | Keputusan dan cara membuktikan |
| --- | --- | --- |
| Operator di tailnet | IP Tailscale R1 | Izinkan SSH, API GNS3 terautentikasi dan hanya rentang konsol yang benar-benar dikonfigurasi. Uji login dan pembukaan konsol. |
| Operator di tailnet | `10.77.20.10` | Izinkan TCP 443 melalui rute `10.77.20.10/32`. Tolak SSH langsung dan API K3s 6443 melalui rute ini. |
| R1 | Dua VM | Izinkan SSH dengan kunci untuk Ansible. Jalankan administrasi K3s dari K3S-01 melalui SSH. |
| CLIENT-01 | K3S-01 | Izinkan TCP 443. Tolak 22, 80, 6443 dan akses langsung ke port aplikasi. |
| CLIENT-01 | DB-01 | Tolak TCP 5432. Cocokkan uji dengan kenaikan penghitung aturan penolakan di R1. |
| Pod API melalui K3S-01 | DB-01 | Izinkan TCP 5432 dengan TLS. Konfirmasi alamat sumber di PostgreSQL dan batasi role sesuai database. |
| Internet | R1 dan lab | Tanpa aturan masuk publik. Periksa security group serta alamat listen layanan. |
| Trafik lain antarsegmen | Semua | Tolak koneksi baru secara default. Izinkan balasan koneksi yang sah. |

Atur akses ke host pada `INPUT` dan lalu lintas antarsegmen pada `FORWARD`. Batasi aturan berdasarkan antarmuka **dan** subnet sumber. Pertahankan aturan milik Docker serta Tailscale. Periksa urutan aturan efektif setelah restart. Jika IPv6 dipakai, terapkan pembatasan setara sebelum membuka layanan IPv6.

## Batas sumber daya

[AWS mencantumkan 2 vCPU dan 8 GiB untuk m7i.large](https://docs.aws.amazon.com/ec2/latest/instancetypes/gp.html). [Kebutuhan minimum server K3s](https://docs.k3s.io/installation/requirements) belum mencakup aplikasi. Anggaran awal berikut perlu diuji saat kedua lingkungan aktif.

| Komponen | Pagu perencanaan |
| --- | --- |
| Ubuntu, GNS3, Tailscale, klien dan overhead virtualisasi | Target gabungan 2 GiB |
| K3S-01 | 3 GiB RAM, 2 vCPU virtual. Satu replika API per namespace, mulai dari request 50m CPU dan 64 MiB, limit 250m dan 192 MiB per pod. |
| DB-01 | 1 GiB RAM, 1 vCPU virtual. Batasi pool awal tiap API ke 3 koneksi. |
| Cadangan | Sekitar 2 GiB RAM nominal. Host dan semua guest berbagi 2 vCPU milik instance. |
| EBS | Mulai dengan gp3 terenkripsi 50 GiB. Hitung pemakaian aktual disk guest, image, log dan ruang sementara restore. |

Ukur di R1 sebelum boot guest, setelah lima menit stabil, selama rollout dan saat restore. Catat `free -h`, `df -h /`, `df -i /` dan `vmstat 1 6`. Periksa juga ruang disk di dalam kedua guest. Tunda beban baru jika `MemAvailable` kurang dari 1,5 GiB, ruang kosong host kurang dari 10 GiB, terjadi OOM atau CPU sibuk di atas 85% selama lima menit. Ini ambang awal untuk lab.

Jalankan build dan pemindaian image di laptop. Pakai log bawaan dan probe HTTP terlebih dahulu. Tunda stack Grafana/Loki, cluster kedua dan runner permanen sampai pengukuran menunjukkan kebutuhan dan kapasitasnya. Akhiri sesi dengan menghentikan beban, mematikan guest secara tertib, lalu menghentikan EC2. Pantau biaya penyimpanan yang tersisa.

## 01 Fondasi AWS

**Tujuan** — host bisa dibuat ulang tanpa membuka akses administrasi publik.

1. Pilih region dan periksa [dukungan nested virtualization AWS](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/amazon-ec2-nested-virtualization.html) dari laptop sebelum membuat resource. Gunakan region yang sama untuk Terraform.

   ```sh
   aws ec2 describe-instance-types --instance-types m7i.large --query 'InstanceTypes[].ProcessorInfo.SupportedFeatures' --output text
   ```

2. Lanjutkan jika muncul `nested-virtualization`. Di `infra/terraform/`, definisikan satu VPC lab, subnet dengan akses keluar melalui Internet Gateway dan IPv4 publik dinamis, security group tanpa ingress, role SSM, Ubuntu dengan SSM Agent, IMDSv2 wajib, EBS terenkripsi dan satu EC2. Aktifkan nested virtualization pada [CPU options](https://github.com/hashicorp/terraform-provider-aws/blob/main/website/docs/r/instance.html.markdown). Jika dukungan tidak terkonfirmasi, hentikan tahap ini dan periksa region serta versi provider.
3. Kunci versi provider dan simpan `.terraform.lock.hcl`. Gunakan satu [state Terraform yang terlindungi](https://developer.hashicorp.com/terraform/language/manage-sensitive-data) di penyimpanan lokal terenkripsi dengan salinan aman. Jangan isi user data dengan token atau kunci privat.
4. Jalankan `terraform init`, `terraform fmt -check`, `terraform validate` dan `terraform plan`. Tinjau resource serta biaya sebelum apply. Setelah apply, periksa lagi dengan `terraform plan -detailed-exitcode`. Masuk melalui Session Manager dan periksa `ls -l /dev/kvm` serta `free -h`.

**Lulus** jika plan kedua keluar dengan kode 0, SSM tersambung dan perangkat KVM tersedia. Simpan `01/plan.png` dan `01/kvm.png`. Jika KVM tidak tersedia, periksa opsi CPU dan modul kernel sebelum menambah VM.

## 02 Akses privat

**Tujuan** — operator dapat mengelola GNS3 dari laptop melalui tailnet.

1. Melalui SSM, pasang Tailscale dan daftarkan R1 secara interaktif. Jangan simpan tautan login di Git. Batasi akses dengan grants untuk operator dan periksa aturan lama yang mungkin masih mengizinkan semua perangkat.
2. Pasang kunci publik operator melalui SSM dan batasi SSH ke antarmuka Tailscale. Pakai Ansible dari laptop (WSL jika memakai Windows) melalui IP Tailscale untuk memasang GNS3 Server. Pastikan akun layanan dapat membaca dan menulis `/dev/kvm`. Samakan versi GUI dan server. Batasi API dan konsol ke jalur manajemen. Gunakan port yang tercantum dalam konfigurasi server.
3. Uji sesi SSH kedua dan GNS3 GUI sebelum menutup SSM. Uji dari identitas tailnet lain tanpa izin. Pastikan layanan aktif saat pengujian negatif. Jika belum ada identitas kedua, tandai uji itu tertunda.
4. Jalankan ulang playbook. Periksa bahwa konfigurasi yang sama menghasilkan `changed=0` dan `failed=0`.

**Lulus** jika operator bisa membuka proyek, identitas tanpa izin ditolak dan konfigurasi stabil. Simpan `02/operator.png` serta `02/ditolak.png`. Jangan ambil tangkapan layar proses autentikasi.

## 03 Router dan GNS3

**Tujuan** — membuktikan bahwa paket melintasi R1 dan aturan yang tepat memutuskan akses.

1. Buat TAP persisten dengan izin untuk akun GNS3, tetapkan alamat gateway, aktifkan IP forwarding dan pasang aturan sesuai matriks melalui Ansible. Siapkan jalur pemulihan SSM sebelum mengubah firewall.
2. Siapkan image Linux minimal dengan SSH berbasis kunci dan paket yang diperlukan. Transfer lewat host. Guest tidak memerlukan rute keluar ke internet. Buat node dan sambungkan tiga link sesuai tabel. Gunakan R1 sebagai SSH ProxyJump untuk Ansible ke kedua VM. Simpan ekspor topologi yang sudah diperiksa tanpa disk, kunci atau konfigurasi rahasia.
3. Ikuti [prosedur subnet router Tailscale](https://tailscale.com/docs/features/subnet-routers). Iklankan hanya `10.77.20.10/32`, setujui rute dan batasi grant ke TCP 443. Pertahankan SNAT bawaan Tailscale. Periksa identitas operator melalui kebijakan tailnet karena guest dapat melihat IP router sebagai sumber.
4. Jalankan pemeriksaan berikut. Di K3S-01 gunakan layanan SSH yang sudah aktif sebagai kontrol. Dari R1, pastikan koneksi SSH ke guest berhasil. Dari CLIENT-01, coba port yang sama dengan batas waktu singkat.

   ```sh
   # R1
   ip -br address show
   ip route get 10.77.20.10
   sysctl net.ipv4.ip_forward
   sudo nft list ruleset

   # CLIENT-01
   ip route get 10.77.20.10
   nc -vz -w 3 10.77.20.10 22
   ```

**Lulus** jika klien memilih gateway `10.77.10.1`, SSH dari R1 berhasil, upaya klien ditolak dan penghitung aturan terkait naik. Aktifkan `counter` pada aturan uji. Ulangi setelah reboot. Simpan `03/gns3.png` dengan nama node, port dan link aktif serta `03/router.png` dengan rute dan selisih penghitung. Uji HTTPS menyusul di tahap 06.

## 04 PostgreSQL

**Tujuan** — satu mesin database menyimpan dua katalog yang terpisah.

| Lingkungan | Database | Role aplikasi | Nama produk uji untuk `SKU-001` |
| --- | --- | --- | --- |
| staging | `catalog_stg` | `api_stg` | `Kopi Uji` |
| prod | `catalog_prod` | `api_prod` | `Kopi Reguler` |

1. Pasang PostgreSQL di DB-01. Simpan data pada disk persisten. Batasi listen ke loopback dan IP segmen data. Wajibkan TLS, validasi CA dan nama atau IP pada SAN sertifikat server.
2. Buat role migrasi terpisah dari role aplikasi. Cabut hak `CONNECT` dari `PUBLIC` pada kedua database, lalu berikan akses eksplisit. Batasi role API ke `CONNECT`, `USAGE` pada schema dan `SELECT` pada tabel katalog. Tinjau [hak akses PostgreSQL](https://www.postgresql.org/docs/current/ddl-priv.html).
3. Batasi `pg_hba.conf` ke pasangan database dan role yang tepat dengan `hostssl` serta SCRAM. Gunakan alamat sumber yang teramati dari K3S-01. Kedua namespace dapat terlihat sebagai IP node yang sama. Jangan mengandalkan IP untuk membedakan keduanya.
4. Jalankan migrasi `products(sku, name)` dengan `sku` sebagai primary key. Isi data uji sesuai tabel. Gunakan profil koneksi lokal di luar Git dan `sslmode=verify-full` untuk uji dari K3S-01.

   ```sh
   psql "service=staging" -c "SELECT current_database(), current_user, name FROM products WHERE sku='SKU-001';"
   psql "service=staging dbname=catalog_prod" -c "SELECT current_database();"
   ```

**Lulus** jika kedua role bisa membaca data masing-masing setelah restart DB-01, kedua arah akses silang gagal dan CLIENT-01 tidak dapat menjangkau 5432. Periksa alasan penolakan agar kegagalan sertifikat tidak dihitung sebagai bukti isolasi role. Simpan `04/persistensi.png` dan `04/isolasi.png`.

## 05 API katalog

**Tujuan** — menghasilkan satu image aplikasi yang bisa diuji di dua lingkungan tanpa dibangun ulang.

1. Buat layanan FastAPI kecil yang membaca PostgreSQL dengan kueri berparameter. `GET /products/{sku}` mengembalikan SKU dan nama atau 404. `GET /livez` memeriksa proses saja. `GET /readyz` memeriksa koneksi database dengan timeout dan mengembalikan 503 saat gagal.
2. Uji produk ditemukan, produk tidak ditemukan, serta database terputus. Pastikan log mencatat waktu UTC, request ID, kode HTTP dan durasi tanpa kredensial atau isi koneksi. Jalankan kontainer sebagai pengguna non-root.
3. Jalankan tes, pemeriksaan rahasia dan pemindaian image di laptop. Simpan commit sumber, arsip OCI untuk Linux amd64 dan checksum arsip di luar Git. Catat digest manifest image dari metadata OCI. Checksum berkas tar dan digest manifest memiliki fungsi berbeda.
4. Saat CI tersedia, pindahkan pemeriksaan yang sama ke GitHub Actions. Build cukup sekali per commit yang lulus. Operator tetap mengimpor artefak melalui jalur privat.

**Lulus** jika semua tes sesuai kontrak, temuan kritis sudah ditangani dan artefak dapat dilacak ke commit. Simpan `05/tes.png` dan `05/image.png`.

## 06 K3s staging

**Tujuan** — satu permintaan HTTPS dari CLIENT-01 membaca produk staging melalui jalur penuh.

1. Pasang K3s di K3S-01 menggunakan [paket air-gap](https://docs.k3s.io/installation/airgap) sesuai versi dan arsitektur. Gunakan [Traefik bawaan](https://docs.k3s.io/networking/networking-services). Verifikasi checksum arsip aplikasi, impor ke containerd K3s dan pastikan referensi image beserta digest dapat ditemukan secara lokal.
2. Di `deploy/base/`, buat Deployment, Service ClusterIP, Ingress TLS, probe dan NetworkPolicy. Atur `imagePullPolicy: IfNotPresent`. Pakai `/livez` untuk liveness dan `/readyz` untuk readiness. Terapkan default deny pada namespace aplikasi. Hanya untuk pod katalog, izinkan ingress dari Traefik dan egress ke DNS cluster serta DB-01 port 5432. [Uji NetworkPolicy](https://kubernetes.io/docs/concepts/services-networking/network-policies/) dari pod yang tidak mendapat izin.
3. Buat overlay `staging` dengan namespace, hostname `staging.lab.test`, digest dan batas sumber daya. Buat Secret database dan TLS di namespace tujuan dari penyimpanan privat. Batasi hak deploy staging dengan RBAC. Jangan gunakan kubeconfig admin sebagai identitas pengujian RBAC.
4. Di K3S-01, dari direktori kerja yang memuat manifest, terapkan overlay. Pada CLIENT-01 dan laptop, gunakan CA lab serta pemetaan nama sementara agar TLS tetap diverifikasi.

   ```sh
   # K3S-01
   sudo k3s kubectl apply -k deploy/overlays/staging
   sudo k3s kubectl -n staging rollout status deployment/catalog --timeout=120s
   sudo k3s kubectl -n staging get pods

   # CLIENT-01 dan laptop dengan curl
   curl --fail --show-error --cacert lab-ca.crt --resolve staging.lab.test:443:10.77.20.10 https://staging.lab.test/products/SKU-001
   ```

**Lulus** jika kedua klien menerima `Kopi Uji`, PostgreSQL menunjukkan sesi `api_stg` memakai TLS melalui `pg_stat_ssl` dan pod tanpa izin gagal mengakses DB. Catat IP dari `pg_stat_activity`. Pisahkan masalah rute, TLS dan readiness jika ada kegagalan. Simpan `06/https.png` dan `06/db-tls.png`.

## 07 Promosi ke prod

**Tujuan** — memastikan perubahan aplikasi dapat dibatalkan tanpa menyentuh data prod.

1. Buat overlay `prod` dengan `prod.lab.test`, Secret sendiri, role deploy sendiri dan `catalog_prod`. Pertahankan base yang sama. Buktikan identitas deploy staging tidak bisa mengubah Deployment atau membaca Secret prod.
2. Promosikan rilis pertama A yang lulus staging sebagai baseline prod. Catat digest A dan hasil baca katalog. Siapkan rilis B dengan perubahan kecil yang terlihat, misalnya header versi. Ulangi tahap 05 dan 06 untuk B.
3. Catat keputusan promosi manual, commit, hasil staging dan digest B. Ubah hanya digest overlay prod ke B. Periksa `kubectl diff -k` untuk manifest tanpa rahasia, terapkan overlay dan tunggu rollout. Bandingkan referensi image yang diinginkan dengan metadata image yang dijalankan pada kedua namespace.
4. Ulangi curl tahap 06 untuk kedua hostname dengan mengganti nama pada URL dan `--resolve`. Pastikan hasil prod `Kopi Reguler` dan staging `Kopi Uji`. Kembalikan digest prod ke A di Git, terapkan ulang dan periksa layanan. Pertahankan image A di node hingga rollback terbukti.

**Lulus** jika B dipromosikan tanpa rebuild, rollback mengembalikan prod ke A, staging tetap B dan isi katalog tetap benar. Simpan `07/promosi.png` dan `07/rollback.png`. Gunakan migrasi yang kompatibel dengan versi sebelumnya. Rollback aplikasi tidak mengembalikan perubahan schema.

## 08 Gangguan dan pemulihan

**Tujuan** — mengukur dampak gangguan dan membuktikan cadangan bisa digunakan.

1. Dari CLIENT-01, ambil sampel HTTPS kedua katalog setiap lima detik. Catat waktu UTC, status, durasi dan hasil validasi nama produk. Cocokkan dengan `kubectl get events`, log aplikasi dan pemakaian host.
2. Di staging saja, turunkan replika katalog ke nol selama dua interval. Amati kegagalan staging sambil memeriksa prod. Terapkan ulang overlay dengan satu replika. Ukur waktu dari kegagalan pertama sampai tiga respons staging yang benar berturut-turut.
3. Buat `pg_dump -Fc` untuk `catalog_stg`. Simpan salinan terenkripsi di luar EC2 dan verifikasi checksum setelah transfer. Ambil kembali salinan itu, buat database kosong `catalog_restore` dan jalankan `pg_restore --exit-on-error` dengan target eksplisit. Jangan gunakan database aktif sebagai tujuan.
4. Bandingkan jumlah baris, isi `SKU-001` dan checksum hasil kueri terurut dengan sumber saat backup. Catat usia backup dan durasi restore hingga validasi selesai. Periksa bahwa prod tetap menyajikan data yang benar.

**Lulus** jika gangguan terlihat di probe, staging pulih, semua sampel prod selama uji berhasil dan data restore cocok. Simpan `08/gangguan.png` dan `08/restore.png`. Pengujian ini hanya mencakup gangguan aplikasi dan pemulihan database. Kegagalan R1 tetap dapat menghentikan seluruh lab.

## Bukti asli

- Ambil gambar saat menjalankan uji. Gunakan GNS3 untuk membuktikan sambungan, terminal untuk membuktikan perilaku. Satu tangkapan layar boleh memuat dua panel dengan pengujian berhasil dan ditolak.
- Simpan PNG di `docs/bukti/NN/` sesuai nama per tahap. Untuk terminal, sertakan nama node, `date -u`, perintah dan hasil. Untuk GNS3, tampilkan nama proyek, label antarmuka dan status link. Jangan menggambar ulang kanvas atau membuat keluaran terminal tiruan.
- Jika hasil tidak dapat ditangkap dengan jelas, simpan keluaran teks asli yang sudah disaring. Jelaskan alasan dan batasnya. Bila visual tambahan benar-benar diperlukan, beri label **ilustrasi** dan pisahkan dari hasil pengujian.
- Periksa setiap berkas sebelum commit. Tutup permanen identitas akun, alamat publik, nama tailnet, URL masuk, token, kunci, string koneksi dan data sensitif lain. Pertahankan nama node lab, kode status dan hasil uji. Simpan rekaman mentah di luar Git.
- Buat satu `docs/bukti/NN/README.md` ketika uji pertama dijalankan. Gunakan format berikut, tautkan gambar secara relatif, lalu tautkan folder tahap itu dari [indeks](../README.md). Jika uji gagal, simpan hasil dan catat uji ulang dengan nama berkas berbeda.

```md
## Nama pengujian

- Waktu UTC dan commit yang diuji —
- Node, lingkungan dan versi —
- Langkah atau perintah —
- Hasil yang diharapkan —
- Hasil aktual dan tautan bukti —
- Kesimpulan — lulus / gagal / tertunda
- Perbaikan dan hasil uji ulang bila diperlukan —
```
