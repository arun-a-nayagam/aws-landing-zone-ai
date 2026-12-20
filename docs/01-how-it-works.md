# How it works: one finding, start to finish

Follow one event through the system. The file that does each step is in brackets.

## 0. The setup

- The **Dev** account has one EC2 instance, the "victim" (`modules/target`). It has no inbound ports.
- GuardDuty runs in Dev and in **Audit**. Audit is GuardDuty's *administrator*, so every Dev
  finding also appears in Audit (`modules/guardduty`, `modules/foundation`).
- All the response machinery lives in Audit. That is the usual pattern: security tooling sits in
  its own account, away from the workloads it protects.

## 1. Something bad happens (Dev)

`demo/trigger.sh live` makes the instance look up `guarddutyc2activityb.com`, a test domain that
GuardDuty treats as a known "command and control" server. GuardDuty reads the VPC's DNS logs, so
it needs no agent on the instance. It raises the finding **Backdoor:EC2/C&CActivity.B!DNS**,
severity 8 (High).

## 2. EventBridge starts the workflow (Audit)

Every GuardDuty finding is also published as an **EventBridge event**. Our rule matches
`source = aws.guardduty` with `severity >= 4` and starts the Step Functions workflow, passing it
the whole finding (`modules/remediation/main.tf`, "EventBridge: the trigger").

**The timer starts here.** The event's `time` field records when the finding arrived.

## 3. Step Functions runs four steps (Audit)

Step Functions is a managed workflow: a list of steps with retries and error handling. You can
watch it light up in the console. The definition is `modules/remediation/workflow.asl.json`.

```
Decide ─▶ Act ─▶ Record ─▶ Notify
   └───────┴─── on any error ─▶ NotifyFailure ("human needed")
```

### Decide: Claude chooses (`lambdas/decide.py`)

1. It shrinks the large finding down to about ten useful fields (type, severity, account, instance, role, remote IP).
2. It calls Claude with the Bedrock **Converse API** and gives it **one tool**, `choose_playbook`.
   The tool's `actions` field is an `enum` of the menu names. `toolChoice` **forces** Claude to
   call that tool, so the answer is always structured JSON like:
   ```json
   {"actions": ["snapshot_volumes", "quarantine_instance"],
    "reason": "Instance is talking to a known C2 domain. Preserve evidence, then isolate it."}
   ```
3. It removes anything that isn't on the menu anyway. This double-checks the schema.
4. If Bedrock fails or takes more than about 20 seconds, it uses a **fixed fallback rule**
   instead: severity of 7 or more on an instance means snapshot and quarantine, otherwise notify only.

The Lambda runs in a **private VPC with no internet access**. Its only way out is an
*interface VPC endpoint* for Bedrock, so the call to Claude never leaves the AWS network (`modules/network`).

### Act: code enforces, then executes (`lambdas/act.py`)

For each chosen action, `check_guardrails()` asks four questions:
- Is it on the menu?
- Is the account on the allow-list?
- Does the action need an instance, and is there one?
- Is suspend switched on?

Anything that fails is **skipped and logged**, never silently dropped.

To make changes it **assumes a role** in the target account. The Act Lambda's own role can do
nothing except `sts:AssumeRole` into:
- `ai-remediation-executor` in Dev (`modules/target`), which can only describe, snapshot,
  change security groups, add NACL rules and add a role policy. It cannot delete or terminate anything.
- `ai-remediation-org-mover` in Management (`modules/org-mover`), which can only move the listed
  accounts from Workloads to Suspended.

Each action returns an `undo` block, such as the original security group ids, which
`demo/undo.py` uses later.

It then stops the timer: `seconds_to_contain = contained_at − detected_at`.

### Record: the audit log (DynamoDB)

Step Functions writes the whole story to the `ai-remediation-decisions` table **directly,
without a Lambda**: the finding, Claude's actions and reason, the result of each action, and the timings.

### Notify: tell people afterwards (SNS email)

A plain-text summary goes out by email, for example:
```
GuardDuty: Backdoor:EC2/C&CActivity.B!DNS (severity 8)
Decided by: eu.anthropic.claude-sonnet-4-6
Reason: Instance is querying a known C2 domain. Preserve evidence, then isolate.
[DONE] snapshot_volumes: Snapshots started: snap-0abc...
[DONE] quarantine_instance: Instance isolated with sg-0def...
Detection to containment: 6.4 seconds
```

## 4. Undo

`python3 demo/undo.py <finding_id>` reads the record and reverses each action using *your* admin
access. That reversibility is what makes it acceptable to let the AI act without asking first.

## Why the two Lambdas are split

- **Decide** talks to the AI. It has **no permission to change anything**.
- **Act** has the (narrow) permissions. It **never talks to the AI**.

So even a prompt-injection attack hidden inside a finding can only, at worst, pick a different
item from a safe menu.
