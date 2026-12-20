"""
The on-screen timer. Waits for the next decision to land in the audit table and shows
detection-to-containment time, Claude's reasoning, and what was done.

    python3 demo/watch.py          (uses the demo-audit AWS profile)
"""
import json
import sys
import time
from datetime import datetime, timezone

import boto3

TABLE = "ai-remediation-decisions"
started = datetime.now(timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")
table = boto3.Session(profile_name="demo-audit", region_name="eu-west-2").resource("dynamodb").Table(TABLE)

print("Waiting for a GuardDuty finding to be handled... (Ctrl+C to stop)")
t0 = time.time()
while True:
    # Small demo table, so a scan is fine. Look for anything contained since we started.
    items = [i for i in table.scan()["Items"] if i["contained_at"] >= started]
    if items:
        break
    sys.stdout.write(f"\r  waiting {time.time() - t0:6.1f}s")
    sys.stdout.flush()
    time.sleep(1)

item = max(items, key=lambda i: i["contained_at"])
record = json.loads(item["record"])
print("\n")
print("=" * 64)
print(f"  DETECTION -> CONTAINMENT:  {item['seconds_to_contain']} seconds")
print("=" * 64)
print(f"  Finding : {record['finding']['type']}  (severity {record['finding']['severity']})")
print(f"  Resource: {record['finding']['instance_id'] or record['finding']['resource_type']}")
print(f"  Decided : {record['decision']['decided_by']}")
print(f"  Reason  : {record['decision']['reason']}")
print()
for r in record["results"]:
    print(f"  [{r['status'].upper():8}] {r['action']}: {r['detail']}")
print()
print(f"  Undo it : python3 demo/undo.py {item['finding_id']}")
