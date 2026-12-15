# Topologi GNS3

`private-lab.gns3` adalah ekspor proyek yang berjalan di GNS3 2.2.61. Ekspor ini memuat Cloud node dan probe VPCS. Daftar antarmuka Cloud dibatasi pada tiga TAP lab yang ada di port mapping.

Siapkan TAP pada EC2 melalui [playbook Ansible](../../infra/ansible/lab-taps.yml). Cloud harus berjalan pada compute yang memiliki ketiga TAP. Jangan hubungkan Cloud ke antarmuka publik EC2. [Hasil uji sambungan klien](../../docs/bukti/03/README.md)
