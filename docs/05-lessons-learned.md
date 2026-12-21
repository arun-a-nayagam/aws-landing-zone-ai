# Lessons from the first real deployment

Things that went wrong the first time this was deployed to a real AWS account, and how each was fixed.
They are all handled in the code or the stage docs now, but they're worth knowing.

| What happened | Why | Fix |
|---|---|---|
| `AlreadyInOrganizationException` when creating the Organization | The account already ran an Organization | `terraform import` the existing one (stage 1) |
| GuardDuty delegated admin failed with `BadRequestException` | The Audit account had only just been created | Wait about 5 minutes and apply again (stage 2) |
| "A detector already exists" in the Audit account | Making Audit the GuardDuty admin switches GuardDuty on there automatically, and AWS won't delete it while Audit is admin | Audit's detector is now looked up with a `data` block, not created (`modules/guardduty`) |
| The GuardDuty member was replaced on every plan | AWS doesn't return `email` and `invite` for organization members | `lifecycle { ignore_changes = [email, invite] }` |
| Destroy failed: member "still associated" | Organization members must be unlinked before they can be deleted | A destroy-time `local-exec` in `modules/guardduty` runs `aws guardduty disassociate-members` before the member is deleted |
| A second quarantine of the same instance broke its undo | The second run recorded the quarantine group as the "original" groups | `act.py` skips interfaces that are already isolated, so the first undo record stays valid |
| Python scripts failed with `MissingDependencyException` | `aws login` credentials need the AWS CRT add-on in Python | `botocore[crt]` in `requirements-dev.txt` |
| After destroy, GuardDuty in Audit, the logs and the evidence snapshots were still there (and would start costing money) | Terraform only deletes what it created: AWS switched Audit's GuardDuty on by itself, CloudTrail wrote the logs and the Act Lambda took the snapshots | Destroy-time commands delete the snapshots (`modules/target`) and turn off Audit's GuardDuty (`modules/guardduty-admin`, now in the baseline); `force_destroy` empties the log bucket |
| `watch.py` waited forever | It only shows decisions made after it starts | Start `watch.py` first, then trigger |
| Every Bedrock call failed with `Error 002: Access to Bedrock models is not allowed for this account` | An account-level restriction on Bedrock (seen on an account that had been dormant for years), even for Amazon's own models | Open an **Account and billing** support case; meanwhile the fallback rule keeps containment working (stage 4) |
