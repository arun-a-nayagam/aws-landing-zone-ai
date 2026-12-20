"""act.py against a fake AWS (moto). No real AWS account is touched."""
import importlib
import json

import boto3
import botocore.client
import pytest
from moto import mock_aws

REGION = "eu-west-2"


@pytest.fixture
def world(monkeypatch):
    with mock_aws():
        # Workload VPC with a normal SG and the quarantine SG, plus one instance with a role.
        ec2 = boto3.client("ec2", region_name=REGION)
        vpc = ec2.create_vpc(CidrBlock="10.0.0.0/16")["Vpc"]["VpcId"]
        subnet = ec2.create_subnet(VpcId=vpc, CidrBlock="10.0.1.0/24")["Subnet"]["SubnetId"]
        web_sg = ec2.create_security_group(GroupName="web", Description="web", VpcId=vpc)["GroupId"]
        q_sg = ec2.create_security_group(GroupName="ai-quarantine", Description="q", VpcId=vpc)["GroupId"]
        iam = boto3.client("iam")
        iam.create_role(RoleName="demo-target", AssumeRolePolicyDocument="{}")
        iam.create_instance_profile(InstanceProfileName="demo-target")
        iam.add_role_to_instance_profile(InstanceProfileName="demo-target", RoleName="demo-target")
        # A role named like the real executor role, so assume_role works in moto.
        iam.create_role(RoleName="ai-remediation-executor", AssumeRolePolicyDocument="{}")
        inst = ec2.run_instances(ImageId="ami-12c6146b", MinCount=1, MaxCount=1, SubnetId=subnet,
                                 SecurityGroupIds=[web_sg])["Instances"][0]["InstanceId"]
        account = boto3.client("sts").get_caller_identity()["Account"]

        monkeypatch.setenv("ALLOWED_ACCOUNT_IDS", account)
        monkeypatch.setenv("ALLOW_SUSPEND", "false")
        import act
        importlib.reload(act)  # re-read env vars

        finding = {"id": "f-1", "type": "Backdoor:EC2/C&CActivity.B!DNS", "severity": 8,
                   "account_id": account, "region": REGION, "resource_type": "Instance",
                   "instance_id": inst, "instance_role_arn": f"arn:aws:iam::{account}:instance-profile/demo-target",
                   "remote_ip": "198.51.100.7", "is_sample": False}
        yield {"act": act, "ec2": ec2, "iam": iam, "finding": finding, "web_sg": web_sg, "q_sg": q_sg, "inst": inst}


def run(world, actions):
    event = {"finding": world["finding"],
             "decision": {"actions": actions, "reason": "test", "decided_by": "test"},
             "timings": {"detected_at": "2026-01-01T12:00:00Z", "decided_at": "2026-01-01T12:00:02Z"}}
    return world["act"].handler(event)


def test_quarantine_swaps_security_groups_and_records_undo(world, monkeypatch):
    # Record the real API call: moto adds groups instead of replacing them, AWS replaces.
    calls = []
    real = botocore.client.BaseClient._make_api_call

    def spy(self, op, params):
        calls.append((op, params))
        return real(self, op, params)

    monkeypatch.setattr(botocore.client.BaseClient, "_make_api_call", spy)
    out = run(world, ["quarantine_instance"])
    r = out["results"][0]
    assert r["status"] == "done", r
    modify = [p for op, p in calls if op == "ModifyNetworkInterfaceAttribute"]
    assert len(modify) == 1 and modify[0]["Groups"] == [world["q_sg"]]
    assert list(r["undo"]["original_security_groups"].values()) == [[world["web_sg"]]]


def test_quarantine_twice_keeps_the_first_undo_record(world):
    # An instance already in the quarantine group (e.g. a second finding for it).
    subnet = world["ec2"].describe_instances(InstanceIds=[world["inst"]])["Reservations"][0]["Instances"][0]["SubnetId"]
    isolated = world["ec2"].run_instances(ImageId="ami-12c6146b", MinCount=1, MaxCount=1, SubnetId=subnet,
                                          SecurityGroupIds=[world["q_sg"]])["Instances"][0]["InstanceId"]
    world["finding"]["instance_id"] = isolated
    r = run(world, ["quarantine_instance"])["results"][0]
    assert r["status"] == "done", r
    assert "Already isolated" in r["detail"]
    assert r["undo"]["original_security_groups"] == {}


def test_snapshot_revoke_and_block_ip(world):
    out = run(world, ["snapshot_volumes", "revoke_role_sessions", "block_ip"])
    assert [r["status"] for r in out["results"]] == ["done", "done", "done"], out["results"]
    pol = world["iam"].get_role_policy(RoleName="demo-target", PolicyName="ai-remediation-revoke-older-sessions")
    doc = pol["PolicyDocument"] if isinstance(pol["PolicyDocument"], dict) else json.loads(pol["PolicyDocument"])
    assert doc["Statement"][0]["Effect"] == "Deny"
    assert out["results"][2]["undo"]["rule_number"] >= 1


def test_suspend_is_off_by_default(world):
    out = run(world, ["suspend_account"])
    assert out["results"][0]["status"] == "skipped"
    assert "ALLOW_SUSPEND" in out["results"][0]["detail"]


def test_account_not_on_allow_list_is_refused(world):
    world["finding"]["account_id"] = "999999999999"
    out = run(world, ["quarantine_instance"])
    assert out["results"][0]["status"] == "skipped"


def test_sample_findings_are_dry_run(world):
    world["finding"]["is_sample"] = True
    out = run(world, ["quarantine_instance", "notify_only"])
    assert [r["status"] for r in out["results"]] == ["dry_run", "done"]


def test_unknown_action_is_refused(world):
    out = run(world, ["terminate_instance"])
    assert out["results"][0] == {"action": "terminate_instance", "status": "skipped", "detail": "not on the playbook menu"}


def test_summary_and_timer(world):
    out = run(world, ["notify_only"])
    assert float(out["timings"]["seconds_to_contain"]) > 0
    assert "Detection to containment" in out["summary_text"]
