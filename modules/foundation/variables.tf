variable "accounts" {
  description = "Member accounts to create: name => { email, ou }. Each email must be unused by any other AWS account."
  type = map(object({
    email = string
    ou    = string
  }))
}
