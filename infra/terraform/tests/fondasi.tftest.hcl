mock_provider "aws" {}

override_data {
  target = data.aws_ami.ubuntu
  values = { id = "ami-0123456789abcdef0" }
}

variables {
  aws_region    = "us-east-1"
  ubuntu_ami_id = "ami-0123456789abcdef0"
}

run "fondasi_privat" {
  command = plan

  assert {
    condition     = length(aws_security_group.router.ingress) == 0 && aws_instance.router.metadata_options[0].http_tokens == "required"
    error_message = "R1 must use IMDSv2 and have no inbound security group rules."
  }

  assert {
    condition     = aws_instance.router.instance_type == "m7i.large" && aws_instance.router.cpu_options[0].nested_virtualization == "enabled"
    error_message = "R1 requires m7i.large with nested virtualization enabled."
  }

  assert {
    condition     = aws_instance.router.root_block_device[0].encrypted && aws_instance.router.root_block_device[0].volume_size == 50
    error_message = "R1 requires an encrypted 50 GiB root volume."
  }
}
