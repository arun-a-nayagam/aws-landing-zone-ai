"""
Step 2 of the Step Functions workflow: carry out what Claude chose.

Claude only SUGGESTS. This file is where the rules are enforced, in plain code
that the AI cannot change:

  1. Every action must be on the playbook menu (playbooks.py).
  2. We only act in accounts on the ALLOWED_ACCOUNT_IDS list. The Management,
     Audit and Log Archive accounts are never on it.
  3. suspend_account is switched off unless ALLOW_SUSPEND is "true".
  4. GuardDuty "sample" findings point at made-up resources, so we only log
     what we WOULD have done (dry run).

This Lambda has almost no permissions of its own. To touch the workload account
it assumes a role there (ai-remediation-executor), and to move an account between
OUs it assumes a role in the Management account (ai-remediation-org-mover).
"""
import json
import os
from datetime import datetime, timezone

import boto3

from playbooks import PLAYBOOKS

EXECUTOR_ROLE_NAME = os.environ.get("EXECUTOR_ROLE_NAME", "ai-remediation-executor")
ORG_MOVER_ROLE_ARN = os.environ.get("ORG_MOVER_ROLE_ARN", "")
SUSPENDED_OU_ID = os.environ.get("SUSPENDED_OU_ID", "")
QUARANTINE_SG_NAME = os.environ.get("QUARANTINE_SG_NAME", "ai-quarantine")
ALLOWED_ACCOUNT_IDS = [a.strip() for a in os.environ.get("ALLOWED_ACCOUNT_IDS", "").split(",") if a.strip()]
ALLOW_SUSPEND = os.environ.get("ALLOW_SUSPEND", "false").lower() == "true"
REVOKE_POLICY_NAME = "ai-remediation-revoke-older-sessions"


# ---------------------------------------------------------------- helpers

def session_for(role_arn, label):
    """Swap this Lambda's identity for a role in another account (cross-account access)."""
    creds = boto3.client("sts").assume_role(RoleArn=role_arn, RoleSessionName=label)["Credentials"]
    return boto3.Session(
        aws_access_key_id=creds["AccessKeyId"],
        aws_secret_access_key=creds["SecretAccessKey"],
        aws_session_token=creds["SessionToken"],
    )


def now_iso():
    return datetime.now(timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")


def seconds_between(start_iso, end_iso):
    parse = lambda s: datetime.fromisoformat(s.replace("Z", "+00:00"))
    return round((parse(end_iso) - parse(start_iso)).total_seconds(), 2)


def instance_info(ec2, instance_id):
    return ec2.describe_instances(InstanceIds=[instance_id])["Reservations"][0]["Instances"][0]


# ---------------------------------------------------------------- the playbooks
# Each one returns a short "detail" string plus an "undo" dict that demo/undo.py can replay.

def notify_only(finding, aws):
    return "No action taken; alert only.", {}


def snapshot_volumes(finding, aws):
    ec2 = aws.client("ec2", region_name=finding["region"])
    inst = instance_info(ec2, finding["instance_id"])
    snaps = []
    for mapping in inst.get("BlockDeviceMappings", []):
        vol = mapping["Ebs"]["VolumeId"]
        snap = ec2.create_snapshot(
            VolumeId=vol,
            Description=f"Evidence for GuardDuty finding {finding['id']}",
            TagSpecifications=[{"ResourceType": "snapshot", "Tags": [
                {"Key": "ai-remediation-finding", "Value": finding["id"]}]}],
        )
        snaps.append(snap["SnapshotId"])
    return f"Snapshots started: {', '.join(snaps) or 'none'}", {"snapshot_ids": snaps}


def quarantine_instance(finding, aws):
    ec2 = aws.client("ec2", region_name=finding["region"])
    inst = instance_info(ec2, finding["instance_id"])
    sg = ec2.describe_security_groups(Filters=[
        {"Name": "group-name", "Values": [QUARANTINE_SG_NAME]},
        {"Name": "vpc-id", "Values": [inst["VpcId"]]},
    ])["SecurityGroups"]
    if not sg:
        raise RuntimeError(f"No '{QUARANTINE_SG_NAME}' security group in {inst['VpcId']}")
    quarantine_sg = sg[0]["GroupId"]

    original = {}
    for eni in inst["NetworkInterfaces"]:
        groups = [g["GroupId"] for g in eni["Groups"]]
        if groups == [quarantine_sg]:
            continue  # already isolated by an earlier run: keep THAT run's undo record valid
        original[eni["NetworkInterfaceId"]] = groups
        ec2.modify_network_interface_attribute(NetworkInterfaceId=eni["NetworkInterfaceId"],
                                               Groups=[quarantine_sg])
    if not original:
        return f"Already isolated with {quarantine_sg}, nothing changed", {"original_security_groups": {}}
    ec2.create_tags(Resources=[finding["instance_id"]],
                    Tags=[{"Key": "ai-remediation", "Value": "quarantined"}])
    return f"Instance isolated with {quarantine_sg}", {"original_security_groups": original}


def revoke_role_sessions(finding, aws):
    if not finding["instance_role_arn"]:
        raise RuntimeError("Finding has no instance profile, nothing to revoke")
    iam = aws.client("iam")
    profile_name = finding["instance_role_arn"].split("/")[-1]
    role = iam.get_instance_profile(InstanceProfileName=profile_name)["InstanceProfile"]["Roles"][0]["RoleName"]
    # Same idea as the console's "Revoke active sessions" button.
    policy = {"Version": "2012-10-17", "Statement": [{
        "Effect": "Deny", "Action": "*", "Resource": "*",
        "Condition": {"DateLessThan": {"aws:TokenIssueTime": now_iso()}},
    }]}
    iam.put_role_policy(RoleName=role, PolicyName=REVOKE_POLICY_NAME, PolicyDocument=json.dumps(policy))
    return f"Sessions issued before now are denied on role {role}", {"role_name": role, "policy_name": REVOKE_POLICY_NAME}


def block_ip(finding, aws):
    ip = finding["remote_ip"]
    if not ip:
        raise RuntimeError("Finding has no remote IP to block")
    ec2 = aws.client("ec2", region_name=finding["region"])
    subnet = instance_info(ec2, finding["instance_id"])["SubnetId"]
    acl = ec2.describe_network_acls(Filters=[{"Name": "association.subnet-id", "Values": [subnet]}])["NetworkAcls"][0]
    used = {e["RuleNumber"] for e in acl["Entries"]}
    rule = next(n for n in range(1, 100) if n not in used)  # low numbers are checked first
    for egress in (False, True):
        ec2.create_network_acl_entry(NetworkAclId=acl["NetworkAclId"], RuleNumber=rule, Protocol="-1",
                                     RuleAction="deny", Egress=egress, CidrBlock=f"{ip}/32")
    return f"Blocked {ip} on {acl['NetworkAclId']} (rule {rule})", {"network_acl_id": acl["NetworkAclId"], "rule_number": rule}


def suspend_account(finding, aws):
    org = aws.client("organizations")
    parent = org.list_parents(ChildId=finding["account_id"])["Parents"][0]["Id"]
    org.move_account(AccountId=finding["account_id"], SourceParentId=parent, DestinationParentId=SUSPENDED_OU_ID)
    return f"Account moved to Suspended OU {SUSPENDED_OU_ID}", {"previous_parent_id": parent}


ACTIONS = {
    "notify_only": notify_only,
    "snapshot_volumes": snapshot_volumes,
    "quarantine_instance": quarantine_instance,
    "revoke_role_sessions": revoke_role_sessions,
    "block_ip": block_ip,
    "suspend_account": suspend_account,
}
NEEDS_INSTANCE = {"snapshot_volumes", "quarantine_instance", "block_ip"}


# ---------------------------------------------------------------- guardrails + main

def check_guardrails(name, finding):
    """Return a reason to SKIP this action, or None if it may run."""
    if name not in PLAYBOOKS or name not in ACTIONS:
        return "not on the playbook menu"
    if name == "notify_only":
        return None
    if finding["account_id"] not in ALLOWED_ACCOUNT_IDS:
        return f"account {finding['account_id']} is not on the allowed list"
    if name in NEEDS_INSTANCE and not finding["instance_id"]:
        return "finding is not about an EC2 instance"
    if name == "suspend_account" and not ALLOW_SUSPEND:
        return "suspend_account is switched off (ALLOW_SUSPEND=false)"
    return None


def handler(event, context=None):
    finding, decision = event["finding"], event["decision"]
    results = []
    sessions = {}

    for name in decision["actions"]:
        skip = check_guardrails(name, finding)
        if skip:
            results.append({"action": name, "status": "skipped", "detail": skip})
            continue
        if finding["is_sample"] and name != "notify_only":
            results.append({"action": name, "status": "dry_run",
                            "detail": "sample finding: resources are not real, so nothing was changed"})
            continue
        try:
            if name not in sessions:
                if name == "suspend_account":
                    sessions[name] = session_for(ORG_MOVER_ROLE_ARN, "ai-remediation")
                else:
                    sessions.setdefault("workload", session_for(
                        f"arn:aws:iam::{finding['account_id']}:role/{EXECUTOR_ROLE_NAME}", "ai-remediation"))
            aws = sessions.get(name) or sessions["workload"]
            detail, undo = ACTIONS[name](finding, aws)
            results.append({"action": name, "status": "done", "detail": detail, "undo": undo})
        except Exception as err:  # one failed action must not stop the others
            results.append({"action": name, "status": "failed", "detail": str(err)})

    contained_at = now_iso()
    timings = dict(event["timings"], contained_at=contained_at)
    timings["seconds_to_contain"] = str(seconds_between(timings["detected_at"], contained_at))

    return {
        "finding": finding,
        "decision": decision,
        "results": results,
        "timings": timings,
        "summary_text": summary(finding, decision, results, timings),
    }


def summary(finding, decision, results, timings):
    lines = [
        f"GuardDuty: {finding['type']} (severity {finding['severity']})",
        f"Account {finding['account_id']}  Resource {finding['instance_id'] or finding['resource_type']}",
        f"Decided by: {decision['decided_by']}",
        f"Reason: {decision['reason']}",
        "",
    ]
    lines += [f"[{r['status'].upper()}] {r['action']}: {r['detail']}" for r in results]
    lines += ["", f"Detection to containment: {timings['seconds_to_contain']} seconds"]
    return "\n".join(lines)
