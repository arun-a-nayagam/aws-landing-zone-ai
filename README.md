# AI auto-remediation on AWS

A GuardDuty finding is contained **in seconds, with no human in the loop**. Claude (on Amazon
Bedrock) reads the finding and picks a response **from a fixed, allow-listed menu**. Plain
code then checks the choice against guardrails and carries it out. People are told
afterwards, every decision is logged, and every action can be undone.

Why: attackers are starting to use AI too, and an attack that moves at machine speed can do
a lot of damage while a ticket waits in a queue. Here the AI chooses the response, and the
code decides what it is allowed to do.

**What's a landing zone?** It's the secure, multi-account starting point an organization builds
before running anything real on AWS. Instead of one account for everything, accounts are split
by job: a Management account for billing and policy, a Log Archive account that keeps an audit
trail nobody else can tamper with, an Audit (security tooling) account, and separate accounts for
workloads. Guardrails (SCPs), central logging and threat detection apply to every account from day
one. AWS's own ways to build one are **Control Tower** and the **Landing Zone Accelerator (LZA)**.
This repo builds the same layout in plain Terraform, then adds an AI-driven response on top.

```
 Dev account                     Audit account (security tooling)                          Management
 ┌──────────────┐  finding   ┌───────────┐   ┌────────────────── Step Functions ─────────────────────┐
 │ EC2 "victim" │──────────▶ │ GuardDuty │──▶│ EventBridge ─▶ Decide ─▶ Act ─▶ Record ─▶ Notify       │
 │ looks up a   │            │  (admin)  │   │                  │        │      (DynamoDB)  (SNS email)│
 │ C2 domain    │            └───────────┘   └──────────────────┼────────┼───────────────────────────┘
 └──────▲───────┘                                               │        │ assume role
        │  quarantine / snapshot / revoke / block IP            ▼        │
        └──────────────────────────────────────────── Claude (Bedrock,   │        ┌─────────────────┐
                                                       via private VPC   └──────▶ │ move account to │
                                                       endpoint)                  │ Suspended OU    │
                                                                                  └─────────────────┘
```

## The playbook menu

| Action | Tier | What it does | Undo |
|---|---|---|---|
| `notify_only` | 0 | Log and alert only | n/a |
| `snapshot_volumes` | 1 | EBS snapshots kept as evidence | Kept until the demo is destroyed |
| `quarantine_instance` | 2 | Swap security groups for an empty "ai-quarantine" group | Put the old groups back |
| `revoke_role_sessions` | 2 | Deny all credentials issued before now on the instance role | Remove the policy |
| `block_ip` | 2 | Deny the attacker IP on the subnet's network ACL | Delete the rule |
| `suspend_account` | 3 | Move the account to the Suspended OU (deny-all SCP). **Off by default** | Move it back |

Nothing on the menu deletes or terminates anything.

## Guardrails (enforced in code, not by the AI)

1. Claude has to answer with a tool call whose `actions` field only accepts menu names. `act.py` then checks the names again.
2. Only accounts on an allow-list can be changed. Management and Audit are never on it.
3. `suspend_account` needs `allow_suspend = true`.
4. GuardDuty *sample* findings are only dry-run.
5. If Bedrock is down or slow, a fixed rule decides instead, so "AI unavailable" never means "no containment".
6. The Lambda that acts has no AWS permissions of its own. It can only assume two narrow roles.

## Three layers

| Layer | Folder | Lifetime | Cost when idle |
|---|---|---|---|
| Foundation: Organization, OUs, SCPs, Log Archive + Audit + Dev accounts | `deployments/dev/foundation` | Built once, kept | ~£0 |
| Baseline: central log bucket, org CloudTrail, per-account defaults | `deployments/dev/baseline` | Built once, kept | ~£0 |
| Demo: GuardDuty, Config rules, private network, EC2, Step Functions, Lambdas, audit log | `deployments/dev/demo` | `apply` / `destroy` on demand (~5–10 min each) | £0 once destroyed (~£0.05/hour while up) |

The controls come in three kinds: **preventive** (SCPs), **detective** (GuardDuty and Config rules), and
**responsive** (the AI pipeline). Terraform builds all of it. The AI's only job is to choose a
response from the menu.

In production you would build the foundation with **AWS Control Tower** or the
**Landing Zone Accelerator**. This repo builds the same pattern in plain Terraform, so it can be
built and torn down on demand.

## Before you start

**You need:**
- An AWS account you can use as the **Management account** of an AWS Organization (ideally a fresh
  one; an existing Organization can be imported, see stage 1), with a valid payment method.
- Three email addresses never used for AWS, for the Log Archive, Audit and Dev accounts
  (plus-addressing like `you+logs@example.com` works with most providers).
- Terraform 1.10+, AWS CLI v2 and Python 3.12+ on your machine.
- Access to a Claude model on Amazon Bedrock in `eu-west-2`. Without it, the pipeline still contains
  threats using its fallback rule.

**Know before you apply:**
- The three member accounts are **permanent**. Terraform won't delete them (`prevent_destroy`), and
  closing an AWS account takes 90 days. The foundation and baseline layers cost about £0 when idle.
- The demo layer costs about £0.05 an hour while it's up. **Destroy it when you're done**, and set
  an AWS Budget alert. Left running for a month, it costs about £25.
- GuardDuty is free for 30 days per account, then costs pennies a month for an idle setup.
- Everything here is for learning. Review it before using any of it in a real organization.

## Repo layout

```
modules/                 reusable building blocks (main.tf / variables.tf / outputs.tf each)
  foundation/            Organization, OUs, SCPs, accounts, GuardDuty admin
  log-archive/           Log Archive: central, locked-down log bucket
  org-trail/             Management: organization-wide CloudTrail
  account-baseline/      safe defaults applied to every member account
  config-rules/          Dev: AWS Config recorder + managed rules (detective controls)
  guardduty/             links Dev to GuardDuty in Audit (the admin)
  target/                Dev: VPC, victim EC2, quarantine SG, executor role, GuardDuty
  network/               Audit: private VPC, no internet, Bedrock VPC endpoint
  remediation/           Audit: EventBridge, Step Functions, Lambdas, DynamoDB, SNS
  org-mover/             Management: role that can only move accounts to Suspended
deployments/dev/
  foundation/            layer 1: organization + accounts (kept)
  baseline/              layer 1b: logging + baselines (kept)
  demo/                  layer 2: on demand, across three accounts
lambdas/                 Python: decide.py (Claude), act.py (guardrails + playbooks), playbooks.py (the menu)
demo/                    trigger.sh, watch.py (on-screen timer), undo.py
tests/                   Python unit tests (fake AWS, no account needed)
docs/                    start here
lza-reference/           the same design as LZA config files (illustrative, not deployed)
```

## Read in this order

1. [docs/01-how-it-works.md](docs/01-how-it-works.md): one finding, step by step
2. [docs/learning-path/](docs/learning-path/README.md): **build it yourself in six stages**, with exercises
3. [docs/02-terraform-new-bits.md](docs/02-terraform-new-bits.md): Terraform features used here, beyond the basics
4. [docs/03-lza-mapping.md](docs/03-lza-mapping.md): each Control Tower / LZA component and its Terraform equivalent
5. [docs/04-design-decisions.md](docs/04-design-decisions.md): design decisions and trade-offs (AI safety, prompt injection, cross-account access)
6. [docs/05-lessons-learned.md](docs/05-lessons-learned.md): what went wrong on the first real deployment, and the fixes

## Tests

```bash
pip install -r requirements-dev.txt
python3 -m pytest tests                                    # Python: Claude + playbooks against fake AWS
for d in deployments/dev/*; do (cd $d && terraform init -backend=false && terraform test); done   # Terraform plans with mock providers
```

## Licence

[MIT](LICENSE)
