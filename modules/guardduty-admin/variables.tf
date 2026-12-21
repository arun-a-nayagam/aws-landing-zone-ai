variable "admin_account_id" {
  description = "Account that becomes GuardDuty's administrator for the organization (Audit)"
}

variable "region" {
  description = "Region where GuardDuty is administered"
}

variable "audit_cli_profile" {
  description = "AWS CLI profile for the Audit account. Only used on destroy, to turn GuardDuty off there"
  default     = "demo-audit"
}
