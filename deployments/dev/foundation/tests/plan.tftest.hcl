# Checks the foundation plans correctly with a fake AWS provider. Run from deployments/dev/foundation:
#   terraform init -backend=false && terraform test

mock_provider "aws" {}

variables {
  aws_profile       = "test"
  audit_email       = "audit@example.com"
  dev_email         = "dev@example.com"
  log_archive_email = "logs@example.com"
}

run "foundation_plans" {
  command = plan

  assert {
    condition     = length(module.foundation.ou_ids) == 3
    error_message = "expected Security, Workloads and Suspended OUs"
  }
}
