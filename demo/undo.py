"""
Prove every action is reversible: read the audit record and put things back.

    python3 demo/undo.py <finding_id>

Snapshots are kept (they are evidence) until the demo is destroyed, which deletes them.
Uses YOUR admin access (demo-dev / demo-management profiles), not the pipeline's roles.
"""
import json
import sys

import boto3
from boto3.dynamodb.conditions import Key

REGION = "eu-west-2"
finding_id = sys.argv[1]

audit = boto3.Session(profile_name="demo-audit", region_name=REGION)
items = audit.resource("dynamodb").Table("ai-remediation-decisions").query(
    KeyConditionExpression=Key("finding_id").eq(finding_id))["Items"]
if not items:
    sys.exit(f"No record for {finding_id}")
record = json.loads(max(items, key=lambda i: i["contained_at"])["record"])

dev = boto3.Session(profile_name="demo-dev", region_name=REGION)
for r in record["results"]:
    if r["status"] != "done":
        continue
    undo, name = r.get("undo", {}), r["action"]
    if name == "quarantine_instance":
        ec2 = dev.client("ec2")
        for eni, groups in undo["original_security_groups"].items():
            ec2.modify_network_interface_attribute(NetworkInterfaceId=eni, Groups=groups)
        print(f"Restored security groups on {', '.join(undo['original_security_groups'])}")
    elif name == "revoke_role_sessions":
        dev.client("iam").delete_role_policy(RoleName=undo["role_name"], PolicyName=undo["policy_name"])
        print(f"Removed session-revoke policy from {undo['role_name']}")
    elif name == "block_ip":
        ec2 = dev.client("ec2")
        for egress in (False, True):
            ec2.delete_network_acl_entry(NetworkAclId=undo["network_acl_id"], RuleNumber=undo["rule_number"], Egress=egress)
        print(f"Removed NACL rule {undo['rule_number']}")
    elif name == "suspend_account":
        org = boto3.Session(profile_name="demo-management", region_name=REGION).client("organizations")
        acct = record["finding"]["account_id"]
        current = org.list_parents(ChildId=acct)["Parents"][0]["Id"]
        org.move_account(AccountId=acct, SourceParentId=current, DestinationParentId=undo["previous_parent_id"])
        print(f"Moved account {acct} back to {undo['previous_parent_id']}")
    elif name == "snapshot_volumes":
        print(f"Kept evidence snapshots: {', '.join(undo['snapshot_ids'])}")
print("Done.")
