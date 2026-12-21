# Stage 2: central logging and account baselines

**Read:** `modules/log-archive/main.tf`, `modules/org-trail/main.tf`, `modules/guardduty-admin/main.tf`,
`modules/account-baseline/main.tf`, `deployments/dev/baseline/main.tf`

## What you're building

- An **S3 bucket in LogArchive**: versioned, encrypted, private, HTTPS only. Its bucket policy
  lets only *our* trail and *our* Config recorders write to it.
- **One organization CloudTrail** in Management that records every API call in every account and
  every region, and writes signed digest files so tampering can be detected.
- **Audit as GuardDuty's administrator**, so findings from every account land in Audit. AWS switches
  GuardDuty on in Audit by itself when you do this.
- **The same safe defaults in every account**: EBS encrypted by default, S3 public access blocked,
  a strong password policy, and IAM Access Analyzer.

This stage introduces **several providers in one deployment**. See
[../02-terraform-new-bits.md](../02-terraform-new-bits.md#provider-aliases).

## Apply

```bash
cd deployments/dev/baseline
cp terraform.tfvars.example terraform.tfvars     # profile, state bucket, a unique log bucket name
terraform init -backend-config=../../backend.hcl
terraform apply                                  # ~3 min
```

### If the apply stops with an error

- **`BadRequestException` on `aws_guardduty_organization_admin_account`**: the Audit account was only
  just created and AWS hasn't finished setting it up. Wait about 5 minutes and run `terraform apply`
  again. Terraform only retries the one missing resource.

## Verify

- Switch role into LogArchive → S3 → your bucket → `AWSLogs/<org-id>/` should fill up within about 15 minutes.
- Management → **CloudTrail → Trails**: `org-trail`, *Organization trail: Yes*.
- `aws ec2 get-ebs-encryption-by-default --profile demo-dev --region eu-west-2` returns `true`.
- In Dev's console, open CloudTrail. You can **see** the org trail but you **can't** stop or delete it.

## Change it yourself

**Add a baseline:** make **IMDSv2 the default** for new EC2 instances in every account:

```hcl
# modules/account-baseline/main.tf
resource "aws_ec2_instance_metadata_defaults" "this" {
  http_tokens = "required"
}
```
Apply. One module change goes to all three accounts, and the plan shows 3 to add. That is the
point of a baseline module.

## Check your understanding

1. Why is the log bucket in its own account, and not in Audit?

   <details><summary>Answer</summary>

   Separation of duties. The people and tools that run security tooling in Audit shouldn't also be able to change the evidence. If any other account, Audit included, is compromised, the logs in Log Archive are still intact.

   </details>

2. What does `enable_log_file_validation` let you prove?

   <details><summary>Answer</summary>

   That log files haven't been changed or deleted since CloudTrail wrote them. CloudTrail writes a signed digest file every hour, and `aws cloudtrail validate-logs` checks the logs against it.

   </details>

3. Why is `module "account-baseline"` called three times, and not once with a loop?

   <details><summary>Answer</summary>

   Each call has to use a different provider (one per account), and Terraform can't choose a provider dynamically inside `for_each` or `count`. So the module is called once per account, each with its own `providers = { aws = aws.<account> }`.

   </details>
