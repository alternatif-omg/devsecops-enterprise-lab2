# Tahap 01 · Pakai ulang EC2

[Kembali ke rancangan](../../docs/rancangan.md#01-fondasi-aws)

Terraform membaca satu `m7i.large` yang sudah ada dan mengelola IAM role, policy attachment, instance profile SSM, serta security group privat. EC2, subnet, VPC dan volume root tetap dikelola di luar state ini.

## Inventaris dan validasi

Pilih profil AWS yang sudah login. Catat ID instance dan volume root, profil IAM saat ini, aturan masuk, serta status nested virtualization dan IMDSv2. Simpan cadangan konfigurasi dan data yang masih diperlukan sebelum menghentikan layanan lama.

```powershell
$env:AWS_PROFILE = 'lab2'
$env:TF_VAR_aws_region = 'us-east-1'
$env:TF_VAR_existing_instance_id = '<id-ec2-lama>'
aws ec2 describe-instances --region $env:TF_VAR_aws_region --instance-ids $env:TF_VAR_existing_instance_id --query 'Reservations[0].Instances[0].{Type:InstanceType,State:State.Name,CPU:CpuOptions,IMDS:MetadataOptions.HttpTokens,Profile:IamInstanceProfile,Volumes:BlockDeviceMappings,Groups:SecurityGroups}'
terraform init
terraform fmt -check -recursive
terraform validate
terraform test
terraform plan -out=stage01.tfplan
```

Plan pertama semestinya berisi empat resource akses. Pakai state khusus untuk EC2 yang dipakai ulang dan simpan salinan aman di luar Git. Tinjau plan sebelum apply.

Untuk melanjutkan deployment yang sudah diterapkan, gunakan state aktif di CloudShell pada `~/.local/state/devsecops-enterprise-lab2-existing/terraform.tfstate`. Salinan lokal yang diperiksa checksum-nya tersedia di `local/stage01-state/r1-existing.tfstate`. Jika memindahkan pengelolaan ke lokal, pulihkan salinan state sebagai `infra/terraform/terraform.tfstate` dan hentikan apply dari salinan CloudShell.

## Akses Session Manager

```powershell
terraform apply stage01.tfplan
$instanceProfile = 'Name=' + (terraform output -raw management_profile)
aws ec2 associate-iam-instance-profile --region $env:TF_VAR_aws_region --instance-id $env:TF_VAR_existing_instance_id --iam-instance-profile $instanceProfile
aws ssm start-session --region $env:TF_VAR_aws_region --target $env:TF_VAR_existing_instance_id
```

Perintah asosiasi di atas berlaku ketika host belum punya IAM instance profile. Jika sudah ada, periksa kebutuhan layanan sebelum mengubahnya. Tunggu SSM Agent online dan pastikan Session Manager plugin tersedia di komputer yang menjalankan sesi. Uji dari host.

```sh
date -u
hostname
ls -l /dev/kvm
free -h
df -h /
```

Setelah koneksi privat dan dependensi layanan lama diperiksa, gunakan security group yang dihasilkan Terraform untuk akses keluar. Perubahan asosiasi security group tidak dikelola oleh root module ini. Selama peralihan, pantau sesi SSM dan layanan yang perlu tetap tersedia.

Jalankan ulang `terraform plan -detailed-exitcode` dan catat kode 0. Simpan tangkapan layar plan dan pemeriksaan KVM sesuai [aturan bukti](../../docs/rancangan.md#bukti-asli).
