variable "name" {
  description = "Name prefix for everything this module creates"
}

variable "vpc_cidr" {
  description = "IP range for the demo VPC"
}

variable "subnet_cidr" {
  description = "IP range for the one public subnet"
}

variable "availability_zone" {
  description = "Availability zone for the subnet and instance"
}

variable "instance_type" {
  description = "EC2 instance size"
  default     = "t3.micro"
}

variable "audit_account_id" {
  description = "Account where the remediation pipeline runs (allowed to assume the executor role)"
}

variable "act_role_name" {
  description = "Name of the act Lambda's role in the Audit account"
  default     = "ai-remediation-act"
}

variable "executor_role_name" {
  description = "Name of the role the act Lambda assumes in this account"
  default     = "ai-remediation-executor"
}

variable "cli_profile" {
  description = "AWS CLI profile for this account. Only used on destroy, to delete the evidence snapshots"
  default     = "demo-dev"
}
