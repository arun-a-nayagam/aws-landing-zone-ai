# Stage 6: run it, then tear it down

## The three triggers

| Command | What happens | How long |
|---|---|---|
| `./demo/trigger.sh simulate` | Starts the workflow with a realistic finding about **your real instance**. Real Claude decision, real containment. | seconds |
| `./demo/trigger.sh live` | The instance really looks up the C2 test domain, so GuardDuty raises a real finding. | 5–15 min, then seconds |
| `./demo/trigger.sh sample` | GuardDuty's built-in sample. The resources are fake, so it's a dry run. | seconds |

Before showing it to someone, run `live` about 15 minutes ahead so a real GuardDuty finding has already
been handled and is in the table and your inbox. Use `simulate` for the on-screen run, and start
`python3 demo/watch.py` **before** you trigger (it only shows decisions made after it starts).

## Trying suspend_account

Set `allow_suspend = true` in `terraform.tfvars` and apply. Claude only picks it for account-level
compromise, so to see it, edit the simulate event's `type` to something like
`UnauthorizedAccess:IAMUser/InstanceCredentialExfiltration.OutsideAWS`. Afterwards, `undo.py`
moves Dev back. While Dev is in Suspended, only the break-glass role works there.

## Destroy (~5–10 min)

```bash
cd deployments/dev/demo && terraform destroy
```
Destroy also deletes the **evidence snapshots** the Act Lambda took (EC2 → Snapshots, tag
`ai-remediation-finding`). Terraform didn't create them, so a destroy-time command in `modules/target`
deletes them with your `demo-dev` CLI profile. A real system would keep evidence; this is a demo, so
it leaves nothing behind.

Left in place on purpose: the **foundation** and **baseline** layers. They cost about £0 and are protected.

Destroy unlinks Dev from Audit's GuardDuty for you first (a destroy-time command in
`modules/guardduty`, using your `demo-audit` CLI profile). If it still stops with
`cannot delete the given member account ID since it is still associated`, unlink by hand and run
`terraform destroy` again:
```bash
DET=$(aws guardduty list-detectors --profile demo-audit --query 'DetectorIds[0]' --output text)
aws guardduty disassociate-members --profile demo-audit --detector-id $DET --account-ids <dev-account-id>
```

Deleting the Lambda's network interfaces can occasionally add a few minutes to the VPC destroy. That's normal.

## Cost

| | Cost |
|---|---|
| Foundation + baseline, always on | ~£0 (org trail's first copy is free; S3 is pennies) |
| Demo while up | ~£0.05/hour (VPC endpoint in 2 AZs, t3.micro, public IPv4) |
| Each Claude decision | < 1p |
| GuardDuty | free for 30 days, then pennies for an idle demo |
| Demo forgotten for a month | ~£25 (which is why the budget alert is there) |

## Check your understanding

1. Why does `terraform destroy` in the demo folder leave the organization and logging alone?

   <details><summary>Answer</summary>

   Each layer has its own state file. The demo layer only knows about its own resources, and reads the foundation and baseline through `terraform_remote_state` without owning them.

   </details>

2. Why must Dev be unlinked from GuardDuty before the member can be deleted?

   <details><summary>Answer</summary>

   For organization members, AWS refuses to delete a member that's still associated, so security tooling can't be switched off in one step. `disassociate-members` comes first.

   </details>

3. What still costs money after the demo is destroyed?

   <details><summary>Answer</summary>

   Almost nothing: the org CloudTrail (first copy free), a few pence of S3 storage, GuardDuty in Audit after its 30-day trial, but nothing from the demo layer.

   </details>
