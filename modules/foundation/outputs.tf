output "account_ids" {
  value = { for name, a in aws_organizations_account.this : name => a.id }
}

output "account_emails" {
  value     = { for name, a in aws_organizations_account.this : name => a.email }
  sensitive = true
}

output "ou_ids" {
  value = { for name, ou in aws_organizations_organizational_unit.ou : name => ou.id }
}

output "org_id" {
  value = aws_organizations_organization.this.id
}

output "management_account_id" {
  value = aws_organizations_organization.this.master_account_id
}
