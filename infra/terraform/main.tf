data "aws_instance" "router" {
  instance_id = var.existing_instance_id

  lifecycle {
    postcondition {
      condition     = self.instance_type == "m7i.large"
      error_message = "Choose the existing m7i.large used for the lab."
    }
  }
}

data "aws_subnet" "router" {
  id = data.aws_instance.router.subnet_id
}

resource "aws_security_group" "router" {
  name        = "lab2-reuse-router"
  description = "Outbound access for SSM, Tailscale, and host updates"
  vpc_id      = data.aws_subnet.router.vpc_id
  ingress     = []

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "lab2-reuse-router" }
}

resource "aws_iam_role" "router" {
  name = "devsecops-enterprise-lab2-reuse-router"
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
  name = "devsecops-enterprise-lab2-reuse-router"
  role = aws_iam_role.router.name
}

output "instance_id" {
  description = "Existing EC2 instance used for the lab."
  value       = data.aws_instance.router.id
}

output "management_profile" {
  description = "Associate this profile with the existing EC2 instance for SSM."
  value       = aws_iam_instance_profile.router.name
}

output "management_security_group_id" {
  description = "Attach this security group after SSM and private access have been verified."
  value       = aws_security_group.router.id
}
