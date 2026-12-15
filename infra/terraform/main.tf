data "aws_ami" "ubuntu" {
  owners = ["099720109477"]

  filter {
    name   = "image-id"
    values = [var.ubuntu_ami_id]
  }

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

resource "aws_vpc" "lab" {
  cidr_block           = "10.77.1.0/24"
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "lab2-vpc" }
}

resource "aws_subnet" "edge" {
  vpc_id     = aws_vpc.lab.id
  cidr_block = aws_vpc.lab.cidr_block

  tags = { Name = "lab2-edge" }
}

resource "aws_internet_gateway" "lab" {
  vpc_id = aws_vpc.lab.id

  tags = { Name = "lab2-igw" }
}

resource "aws_route_table" "edge" {
  vpc_id = aws_vpc.lab.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.lab.id
  }

  tags = { Name = "lab2-edge" }
}

resource "aws_route_table_association" "edge" {
  subnet_id      = aws_subnet.edge.id
  route_table_id = aws_route_table.edge.id
}

resource "aws_security_group" "router" {
  name        = "lab2-router"
  description = "Outbound access for SSM and host updates"
  vpc_id      = aws_vpc.lab.id
  ingress     = []

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "lab2-router" }
}

resource "aws_iam_role" "router" {
  name = "devsecops-enterprise-lab2-router"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.router.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "router" {
  name = "devsecops-enterprise-lab2-router"
  role = aws_iam_role.router.name
}

resource "aws_instance" "router" {
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = "m7i.large"
  subnet_id                   = aws_subnet.edge.id
  associate_public_ip_address = true
  vpc_security_group_ids      = [aws_security_group.router.id]
  iam_instance_profile        = aws_iam_instance_profile.router.name

  cpu_options {
    nested_virtualization = "enabled"
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 50
    encrypted             = true
    delete_on_termination = true
  }

  user_data = <<-CLOUD_CONFIG
    #cloud-config
    hostname: r1
    manage_etc_hosts: true
    write_files:
      - path: /etc/modules-load.d/kvm-intel.conf
        content: "kvm_intel\n"
    runcmd:
      - [modprobe, kvm_intel]
  CLOUD_CONFIG

  tags        = { Name = "lab2-r1" }
  volume_tags = { Name = "lab2-r1-root" }

  depends_on = [aws_iam_role_policy_attachment.ssm, aws_route_table_association.edge]
}

output "instance_id" {
  description = "Use this ID to open a Session Manager session."
  value       = aws_instance.router.id
}
