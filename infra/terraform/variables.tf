variable "aws_region" {
  description = "AWS region of the existing EC2 instance."
  type        = string
}

variable "existing_instance_id" {
  description = "ID of the existing m7i.large to reuse."
  type        = string

  validation {
    condition     = can(regex("^i-[0-9a-f]{17}$", var.existing_instance_id))
    error_message = "Use the full EC2 instance ID."
  }
}
