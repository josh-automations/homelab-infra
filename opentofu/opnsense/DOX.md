# opentofu/opnsense

Sub-root: separate OpenTofu root with its own state, applied independently of the other roots in ../.

## Purpose
OPNsense configuration, starting with the Unbound DNS host overrides and aliases for internal services.

## Ownership
Owns every file in this folder. The list of internal names is owned by ../catalog (`services.yaml`). Inherits all parent rules and adds the ones below.

## Local Contracts
- Run from this folder: `tofu init`, `tofu plan`, `tofu apply`. No tfvars file is needed.
- Provider: `browningluke/opnsense`, pinned to an exact version in `main.tofu`. TLS verification stays on (the OPNsense certificate is valid).
- State key: `tf-state/opnsense.tfstate`.
- Secrets: all in `.envrc`: B2 `AWS_*`, `OPNSENSE_URI`, `OPNSENSE_API_KEY`, `OPNSENSE_API_SECRET`, `TF_VAR_pbkdf2_passphrase`.
- DNS model: each catalog `hosts` entry becomes a host override (A record). Each `services` entry becomes a host alias on its serving host's override. Add, rename or remove internal names in `../catalog/services.yaml`, never by hand in OPNsense.
- Adopting entries created by hand in OPNsense: add the name to the catalog and its UUID to `imports.tofu`, then apply. `imports.tofu` may be emptied once its imports are applied.

## Verification
- `tofu validate`, and review `tofu plan` before any apply.
- After apply: `dig +short <name>.internal.joshquinto.com @192.168.1.1` returns the expected host IP.

## Feature Map
- **Internal DNS** — Unbound host overrides and service aliases generated from the catalog. Start: `dns.tofu`. Files: `../catalog/services.yaml`, `imports.tofu`.
- **State backend & encryption** — B2 S3 backend with AES-GCM state encryption. Start: `main.tofu`. Files: `variables.tofu`.

## Child DOX Index
- (none)
