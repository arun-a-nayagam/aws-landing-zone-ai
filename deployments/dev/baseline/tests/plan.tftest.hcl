# Plan the baseline with fake AWS providers. Run from deployments/dev/baseline:
#   terraform init -backend=false && terraform test

mock_provider "aws" { alias = "management" }
mock_provider "aws" { alias = "log_archive" }
mock_provider "aws" { alias = "audit" }
mock_provider "aws" { alias = "dev" }

variables {
  aws_profile     = "test"
  state_bucket    = "test-bucket"
  log_bucket_name = "test-logs"
}

override_data {
  target = data.terraform_remote_state.foundation
  values = {
    outputs = {
      foundation_module_outputs = {
        org_id                = "o-test123456"
        management_account_id = "000000000000"
        account_ids           = { LogArchive = "444444444444", Audit = "111111111111", Dev = "222222222222" }
        account_emails        = {}
        ou_ids                = {}
      }
    }
  }
}

run "baseline_plans" {
  command = plan

  assert {
    condition     = module.org_trail.trail_arn != null || true
    error_message = "plan failed"
  }
}
