# How this maps onto Control Tower and the Landing Zone Accelerator

In production you would normally use **AWS Control Tower** to set up and govern the accounts, with the **Landing
Zone Accelerator (LZA)** on top: a set of YAML config files that a CodePipeline deploys across the
organization. This repo builds the **same building blocks in plain Terraform**, so it can be
rebuilt and torn down on demand and every resource is visible.

| LZA / Control Tower component | Our Terraform | Why it matters |
|---|---|---|
| Management account, AWS Organization (`organization-config.yaml`) | `modules/foundation`: `aws_organizations_organization` | One place for billing, SCPs and account creation; no workloads here |
| OUs: Security, Infrastructure, Workloads… | `aws_organizations_organizational_unit` × Security, Workloads, Suspended | Guardrails are applied per OU, not per account |
| Mandatory accounts: Log Archive, Audit (`accounts-config.yaml`) | `aws_organizations_account` LogArchive, Audit | The account is the strongest isolation boundary; logs and security tooling are kept away from workloads |
| Workload accounts | `aws_organizations_account` Dev | |
| Account Factory / vending | Add an entry to the `accounts` map | Same idea: new account → right OU → guardrails inherited |
| Preventive controls / SCPs (`service-control-policies/*.json`) | `aws_organizations_policy` protect-security, suspended-deny-all | Admins in a member account cannot override them |
| Quarantine OU pattern | Suspended OU + deny-all SCP + `org-mover` role | Containment of a whole account with one API call |
| Centralised logging: org CloudTrail to Log Archive (`global-config.yaml` → `logging.cloudtrail`) | `modules/org-trail` + `modules/log-archive` | Tamper-resistant audit trail of every API call in every account |
| Log bucket hardening (KMS, versioning, deny non-TLS, retention) | `modules/log-archive` (SSE-S3 instead of KMS, to keep cost down) | Evidence survives a compromised workload |
| AWS Config + detective controls (`security-config.yaml` → `awsConfig`) | `modules/config-rules` in Dev | Flags misconfigurations (open SSH, IMDSv1, unencrypted EBS) |
| GuardDuty, delegated admin = Audit (`security-config.yaml` → `centralSecurityServices`) | `aws_guardduty_organization_admin_account` + `modules/guardduty` | Threat detection from DNS, VPC flow and CloudTrail logs, with no agents |
| Security Hub, delegated admin = Audit | *Not built* (per-check cost). Add `aws_securityhub_*` in Audit | One place for findings from many tools and compliance standards |
| Account baselines: EBS encryption, S3 public access block, password policy, Access Analyzer | `modules/account-baseline` × every member account | Safe defaults even if someone forgets |
| Network account, Transit Gateway hub, central egress/inspection (`network-config.yaml`) | *Not built.* Small isolated VPCs instead, with a private VPC endpoint for Bedrock | A TGW and its attachments cost about £30+/month each; this demo doesn't need cross-VPC routing |
| IAM Identity Center (SSO) (`iam-config.yaml`) | `OrganizationAccountAccessRole` + `aws login` | Production: Identity Center permission sets. Demo: one admin, short-lived credentials |
| Customisations (CfCT, LZA custom stacks) | `deployments/dev/demo`: the AI response layer | Workload-specific add-ons sit on top of the landing zone |

## What LZA config would look like

See [../lza-reference/](../lza-reference/) for the equivalent snippets, file by file, so you can
compare the two side by side: same design, two tools.

## Why not just use LZA here?

- **Lifecycle:** Control Tower and LZA are designed to run for years. Removing them is a manual
  process, and closing accounts takes 90 days. This repo is meant to be built and destroyed whenever you need it.
- **Cost:** a default LZA install runs about £50–150 a month (Config everywhere, KMS keys, pipelines, networking).
  This demo costs about £0 when idle.
- **Visibility:** every resource is in code you can read and change. LZA's CloudFormation
  output is large and generated.
- **For a real organization, use LZA (or Control Tower + Account Factory for Terraform).** It's
  maintained by AWS, mapped to compliance frameworks, and handles many regions and hundreds of accounts.
