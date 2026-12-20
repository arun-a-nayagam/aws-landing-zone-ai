#!/usr/bin/env bash
# Start the demo. Three ways, from most real to fastest:
#
#   ./demo/trigger.sh live      The victim instance looks up a known "command and control" test
#                               domain. GuardDuty spots it and raises a REAL finding, usually in
#                               5-15 minutes. Then the pipeline contains it in seconds.
#
#   ./demo/trigger.sh simulate  Skips the GuardDuty wait: starts the workflow straight away with a
#                               finding about your real instance. Real Claude decision, real
#                               containment, in seconds. Best for a live call.
#
#   ./demo/trigger.sh sample    GuardDuty's built-in sample finding. Instant, but its resources are
#                               fake, so the pipeline only does a dry run.
#
# Run from the repo root after "terraform apply" in deployments/dev/demo.
set -euo pipefail
MODE="${1:-simulate}"
OUT=$(terraform -chdir=deployments/dev/demo output -json demo)
get() { echo "$OUT" | python3 -c "import json,sys; print(json.load(sys.stdin)['$1'])"; }
INSTANCE=$(get instance_id); DEV=$(get dev_account_id); SFN=$(get state_machine_arn)
REGION=eu-west-2

case "$MODE" in
  live)
    aws ssm send-command --profile demo-dev --region $REGION \
      --instance-ids "$INSTANCE" --document-name AWS-RunShellScript \
      --parameters 'commands=["for i in 1 2 3 4 5; do getent hosts guarddutyc2activityb.com; sleep 2; done; echo done"]' \
      --query Command.CommandId --output text
    echo "DNS lookups sent from $INSTANCE. Now run: python3 demo/watch.py  (GuardDuty usually takes 5-15 min)"
    ;;
  simulate)
    TAGS=$(aws ec2 describe-instances --profile demo-dev --region $REGION --instance-ids "$INSTANCE" \
      --query 'Reservations[0].Instances[0].Tags' --output json)
    INPUT=$(python3 - "$INSTANCE" "$DEV" "$TAGS" <<'PY'
import json, sys, uuid
from datetime import datetime, timezone
ev = json.load(open("tests/sample_event.json"))
inst, acct = sys.argv[1], sys.argv[2]
ev["time"] = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
d = ev["detail"]
d["id"] = "simulated-" + uuid.uuid4().hex[:12]
d["accountId"] = acct
d["title"] = d["title"].replace("i-REPLACED", inst)
d["resource"]["instanceDetails"]["instanceId"] = inst
# Real tags from the instance, in GuardDuty's format, so tag-based rules in the prompt work.
d["resource"]["instanceDetails"]["tags"] = [{"key": t["Key"], "value": t["Value"]} for t in json.loads(sys.argv[3] or "[]") or []]
d["resource"]["instanceDetails"]["iamInstanceProfile"]["arn"] = f"arn:aws:iam::{acct}:instance-profile/ai-remediation-demo-instance"
print(json.dumps(ev))
PY
)
    aws stepfunctions start-execution --profile demo-audit --region $REGION \
      --state-machine-arn "$SFN" --input "$INPUT" --query executionArn --output text
    echo "Workflow started. Run: python3 demo/watch.py"
    ;;
  sample)
    DET=$(aws guardduty list-detectors --profile demo-audit --region $REGION --query 'DetectorIds[0]' --output text)
    aws guardduty create-sample-findings --profile demo-audit --region $REGION \
      --detector-id "$DET" --finding-types 'Backdoor:EC2/C&CActivity.B!DNS'
    echo "Sample finding created. Run: python3 demo/watch.py"
    ;;
  *) echo "usage: $0 live|simulate|sample"; exit 1 ;;
esac
