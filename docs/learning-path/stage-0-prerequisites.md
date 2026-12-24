# Stage 0: prerequisites (one-off)

## Laptop

| Tool | Check | Why |
|---|---|---|
| Terraform ≥ 1.10 | `terraform version` | 1.10 added S3 state locking without DynamoDB |
| AWS CLI ≥ 2.32 | `aws --version` | adds `aws login` (short-lived credentials, no access keys) |
| Python ≥ 3.12 | `python3 --version` | demo scripts + unit tests |

```bash
pip install -r requirements-dev.txt
python3 -m pytest tests          # 15 tests against a fake AWS: proves your Python setup works
```

## Management account (console)

Use an AWS account that is **not in an Organization**. An empty one is ideal.

1. Sign in as **root** at https://console.aws.amazon.com and **turn on MFA for root**.
2. **Billing → Budgets → Create budget**: a monthly cost budget, for example £30, with email alerts at 80% and 100%.
3. **IAM → Users → Create user** (for example `admin`): console access, attach `AdministratorAccess`,
   turn on MFA, **don't create access keys**. Root can't assume roles into other accounts, and
   Terraform needs to, so you'll use this user from now on.

## CLI login without keys

```bash
aws login --profile demo-management    # browser opens; sign in as the IAM user; region eu-west-2
aws sts get-caller-identity --profile demo-management
```

If Terraform later says `no valid credential sources` (an older provider that doesn't understand
`aws login` yet), add this profile and use `demo-tf` wherever the docs say `demo-management`:

```ini
# ~/.aws/config
[profile demo-tf]
credential_process = aws configure export-credentials --profile demo-management --format process
region = eu-west-2
```

## State bucket

This is the equivalent of the GCS bucket used for state in a GCP project. The name must be globally unique.

```bash
./demo/create-state-bucket.sh <unique-name>
cp deployments/backend.hcl.example deployments/backend.hcl   # put the bucket name in it
```

## Verify

```bash
aws s3api get-bucket-versioning --bucket <unique-name> --profile demo-management   # "Enabled"
```

## Check your understanding

1. Why use an IAM user and not root for day-to-day work?

   <details><summary>Answer</summary>

   Root can do everything, including closing the account and changing billing, and IAM policies can't limit it. An IAM user can be given only what it needs, its access can be revoked, and its actions show up under its own name in CloudTrail. Keep root, with MFA, for the few tasks that need it.

   </details>

2. Why is versioning on for the state bucket?

   <details><summary>Answer</summary>

   The state file is Terraform's only record of what it built. If it's overwritten by a bad apply or deleted by accident, versioning lets you restore the previous copy instead of importing every resource again.

   </details>

3. What does `aws login` give you that an access key doesn't?

   <details><summary>Answer</summary>

   Short-lived credentials that expire on their own, tied to your console sign-in and MFA. There's no long-lived secret on disk that could leak or be committed to git.

   </details>
