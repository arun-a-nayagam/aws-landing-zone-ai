import copy
import json
import pathlib

import decide

EVENT = json.loads((pathlib.Path(__file__).parent / "sample_event.json").read_text())


class FakeBedrock:
    def __init__(self, tool_input=None, error=None):
        self.tool_input, self.error, self.calls = tool_input, error, []

    def converse(self, **kwargs):
        self.calls.append(kwargs)
        if self.error:
            raise self.error
        return {"output": {"message": {"content": [{"toolUse": {"name": "choose_playbook", "input": self.tool_input}}]}}}


def test_summary_pulls_out_the_key_fields():
    f = decide.summarise(EVENT)
    assert f["type"] == "Backdoor:EC2/C&CActivity.B!DNS"
    assert f["instance_id"] == "i-REPLACED"
    assert f["account_id"] == "333333333333"
    assert f["is_sample"] is False
    assert f["instance_tags"] == {"Name": "ai-remediation-demo-victim"}


def test_claude_choice_is_used_and_tool_is_forced(monkeypatch):
    fake = FakeBedrock({"actions": ["snapshot_volumes", "quarantine_instance"], "reason": "C2 traffic."})
    monkeypatch.setattr(decide, "_bedrock", fake)
    out = decide.handler(EVENT)
    assert out["decision"]["actions"] == ["snapshot_volumes", "quarantine_instance"]
    assert out["decision"]["decided_by"] == decide.MODEL_ID
    assert fake.calls[0]["toolConfig"]["toolChoice"] == {"tool": {"name": "choose_playbook"}}
    assert out["timings"]["detected_at"] == "2026-01-01T12:00:00Z"


def test_invented_actions_are_dropped(monkeypatch):
    monkeypatch.setattr(decide, "_bedrock", FakeBedrock({"actions": ["delete_everything", "quarantine_instance"], "reason": "x"}))
    assert decide.handler(EVENT)["decision"]["actions"] == ["quarantine_instance"]


def test_only_invented_actions_falls_back(monkeypatch):
    monkeypatch.setattr(decide, "_bedrock", FakeBedrock({"actions": ["terminate_instance"], "reason": "x"}))
    d = decide.handler(EVENT)["decision"]
    assert d["decided_by"] == "fallback-rule"


def test_bedrock_outage_uses_fallback_rule(monkeypatch):
    monkeypatch.setattr(decide, "_bedrock", FakeBedrock(error=TimeoutError("slow")))
    d = decide.handler(EVENT)["decision"]
    assert d == {**d, "decided_by": "fallback-rule", "actions": ["snapshot_volumes", "quarantine_instance"]}


def test_low_severity_fallback_is_notify_only(monkeypatch):
    monkeypatch.setattr(decide, "_bedrock", FakeBedrock(error=RuntimeError("down")))
    ev = copy.deepcopy(EVENT)
    ev["detail"]["severity"] = 3
    assert decide.handler(ev)["decision"]["actions"] == ["notify_only"]


def test_remote_ip_found_for_network_findings():
    action = {"networkConnectionAction": {"remoteIpDetails": {"ipAddressV4": "198.51.100.7"}}}
    assert decide.find_remote_ip(action) == "198.51.100.7"
