# "terraform test" with fake (mock) AWS providers: checks that the whole demo plans
# correctly WITHOUT touching AWS. Run from deployments/dev/demo:
#   terraform init -backend=false && terraform test

mock_provider "aws" { alias = "management" }
mock_provider "aws" { alias = "audit" }
mock_provider "aws" { alias = "dev" }
mock_provider "archive" {}

variables {
  aws_profile  = "test"
  state_bucket = "test-bucket"
  alert_email  = "alerts@example.com"
}

# Pretend the foundation has already been built.
override_data {
  target = data.terraform_remote_state.foundation
  values = {
    outputs = {
      foundation_module_outputs = {
        account_ids    = { Audit = "111111111111", Dev = "222222222222" }
        account_emails = { Audit = "audit@example.com", Dev = "dev@example.com" }
        ou_ids         = { Security = "ou-test-11111111", Workloads = "ou-test-22222222", Suspended = "ou-test-33333333" }
      }
    }
  }
}

override_data {
  target = data.terraform_remote_state.baseline
  values = {
    outputs = {
      baseline_outputs = { log_bucket_name = "test-logs", trail_arn = "arn:aws:cloudtrail:eu-west-2:000000000000:trail/org-trail" }
    }
  }
}

run "demo_plans" {
  command = plan

  assert {
    condition     = module.remediation.decisions_table == "ai-remediation-decisions"
    error_message = "decisions table name changed"
  }

  assert {
    condition     = output.demo.dev_account_id == "222222222222"
    error_message = "Dev account id not taken from the foundation"
  }
}
