"""
Step 1 of the Step Functions workflow: ask Claude what to do.

Input : the GuardDuty event exactly as EventBridge delivered it.
Output: {"finding": {...short summary...}, "decision": {...}, "timings": {...}}

Claude is called through the Bedrock "Converse" API with one tool, choose_playbook.
We FORCE Claude to call that tool (toolChoice), so the answer always comes back
as structured JSON that matches our schema, never as free text we would have to parse.

If Bedrock fails or times out, a simple fixed rule decides instead, so an outage
of the AI never means "no containment".
"""
import json
import os
from datetime import datetime, timezone

import boto3
from botocore.config import Config

from playbooks import ACTION_NAMES, menu_text

MODEL_ID = os.environ.get("MODEL_ID", "eu.anthropic.claude-sonnet-4-6")
MAX_ACTIONS = 3

# Short timeouts: this is a race. If Claude is slow we fall back rather than wait.
_bedrock = None


def bedrock():
    global _bedrock
    if _bedrock is None:
        _bedrock = boto3.client(
            "bedrock-runtime",
            config=Config(connect_timeout=5, read_timeout=20, retries={"max_attempts": 2}),
        )
    return _bedrock


SYSTEM_PROMPT = """You are an automated cloud security responder. A GuardDuty finding has just
fired in an AWS account. Choose the containment actions to run NOW, with no human in the loop.

Rules:
- Choose only from the playbook menu below. Choose between 1 and 3 actions.
- Prefer the smallest action that stops the threat. Snapshot before quarantine when an instance is involved.
- Only choose suspend_account when the finding shows the account's own credentials or control plane are compromised, not for a single instance.
- If the finding is low risk or unclear, choose notify_only.
- Keep the reason to two short sentences a security engineer can read in a Slack alert.

Playbook menu:
{menu}
"""

TOOL = {
    "toolSpec": {
        "name": "choose_playbook",
        "description": "Record the containment actions to run for this finding.",
        "inputSchema": {
            "json": {
                "type": "object",
                "properties": {
                    "actions": {
                        "type": "array",
                        "items": {"type": "string", "enum": ACTION_NAMES},
                        "minItems": 1,
                        "maxItems": MAX_ACTIONS,
                    },
                    "reason": {"type": "string"},
                },
                "required": ["actions", "reason"],
            }
        },
    }
}


def summarise(event):
    """Pull out only the parts of the finding Claude needs. Smaller prompt = faster answer."""
    d = event["detail"]
    resource = d.get("resource", {})
    instance = resource.get("instanceDetails", {})
    action = d.get("service", {}).get("action", {})
    return {
        "id": d["id"],
        "type": d["type"],
        "title": d.get("title", ""),
        "description": d.get("description", ""),
        "severity": d.get("severity", 0),
        "account_id": d["accountId"],
        "region": d["region"],
        "resource_type": resource.get("resourceType", ""),
        "instance_id": instance.get("instanceId", ""),
        "instance_role_arn": instance.get("iamInstanceProfile", {}).get("arn", ""),
        "instance_tags": {t["key"]: t["value"] for t in instance.get("tags", [])},
        "remote_ip": find_remote_ip(action),
        "action_type": action.get("actionType", ""),
        "is_sample": bool(d.get("service", {}).get("additionalInfo", {}).get("sample")),
    }


def find_remote_ip(action):
    """GuardDuty puts the remote IP in a different place for each kind of finding."""
    for key in ("networkConnectionAction", "awsApiCallAction", "dnsRequestAction"):
        ip = action.get(key, {}).get("remoteIpDetails", {}).get("ipAddressV4")
        if ip:
            return ip
    probes = action.get("portProbeAction", {}).get("portProbeDetails", [])
    if probes:
        return probes[0].get("remoteIpDetails", {}).get("ipAddressV4", "")
    return ""


def fallback_decision(finding):
    """Used only if Claude cannot be reached. Plain, predictable rules."""
    if finding["severity"] >= 7 and finding["instance_id"]:
        actions = ["snapshot_volumes", "quarantine_instance"]
    else:
        actions = ["notify_only"]
    return {"actions": actions, "reason": "Claude was unavailable, so the fixed fallback rule decided.",
            "decided_by": "fallback-rule"}


def ask_claude(finding):
    response = bedrock().converse(
        modelId=MODEL_ID,
        system=[{"text": SYSTEM_PROMPT.format(menu=menu_text())}],
        messages=[{"role": "user", "content": [{"text": "GuardDuty finding:\n" + json.dumps(finding, indent=2)}]}],
        toolConfig={"tools": [TOOL], "toolChoice": {"tool": {"name": "choose_playbook"}}},
        inferenceConfig={"maxTokens": 400, "temperature": 0},
    )
    for block in response["output"]["message"]["content"]:
        if "toolUse" in block:
            choice = block["toolUse"]["input"]
            # Belt and braces: drop anything not on the menu even though the schema forbids it.
            actions = [a for a in choice.get("actions", []) if a in ACTION_NAMES][:MAX_ACTIONS]
            if not actions:
                raise ValueError("Claude chose no valid actions")
            return {"actions": actions, "reason": choice.get("reason", ""), "decided_by": MODEL_ID}
    raise ValueError("Claude did not call the choose_playbook tool")


def handler(event, context=None):
    finding = summarise(event)
    try:
        decision = ask_claude(finding)
    except Exception as err:  # any Bedrock problem -> fixed rule, never "do nothing"
        print(f"Claude call failed, using fallback: {err!r}")
        decision = fallback_decision(finding)
        decision["error"] = str(err)

    return {
        "finding": finding,
        "decision": decision,
        "timings": {
            # "time" is when EventBridge received the finding from GuardDuty: our clock starts here.
            "detected_at": event.get("time") or now_iso(),
            "decided_at": now_iso(),
        },
    }


def now_iso():
    return datetime.now(timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")
