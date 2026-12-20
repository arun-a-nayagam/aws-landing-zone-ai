# Stage 4: private network and Bedrock

**Read:** `modules/network/main.tf`

## What you're building

A VPC in Audit with **no internet gateway and no NAT**. The only way out is an **interface VPC
endpoint** for `bedrock-runtime`. With `private_dns_enabled`, the normal Bedrock hostname resolves to
private IPs inside the VPC, so the Python code needs no special settings. In stage 5, the Lambda
that talks to Claude runs here.

## Before you apply: switch on Claude in Audit

Bedrock models are enabled by default. Older Anthropic models (Claude Sonnet 4.6 and earlier) also
need a one-time use-case form per account (console → **Bedrock** → **Model catalog** → open the model);
Claude Opus 4.7 and later don't. To pick the model, set `model_id` in `terraform.tfvars` (the default
is `eu.anthropic.claude-sonnet-4-6`; for example `anthropic.claude-sonnet-5` runs in-region in London).

Test from the CLI with the same call the Lambda makes:

```bash
aws bedrock-runtime converse --profile demo-audit --model-id <your model_id> \
  --messages '[{"role":"user","content":[{"text":"Say hello in five words"}]}]' \
  --query 'output.message.content[0].text' --output text
```

If it fails with `Error 002: Access to Bedrock models is not allowed for this account`, the
restriction is on the account, not the code: open an **Account and billing** support case. You can
still build stages 4 and 5; until access is granted, the fallback rule decides.

## Apply

```bash
terraform apply -target=module.network
```

## Verify

- Audit → VPC → **Endpoints**: `bedrock-runtime`, status *Available*, in two subnets.
- VPC → **Route tables**: only the `local` route. There is no `0.0.0.0/0`, so no internet.

## Change it yourself

Count the cost: an interface endpoint costs about $0.01 per hour **per AZ**. Change `subnets` in
`deployments/dev/demo/main.tf` to only one AZ, then `plan`. What gets replaced? Is it worth losing
resilience for a demo? (Change it back afterwards.)

## Check your understanding

1. Without NAT, how does the Lambda reach Bedrock?

   <details><summary>Answer</summary>

   Through the interface VPC endpoint. With private DNS on, the normal Bedrock hostname resolves to the endpoint's private IP addresses inside the VPC, so traffic stays on AWS's network and the code needs no special settings.

   </details>

2. Why have two security groups (`-lambda` and `-endpoints`) and not one?

   <details><summary>Answer</summary>

   Each controls one direction. The Lambda's group only allows HTTPS out; the endpoint's group only accepts HTTPS from the Lambda's group. Referencing a group rather than an IP range means only that Lambda can use the endpoint, even if other things are added to the VPC later.

   </details>

3. When would you choose a NAT gateway instead?

   <details><summary>Answer</summary>

   When the code needs many outside services or the internet itself, such as third-party APIs or package downloads. A NAT gateway costs about £25 a month and opens a route to the whole internet; an endpoint costs pennies per hour and reaches one service.

   </details>
