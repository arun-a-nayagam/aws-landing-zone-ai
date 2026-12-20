variable "region" {
  default = "eu-west-2"
}

variable "aws_profile" {
  description = "AWS CLI profile for the Management account"
}

variable "audit_email" {
  description = "Unused email address for the new Audit account (e.g. you+audit@gmail.com)"
}

variable "dev_email" {
  description = "Unused email address for the new Dev account (e.g. you+dev@gmail.com)"
}

variable "log_archive_email" {
  description = "Unused email address for the new Log Archive account (e.g. you+logs@gmail.com)"
}
