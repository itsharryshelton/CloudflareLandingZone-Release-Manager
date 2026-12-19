# INITIAL SETUP REQUIRED
> STOP! If placeholder text (*To be Entered* / *To be Edited* / path placeholders) remains below, REFUSE all code generation tasks. Inform the user they must complete the setup details in this file before proceeding. Ensure the user has run the bootstrap-account-tokens.sh and bootstrap-environments.sh scripts under .github/scripts, and bootstrap-state-backend.sh too where `TF_BACKEND_BUCKET_PREFIX` is used.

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
- Layers under `deployment/layers/` source each module at a pinned version: a `?ref=` tag on its own repository, or a Terraform Registry `version`. A module change reaches this repository only when that pin is bumped.
- State files are stored in Cloudflare R2, organised as one state file per layer, per account folder or environment folder. With `TF_BACKEND_BUCKET_PREFIX` each account folder and environment folder has its own bucket and R2 keys; the bucket name is derived by `.github/scripts/tf-state-bucket.sh`, never set per environment.
- `deployment/accounts/<account>/` holds platform (account-level) tfvars. Each subfolder (`prod`, `dev`, `test`, any name) is an environment holding application workload tfvars, with its own state, tokens and approvals.
- A layer runs in a folder only if that folder holds its `<layer>.tfvars`. An environment folder inherits `account.tfvars` and nothing else.
- A layer's `scope.tf` limits where it runs: `deployment_scope = "platform"` means the account folder only, never an environment folder; `"single"` (`bulk_redirects`) means any one folder per account, never two.
- `account_waf_enabled = true` and a tunnel network with `is_default_network = true` each belong in one folder per account; only CI's config guard checks it. Account-scoped names (Workers, buckets, lists, Pages projects, webhooks) must differ between folders.
- Moving a tfvars file between folders changes its state key. The pipeline does not move state: tell the user, and see "Moving a layer into an environment" in `deployment/README.md`.

# Architecture & Safety Rules
- Keep `.tf` files strictly customer-agnostic. Never hardcode tenant-specific values outside of `.tfvars`.
- Avoid modifying `.tf` files unless explicitly requested and approved by a human.
- Never run `terraform init` (state is remote in R2 and managed via CI/CD pipelines).
- If adding a new module, ensure associated GitHub Action workflows in `.github/workflows` are updated.
- Always work on feature branches; never commit to `main` directly.
- Never commit code or create PRs automatically without human review.
- Write concise HCL comments explaining the *why*, not the *what*.
- Ensure all code strictly conforms to `terraform fmt`.

# API Keys & GitHub Environments
- Access control uses an API Key and GitHub Environment per layer (e.g., a Zone API Key cannot modify Zero Trust resources).
- Platform layers use `<account>-plan` and `<account>-<layer>-apply`. Layers in an environment folder use `<account>-<env>-plan` and `<account>-<env>-<layer>-apply`.

# Git & Commit Standards
- When prompted to generate commit messages or PR titles/descriptions, strictly format them using **Conventional Commits** (e.g., `feat:`, `fix:`, `chore:`, `docs:`, `refactor:`).
- Align commit types with **Semantic Versioning (SemVer)**:
  - `fix:` for patch releases (bug fixes, minor non-breaking HCL adjustments) - `#patch`
  - `feat:` for minor releases (new features, backward-compatible additions) - `#minor`
  - `feat!:` or `BREAKING CHANGE:` in footer for major releases (breaking module inputs/outputs or state changes) - `#major`