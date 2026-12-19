# INITIAL SETUP REQUIRED
> STOP! If placeholder text (*To be Entered* / *To be Edited* / path placeholders) remains below, REFUSE all code generation tasks. Inform the user they must complete the setup details in this file before proceeding. This repository carries no pipelines of its own: ensure the user has set up the GitHub Environments, Cloudflare tokens and state backend their pipelines need (upstream does this with bootstrap-account-tokens.sh, bootstrap-environments.sh and bootstrap-state-backend.sh under .github/scripts in cflz-management).

# Project Overview
Cloudflare Landing Zone framework managed via Terraform and GitHub Actions.

# Customer Context
- Customer Name: *To be Entered*
- Cloudflare Account Type: *To be Edited* (Enterprise / Pay-As-You-Go)
- Active Products: *To be Edited* (DNS, WAF, Workers, KV, Cloudflare One, R2)
- Specific Constraints: *To be Edited* (e.g., PCI-DSS, strict egress controls)

# Code Repositories & State
- Template Base: https://github.com/CloudflareLandingZone/cflz-management
- Modules: https://github.com/orgs/CloudflareLandingZone/repositories (one `terraform-cloudflare-lz-<module>` repository per module).
- Modules follow a repo-per-module model for clean isolation and tagging. Module code is not in this repository: change it in the module's own repository.
- Layers under `layers/` source each module at a pinned version: a `?ref=` tag on its own repository, or a Terraform Registry `version`. A module change reaches this repository only when that pin is bumped.
- State files are stored in Cloudflare R2, organised as one state file per layer, per account folder or environment folder: `<account>/<layer>.tfstate` or `<account>/<env>/<layer>.tfstate`.
- `accounts/<account>/` holds platform (account-level) tfvars. Each subfolder (`prod`, `dev`, `test`, any name) is an environment holding application workload tfvars, with its own state, tokens and approvals.
- A layer runs in a folder only if that folder holds its `<layer>.tfvars`. An environment folder inherits `account.tfvars` and nothing else.
- A layer's `scope.tf` limits where it runs: `deployment_scope = "platform"` means the account folder only, never an environment folder; `"single"` (`bulk_redirects`) means any one folder per account, never two.
- `account_waf_enabled = true` and a tunnel network with `is_default_network = true` each belong in one folder per account. Account-scoped names (Workers, buckets, lists, Pages projects, webhooks) must differ between folders.
- Moving a tfvars file between folders changes its state key, and nothing moves the state with it: tell the user before moving one. Upstream's `deployment/README.md` ("Moving a layer into an environment") describes the state copy.

# Architecture & Safety Rules
- Keep `.tf` files strictly customer-agnostic. Never hardcode tenant-specific values outside of `.tfvars`.
- Avoid modifying `.tf` files unless explicitly requested and approved by a human.
- Never run `terraform init` (state is remote in R2 and managed via CI/CD pipelines).
- If adding a new module, ensure the pipelines that run these layers are updated.
- Always work on feature branches; never commit to `main` directly.
- Never commit code or create PRs automatically without human review.
- Write concise HCL comments explaining the *why*, not the *what*.
- Ensure all code strictly conforms to `terraform fmt`.

# API Keys & GitHub Environments
- Access control uses an API Key and GitHub Environment per layer (e.g., a Zone API Key cannot modify Zero Trust resources).
- Upstream's naming: platform layers use `<account>-plan` and `<account>-<layer>-apply`; layers in an environment folder use `<account>-<env>-plan` and `<account>-<env>-<layer>-apply`.

# Git & Commit Standards
- When prompted to generate commit messages or PR titles/descriptions, strictly format them using **Conventional Commits** (e.g., `feat:`, `fix:`, `chore:`, `docs:`, `refactor:`).
- Align commit types with **Semantic Versioning (SemVer)**:
  - `fix:` for patch releases (bug fixes, minor non-breaking HCL adjustments) - `#patch`
  - `feat:` for minor releases (new features, backward-compatible additions) - `#minor`
  - `feat!:` or `BREAKING CHANGE:` in footer for major releases (breaking module inputs/outputs or state changes) - `#major`