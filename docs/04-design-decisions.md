# Design decisions and trade-offs

The questions people ask most about this design, and the reasoning behind each answer.

## Why not just use LZA or Control Tower?

For a real organization, do. They're maintained by AWS and mapped to compliance frameworks. But
they're built to run for years: tearing them down is manual, closing accounts takes 90 days, and a
default LZA costs about £50–150 a month. This repo builds the same blocks in Terraform so the whole
thing can be built and destroyed on demand. [03-lza-mapping.md](03-lza-mapping.md) maps each one, and
[`lza-reference/`](../lza-reference/) shows the equivalent LZA config.

## Isn't it risky to let AI take actions without a human?

That's why the design puts the risk in the code, not the model. The model can only *choose* from six
actions, and they're all reversible containment. Code re-checks every choice against an allow-list of
accounts and actions, and the most disruptive action is switched off by default. The Lambda that talks
to the model has no permission to change anything, and the Lambda that acts never talks to the model.
Everything is logged and alerted. The trade-off is a few seconds of containment, sometimes wrongly
applied and undone in a minute, against tens of minutes of an attacker moving freely.

## What about prompt injection, such as a finding with malicious text in it?

Worst case, it makes Claude pick a different item from the safe menu. It can't create a new action,
reach a different account, or turn on suspend. It's the same reason you validate input rather than
trust it.

## What if Bedrock is down or slow?

After a 20-second read timeout, a fixed rule decides: severity 7 or more on an instance means snapshot
and quarantine. The AI makes the decisions smarter, but safety never depends on it.

## Why use AI at all, if a rule works?

Rules are fine for the five findings you thought of. GuardDuty has 100+ finding types, and context
matters: tags, the role, a remote IP. The model reads the whole finding and picks the proportionate
response, and its reasoning goes into the alert, which helps the person who reviews it.

## How do you stop false positives causing outages?

Tag-based policy (stage 5, exercise A), the severity threshold (stage 5, exercise C), the account
allow-list, and every action being reversible. For production, also add a per-hour action budget and
exclusions for business-critical resources.

## How does the cross-account access work?

The act Lambda's role can only call `sts:AssumeRole`, and only into two roles. Each of those roles
trusts the Audit account *and* checks that `aws:PrincipalArn` is exactly that Lambda role. The executor
role can only describe, snapshot, change security groups, add NACL rules and add a role policy. The
org-mover role can only move listed accounts between Workloads and Suspended.

## Why is the decide Lambda in a VPC with no internet?

Data exfiltration and supply chain: the only route out is the private Bedrock endpoint, so finding
data never crosses the internet. The act Lambda is outside the VPC because the Organizations API has
no endpoint in eu-west-2, and it only calls AWS APIs.

## How long does containment really take?

Seconds from the moment the finding reaches EventBridge (about 8 seconds in testing). GuardDuty itself
takes minutes to raise a finding, and that part is AWS's. Shortening it means more signal sources, for
example runtime monitoring.

## What would you add for production?

- Security Hub as the single findings bus.
- KMS keys on the log bucket.
- An IAM Identity Center permission set for break-glass access.
- A per-hour action budget and a circuit breaker.
- Tests that run every playbook against a sandbox account nightly.
- The playbook menu in a versioned, code-reviewed config.
- Multi-region.
