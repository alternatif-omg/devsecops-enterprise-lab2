# Tahap 01 · Fondasi AWS

[Kembali ke rancangan](../../docs/rancangan.md#01-fondasi-aws)

Konfigurasi ini membuat VPC dan EC2 `lab2-r1` baru. Inventaris instance lama perlu diperiksa tersendiri sebelum penggantian. R1 memakai `m7i.large`, EBS gp3 terenkripsi 50 GiB dan akses administrasi lewat Session Manager.

## Validasi lokal

Dari direktori ini, jalankan perintah berikut. `terraform test` menggunakan provider AWS tiruan dan memeriksa ingress, IMDSv2, jenis instance, nested virtualization dan disk tanpa membuat resource.

```powershell
terraform init -backend=false
terraform fmt -check -recursive
terraform validate
terraform test
```

## Inventaris dan plan

Gunakan profil AWS CLI yang sudah login dan Session Manager plugin untuk pemeriksaan sesi nanti. Contoh memakai profil `lab2` di `us-east-1`. Simpan state pada penyimpanan lokal terenkripsi dan cadangkan di luar Git.

```powershell
$env:AWS_PROFILE = 'lab2'
$env:TF_VAR_aws_region = 'us-east-1'
aws sts get-caller-identity
aws ec2 describe-instances --region $env:TF_VAR_aws_region --filters Name=instance-type,Values=m7i.large Name=instance-state-name,Values=pending,running,stopping,stopped --query 'Reservations[].Instances[].{Id:InstanceId,Name:Tags[?Key==`Name`]|[0].Value,State:State.Name,Vpc:VpcId,Volumes:BlockDeviceMappings[].Ebs}'
aws ec2 describe-instance-types --region $env:TF_VAR_aws_region --instance-types m7i.large --query 'InstanceTypes[0].ProcessorInfo.SupportedFeatures' --output text
```

Cocokkan akun, instance lama, layanan yang berjalan, volume dan atribut `DeleteOnTermination`. Lanjutkan jika region menampilkan `nested-virtualization`. Ambil ID AMI dari [parameter publik Canonical](https://ubuntu.com/aws/docs/aws-how-to/instances/find-ubuntu-images/) sekali, lalu pin nilainya di `terraform.tfvars` lokal. Cara ini mencegah plan mengganti R1 saat Canonical menerbitkan AMI baru.

```powershell
aws ssm get-parameter --region $env:TF_VAR_aws_region --name /aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id --query Parameter.Value --output text
```

Isi `terraform.tfvars` dengan `ubuntu_ami_id = "ami-..."` memakai ID yang dikembalikan. Tinjau plan, termasuk biaya EC2, volume dan IPv4 publik. Jika plan sesuai, terapkan plan tersebut. Periksa R1 yang baru sebelum memensiunkan instance atau disk lama.

```powershell
terraform init
terraform plan -out=stage01.tfplan
terraform apply stage01.tfplan
terraform plan -detailed-exitcode
$LASTEXITCODE
aws ssm start-session --region $env:TF_VAR_aws_region --target (terraform output -raw instance_id)
```

## Bukti dari R1

Plan kedua harus keluar dengan kode 0. Di sesi SSM, periksa hasil cloud-init, perangkat KVM dan RAM.

```sh
date -u
hostname
sudo cloud-init status --wait
ls -l /dev/kvm
free -h
```

Simpan tangkapan layar plan dan pemeriksaan R1 sesuai [aturan bukti](../../docs/rancangan.md#bukti-asli). Jika AWS menolak opsi CPU atau `/dev/kvm` tidak muncul, catat pesan asli dan perbaiki konfigurasi sebelum memasang GNS3.
