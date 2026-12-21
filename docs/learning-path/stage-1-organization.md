# Stage 1: Organization, OUs, SCPs, accounts

**Read:** `modules/foundation/main.tf`, `deployments/dev/foundation/main.tf`

## What you're building

```
Root
├── Security   ── LogArchive   (central logs: nobody else can touch them)
│              └─ Audit        (security tooling: GuardDuty admin, the response pipeline)
├── Workloads  ── Dev          SCP: can't leave the org, can't turn GuardDuty off
└── Suspended                  SCP: deny everything except the break-glass role
```

This is the **multi-account structure** that Control Tower and LZA create, built in plain Terraform.
The accounts are separated because the **account is AWS's strongest isolation boundary**. Damage in Dev
can't reach the logs in LogArchive or the tooling in Audit.

## Apply

You need **three email addresses never used for AWS**. Gmail plus-addresses work (`you+logs@`, `you+audit@`, `you+dev@`).

```bash
cd deployments/dev/foundation
cp terraform.tfvars.example terraform.tfvars          # profile + 3 emails
terraform init -backend-config=../../backend.hcl
terraform plan      # read it: ~13 resources
terraform apply     # ~5-10 min; account creation is the slow part
terraform output -json foundation_module_outputs      # note the account ids
```

### If the apply stops with an error

- **`AlreadyInOrganizationException`**: your account already runs an Organization (maybe one you made
  years ago). Don't create a second one; bring the existing one under Terraform instead:
  ```bash
  aws organizations describe-organization --query Organization.Id --output text   # o-xxxxxxxxxx
  terraform import module.foundation.aws_organizations_organization.this o-xxxxxxxxxx
  terraform plan    # check it doesn't remove anything the org already uses, e.g. sso.amazonaws.com
  ```
- **`BadRequestException` on `aws_guardduty_organization_admin_account`**: the Audit account was only
  just created and AWS hasn't finished setting it up. Wait about 5 minutes and run `terraform apply`
  again. Terraform only retries the one missing resource.

Now copy the profiles from `demo/aws-config.example` into `~/.aws/config` and fill in the ids.

## Verify

- Console → **AWS Organizations**: the tree above, three accounts, two SCPs under **Policies**.
- `aws sts get-caller-identity --profile demo-dev` shows the Dev account id. That proves the
  `OrganizationAccountAccessRole` hop works.
- Try `terraform destroy`. It **refuses** because of `prevent_destroy`, which is what we want.

## Change it yourself

**Add a preventive guardrail:** stop anyone in Workloads launching resources outside the UK region.

1. In `modules/foundation/main.tf`, add a statement to `aws_organizations_policy.protect_security`:
   ```hcl
   {
     Sid       = "OnlyLondon"
     Effect    = "Deny"
     NotAction = ["iam:*", "sts:*", "organizations:*", "support:*", "budgets:*", "cloudfront:*", "route53:*"]
     Resource  = "*"
     Condition = { StringNotEquals = { "aws:RequestedRegion" = ["eu-west-2"] } }
   }
   ```
2. `terraform plan` should show **1 to change**. Apply it.
3. Test: `aws ec2 describe-instances --region us-east-1 --profile demo-dev` should give **AccessDenied**,
   and the same command with `eu-west-2` should work.

(Global services like IAM are excluded because they only run in us-east-1. Forgetting this is a common mistake.)

## Check your understanding

1. What's the difference between an SCP and an IAM policy?

   <details><summary>Answer</summary>

   An IAM policy grants permissions to a user or role. An SCP grants nothing: it caps what *any* principal in the account can do, admins and root included. An action is allowed only if both the SCPs and the IAM policies allow it.

   </details>

2. Why doesn't the deny-all SCP block `OrganizationAccountAccessRole`?

   <details><summary>Answer</summary>

   The deny statement has a condition, `ArnNotLike aws:PrincipalArn = .../OrganizationAccountAccessRole`, so that role is excluded. It's the break-glass way back into a suspended account: without it, nobody could get in to investigate or move the account back.

   </details>

3. Why are the accounts never destroyed?

   <details><summary>Answer</summary>

   Closing an AWS account is slow (it stays suspended for 90 days) and you can't reuse its email address. The accounts cost nothing while empty, so they're kept, protected by `prevent_destroy`, and only the demo layer is built and destroyed.

   </details>
