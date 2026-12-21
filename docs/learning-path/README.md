# Learning path: build it yourself, one stage at a time

Every stage follows the same pattern:

1. **Read** the files named at the top of the stage. Each Terraform file starts with a comment explaining its purpose.
2. **Apply** that stage yourself.
3. **Verify** in the console and the CLI. Each stage says exactly what you should see.
4. **Change it yourself**: one small exercise that makes you edit the code and watch the effect.
5. **Check your understanding**: three questions, with the answers folded underneath. Try each one before opening the answer.

| Stage | What you build | Layer | Time |
|---|---|---|---|
| [0](stage-0-prerequisites.md) | Laptop tools, Management account, state bucket | one-off | 20 min |
| [1](stage-1-organization.md) | Organization, OUs, SCPs, three accounts | foundation (kept) | 30 min |
| [2](stage-2-logging-and-baseline.md) | Log Archive bucket, org CloudTrail, GuardDuty admin, account baselines | baseline | 20 min |
| [3](stage-3-detection.md) | Victim EC2, GuardDuty, Config rules | demo (on demand) | 20 min |
| [4](stage-4-private-network-and-bedrock.md) | Private VPC, Bedrock endpoint | demo | 15 min |
| [5](stage-5-response-pipeline.md) | EventBridge, Step Functions, Lambdas, audit log, alerts | demo | 30 min |
| [6](stage-6-run-and-destroy.md) | Trigger, watch, undo, destroy | demo | 15 min |

Stages 3–5 build up `deployments/dev/demo` gradually with `-target`. Once you've been through
them, a normal `terraform apply` builds the whole demo in one go.
