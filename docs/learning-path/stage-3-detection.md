# Stage 3: the victim, GuardDuty and Config (detective controls)

**Read:** `modules/target/main.tf`, `modules/guardduty/main.tf`, `modules/config-rules/main.tf`,
and the top half of `deployments/dev/demo/main.tf`

## What you're building

- **Dev:** a small VPC with one EC2 "victim". It has no inbound ports, IMDSv2 only, and an SSM role
  so you can run commands without SSH. There's also an empty `ai-quarantine` security group ready
  for isolation, and the `ai-remediation-executor` role that the pipeline will use (it can't do
  anything until stage 5).
- **GuardDuty** in Dev and Audit, with Dev linked as a member, so Dev's findings show up in Audit.
- **AWS Config** in Dev, with three managed rules. Its history goes to the LogArchive bucket.

## Apply (only these modules for now)

```bash
cd deployments/dev/demo
cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=../../backend.hcl
terraform apply -target=module.target -target=module.guardduty -target=module.config_rules
```
(`-target` is only for learning one piece at a time. Normally you just run `terraform apply`.)

**Why Terraform doesn't create GuardDuty in Audit:** when stage 1 made Audit the GuardDuty
administrator, AWS switched GuardDuty on there by itself, and it won't delete it while Audit holds
that role. So `modules/guardduty` only *looks it up* with a `data` block and links Dev to it.

## Verify

- Dev → EC2: instance `ai-remediation-demo-victim`. Under **Security**, only the `-web` group.
- Audit → GuardDuty → **Accounts**: Dev is listed as *Enabled*.
- Dev → Config → **Rules**: three rules, all compliant within a few minutes.
- `./demo/trigger.sh live` (from the repo root). Within 5–15 minutes, **Audit → GuardDuty → Findings**
  shows `Backdoor:EC2/C&CActivity.B!DNS` for your instance. Nothing reacts to it yet. That's stage 5.

## Change it yourself

**Break a rule and watch Config catch it.** In the Dev console, add an inbound rule allowing port 22
from `0.0.0.0/0` to the `-web` security group. Within a few minutes, the `no-open-ssh` rule turns
**NONCOMPLIANT**. Remove the rule again.

Then **add a rule in code**: add `"s3-buckets-no-public-read" = "S3_BUCKET_PUBLIC_READ_PROHIBITED"`
to the `rules` map in `modules/config-rules/variables.tf` and apply.

## Check your understanding

1. GuardDuty spotted a DNS lookup with no agent on the instance. Where did it get the data from?
2. What's the difference between a Config rule and an SCP? (Detective versus preventive.)
3. Why does the victim have `ignore_changes = [vpc_security_group_ids, tags]`?
