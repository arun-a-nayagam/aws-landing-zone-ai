# LZA reference snippets

These are **illustrative excerpts** showing how the same design is expressed in the Landing Zone
Accelerator's configuration files. They are **not deployed** by this repo. Field names follow
the LZA configuration reference. Check them against the LZA version you install, because the schema
changes between releases.

| File | Matches |
|---|---|
| `accounts-config.yaml` | `modules/foundation`: accounts |
| `organization-config.yaml` | `modules/foundation`: OUs and SCPs |
| `security-config.yaml` | GuardDuty, Config rules, account baselines |
| `global-config.yaml` | home region, org CloudTrail, log retention |
| `service-control-policies/suspended-deny-all.json` | the Suspended OU SCP |
