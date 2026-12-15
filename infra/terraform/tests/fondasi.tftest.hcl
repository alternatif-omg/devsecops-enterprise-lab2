mock_provider "aws" {}

override_data {
  target = data.aws_instance.router
  values = {
    id            = "i-0123456789abcdef0"
    instance_type = "m7i.large"
    subnet_id     = "subnet-0123456789abcdef0"
  }
}

override_data {
  target = data.aws_subnet.router
  values = { vpc_id = "vpc-0123456789abcdef0" }
}

variables {
  aws_region           = "us-east-1"
  existing_instance_id = "i-0123456789abcdef0"
}

run "fondasi_privat" {
  command = plan

  assert {
    condition     = output.instance_id == var.existing_instance_id && aws_security_group.router.vpc_id == data.aws_subnet.router.vpc_id
    error_message = "The access resources must belong to the existing lab instance and its VPC."
  }

  assert {
    condition     = length(aws_security_group.router.ingress) == 0 && aws_iam_role_policy_attachment.ssm.policy_arn == "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
    error_message = "Administration must use SSM and the lab security group must have no inbound rules."
  }
}
