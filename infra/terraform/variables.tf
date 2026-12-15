variable "aws_region" {
  description = "AWS region checked for m7i.large nested virtualization."
  type        = string
}

variable "ubuntu_ami_id" {
  description = "Pinned regional ID for a Canonical Ubuntu 24.04 LTS amd64 server AMI with SSM Agent."
  type        = string

  validation {
    condition     = can(regex("^ami-[0-9a-f]{17}$", var.ubuntu_ami_id))
    error_message = "Use the full regional Ubuntu AMI ID."
  }
}
