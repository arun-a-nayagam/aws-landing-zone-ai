variable "accounts" {
  description = "Member accounts to create: name => { email, ou }. Each email must be unused by any other AWS account."
  type = map(object({
    email = string
    ou    = string
  }))
}

variable "security_tooling_account" {
  description = "Which entry in var.accounts becomes the GuardDuty delegated administrator"
  default     = "Audit"
}
