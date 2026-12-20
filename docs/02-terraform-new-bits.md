# Terraform features used here, beyond the basics

The layout is the classic one: `modules/<thing>/{main,variables,outputs}.tf`, plus
`deployments/<env>/<stack>/main.tf`, which sets the provider and backend, calls modules, and outputs
`<name>_module_outputs`. Stacks read each other's outputs through `terraform_remote_state`. Below is
everything that goes beyond that.

## S3 backend with native locking

```hcl
backend "s3" {
  key          = "dev/demo/terraform.tfstate"
  use_lockfile = true
}
```
This is AWS's equivalent of the `gcs` backend. `use_lockfile` (Terraform 1.10+) writes a small
`.tflock` file next to the state, so two `apply`s can't run at once. Before 1.10 you needed a
DynamoDB table for that.

## Partial backend configuration (`-backend-config`)

Backend blocks can't use variables. To keep the bucket name out of a public repo, the backend block
only contains `key`. The rest comes from a git-ignored file:

```bash
terraform init -backend-config=../../backend.hcl
```

## `terraform.tfvars` instead of values in `main.tf`

Account ids and emails live in `terraform.tfvars`, which git ignores. Only `terraform.tfvars.example`
is committed. Terraform loads `terraform.tfvars` automatically.

## Provider aliases

One deployment works in several AWS accounts. Each `provider` block gets an `alias` and logs into a
different account by **assuming `OrganizationAccountAccessRole`** from your Management login:

```hcl
provider "aws" {
  alias   = "dev"
  profile = var.aws_profile
  assume_role { role_arn = "arn:aws:iam::${local.dev_id}:role/OrganizationAccountAccessRole" }
}

module "target" {
  source    = "../../../modules/target"
  providers = { aws = aws.dev }   # "inside this module, 'aws' means the dev account"
}
```
Inside the module nothing changes: it just uses `aws`. The same module can therefore be pointed at
any account, as `account-baseline` is three times in `deployments/dev/baseline`.

A module can't loop over providers (`for_each` can't choose a provider), which is why the baseline
module is called once per account.

## `lifecycle` rules

```hcl
lifecycle { prevent_destroy = true }                          # Terraform refuses to delete it
lifecycle { ignore_changes = [vpc_security_group_ids, tags] }  # someone else changes this; don't revert it
```
The AI changes the victim's security groups during the demo. Without `ignore_changes`, the next
`apply` would quietly undo the quarantine.

## `archive_file` (the archive provider)

```hcl
data "archive_file" "lambdas" {
  type        = "zip"
  source_dir  = "${path.module}/../../lambdas"
  output_path = "${path.module}/.build/lambdas.zip"
}
```
This zips the Python code during `plan`/`apply`. `source_code_hash = ...output_base64sha256` on the
Lambda means "redeploy only when the zip changes".

## `templatefile`

`definition = templatefile("workflow.asl.json", { decide_arn = ..., ... })` reads the Step Functions
JSON and fills in the `${...}` placeholders. It keeps a long JSON document out of the `.tf` file.

## `terraform test` with mock providers

`deployments/dev/*/tests/*.tftest.hcl` plan each deployment against **fake** AWS providers
(`mock_provider`) and fake remote state (`override_data`). They catch typos and wiring mistakes
without an AWS account:

```bash
cd deployments/dev/demo && terraform init -backend=false && terraform test
```

## `-target` (learning only)

`terraform apply -target=module.network` applies one module and anything it depends on. The learning
path uses it to build the demo piece by piece. In normal use, just run `terraform apply`.
