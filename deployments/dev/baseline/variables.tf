variable "region" {
  default = "eu-west-2"
}

variable "aws_profile" {
  description = "AWS CLI profile for the Management account"
}

variable "state_bucket" {
  description = "The S3 bucket holding Terraform state (same as in backend.hcl)"
}

variable "log_bucket_name" {
  description = "Globally unique name for the central log bucket in Log Archive"
}
