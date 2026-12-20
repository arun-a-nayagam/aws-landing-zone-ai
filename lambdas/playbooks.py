"""
The playbook menu: the ONLY actions the system can ever take.

Claude picks from this list. It cannot invent a new action, because:
  1. decide.py gives Claude a tool whose "actions" field only accepts these names, and
  2. act.py checks every name again against this list before doing anything.

Every action is containment, and every one can be undone (see demo/undo.py).
Nothing here deletes or terminates anything.
"""

PLAYBOOKS = {
    "notify_only": {
        "tier": 0,
        "description": "Do nothing except log and alert. Use for low-risk or unclear findings.",
    },
    "snapshot_volumes": {
        "tier": 1,
        "description": "Take EBS snapshots of the instance's disks, to keep evidence for investigation.",
    },
    "quarantine_instance": {
        "tier": 2,
        "description": "Swap the instance's security groups for a quarantine group with no inbound "
                       "or outbound rules, cutting it off the network. Undo: put the old groups back.",
    },
    "revoke_role_sessions": {
        "tier": 2,
        "description": "Add a deny policy to the instance's IAM role that blocks every credential "
                       "issued before now, so stolen keys stop working. Undo: remove the policy.",
    },
    "block_ip": {
        "tier": 2,
        "description": "Add a deny rule for the remote IP address in the finding to the subnet's "
                       "network ACL. Only possible when the finding names a remote IP.",
    },
    "suspend_account": {
        "tier": 3,
        "description": "Move the whole AWS account into the Suspended OU, where a deny-all SCP stops "
                       "almost everything. Only for clear signs that the account itself is "
                       "compromised. Undo: move the account back.",
    },
}

ACTION_NAMES = list(PLAYBOOKS)


def menu_text():
    """The menu as plain text, for Claude's prompt."""
    return "\n".join(
        f"- {name} (tier {p['tier']}): {p['description']}" for name, p in PLAYBOOKS.items()
    )
