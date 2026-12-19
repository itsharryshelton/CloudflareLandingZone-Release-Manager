# Cloudflare Landing Zone - Release Manager

Automated release management and synchronisation tool for the **Cloudflare Landing Zone** platform.

This tool automates the provisioning of private GitHub repositories and clean synchronisation of Terraform code for:
1. **The management repository**: the source repository root minus `modules/` - the plan / apply pipelines under `.github/`, `deployment/`, and the operator documentation.
2. **Every individual Landing Zone module** (each subdirectory in `modules/`), each in its own versioned repository - when the source has a `modules/` directory.

### Where the source comes from

The Cloudflare Landing Zone is no longer one monorepo. Its parts live in the [CloudflareLandingZone organisation](https://github.com/orgs/CloudflareLandingZone/repositories):

| Repository | Holds |
|---|---|
| [`cflz-management`](https://github.com/CloudflareLandingZone/cflz-management) | The template management repository: layers, example accounts split into platform and environment folders, pipelines. The default `-UpstreamRepoUrl`. |
| `terraform-cloudflare-lz-<module>` | One repository per module, published on the [Terraform Registry](https://registry.terraform.io/namespaces/CloudflareLandingZone) and developed there |
| [`terraform-cloudflare-lz-template`](https://github.com/CloudflareLandingZone/terraform-cloudflare-lz-template) | The starting point and authoring guide for a new module |

The former monorepo, [itsharryshelton/CloudflareLandingZone](https://github.com/itsharryshelton/CloudflareLandingZone), is archived as an example.

So the usual job is now to **seed a customer's private management repository** from `cflz-management`. Its layers already source every module from the Registry at a pinned version, so there is nothing else to publish and no source to rewrite:

```powershell
.\Invoke-CloudflareLandingZoneRelease.ps1 `
    -TargetOwner "CustomerOrg" `
    -UseUpstreamSource `
    -OnlyManagement `
    -Visibility "private"
```

GitHub's **Use this template** on `cflz-management` does the same by hand. The module publishing described below applies only to a source that still carries `modules/` - the archived monorepo, or a fork of it - for example to keep private copies of the modules.

---

## Key Features

- Automatically creates private GitHub repositories under any specified GitHub Organisation or User account via the GitHub REST API.
- Upstream Sourcing with `-UseUpstreamSource`, the release is cut from a fresh clone of `https://github.com/CloudflareLandingZone/cflz-management` by default, or any `-UpstreamRepoUrl` (blobless, so the history is there to [carry version keywords](#version-keywords) but file contents are fetched for the checked-out tree only)
- Module repositories are ready for the Terraform Registry: each gets the upstream `LICENSE` and `NOTICE`, a generated `README.md` and a descriptive repository description. See [Publishing to the Terraform Registry](#publishing-to-the-terraform-registry).
- The management repository ships with the upstream pipelines and keeps `deployment/` at the path they expect. From a source that still carries `modules/`, its layers are repointed at the published module repositories, pinned to a tag. See [Management Repository](#management-repository).
- A release cut from a local checkout publishes Git-tracked files only, so untracked local files (agent settings, scratch notes, an operator's `local.auto.tfvars`) never reach a published repository.
- The upstream `.gitignore` denies every `*.tfvars`, then un-ignores `deployment/accounts/*/*.tfvars` (account folders) and `deployment/accounts/*/*/*.tfvars` (their environment folders). The management repository keeps that file as it is. In the flat layout `deployment` becomes the repository root and those negations stop matching, so the policy is restated relative to that root, as `accounts/*/*.tfvars` and `accounts/*/*/*.tfvars`. Without this, the blanket `*.tfvars` deny would stop operators committing any account or environment configuration file in the published repository.
- Where a target repository already exists, its branch tip is fetched and the release is applied as an ordinary fast-forward commit on top of existing history. Nothing is force-pushed unless `-AllowForcePush` is passed explicitly. Deletions at source propagate to the release; unchanged components are reported as `Unchanged` and produce no commit.
- Supports an interactive step-by-step wizard, fully automated CLI / CI parameterised execution, and JSON configuration files.
- Inspect planned repository names, targets, and visibility using the `-WhatIf` / `-DryRun` switch without modifying GitHub.

---

## Discovered Structure

When executed against the Cloudflare Landing Zone source repository, the release manager targets one repository per directory under `modules/`, then the management repository last:

| Component Type | Source Directory              | Default GitHub Repository Name                  |
| :---------------| :------------------------------| :------------------------------------------------|
| **Module**     | `modules/_TEMPLATE`           | `terraform-cloudflare-lz-template`              |
| **Module**     | `modules/account_governance`  | `terraform-cloudflare-lz-account-governance`    |
| **Module**     | `modules/zone_base`           | `terraform-cloudflare-lz-zone-base`             |
| ...            | ...                           | ...                                             |
| **Management** | repository root minus `modules/` | `cflz-management`                            |

Modules are discovered, not listed, so a module added upstream gets a repository on the next release with no change here. `_TEMPLATE` is published too unless it is listed under `-ExcludeModules`.

### Repository Naming

Repository names are built from templates and are always normalised to lowercase kebab-case, so a source directory named `account_governance` publishes as `terraform-cloudflare-lz-account-governance` and `_TEMPLATE` publishes as `terraform-cloudflare-lz-template`.

| Setting               | Default                            | Tokens                 |
| :----------------------| :-----------------------------------| :-----------------------|
| `-Prefix`             | `cflz`                             | n/a                    |
| `-ManagementRepoName` | `{prefix}-management`              | `{prefix}`             |
| `-DeploymentRepoName` | `{prefix}-deployment` (flat layout only) | `{prefix}`       |
| `-ModuleRepoPattern`  | `terraform-cloudflare-lz-{module}` | `{prefix}`, `{module}` |

Change the prefix alone and the management repository follows it:

```powershell
.\Invoke-CloudflareLandingZoneRelease.ps1 -TargetOwner "YourOrgOrUsername" -Prefix "acme" -WhatIf
# management -> acme-management
# modules    -> terraform-cloudflare-lz-waf, terraform-cloudflare-lz-zone-base, ...
```

Or override either template outright:

```powershell
.\Invoke-CloudflareLandingZoneRelease.ps1 `
    -TargetOwner "YourOrgOrUsername" `
    -Prefix "cflz" `
    -ManagementRepoName "{prefix}-landing-zone" `
    -ModuleRepoPattern "{prefix}-tf-{module}" `
    -WhatIf
# management -> cflz-landing-zone
# modules    -> cflz-tf-waf, cflz-tf-zone-base, ...
```

---

## Management Repository

Upstream, the pipelines live at the repository root - `.github/workflows`, `.github/scripts`, `.github/actions/modules-auth`, `.tflint.hcl` - and address the layers as `deployment/layers/*` and the accounts as `deployment/accounts/*`. The management repository therefore keeps the upstream layout and leaves out only `modules/`, which is published as one repository per module instead:

```text
cflz-management/
├── .github/                ci, plan, apply, drift, state-forget, state-unlock, scripts, modules-auth
├── deployment/
│   ├── accounts/           .tfvars - where operators work
│   │   └── <account>/      platform: account.tfvars, gateway, zerotrust, wan, lists ...
│   │       ├── prod/       environment: zones, dns, waf, workers ...
│   │       └── dev/
│   └── layers/             one root module per product, each sourcing its modules at a pinned version
├── docs/
├── .tflint.hcl  .betterleaks.toml  .gitignore
├── AGENTS.md  CLAUDE.md  README.md  CONTRIBUTING.md  VARIABLES_AND_SECRETS.md
└── LICENSE  NOTICE
```

The source's own `.gitignore`, `AGENTS.md` and `CLAUDE.md` are already written for this layout, so they are published as they are.

### Account folders and environments

Since [cflz-management#4](https://github.com/CloudflareLandingZone/cflz-management/pull/4), each account has two levels. The release manager publishes the tree as the source has it and changes nothing in it; this summary is here so the setup steps below make sense. The full reference is "Platform and environments" in the upstream `deployment/README.md`.

| | Platform | Environment |
| :--- | :--- | :--- |
| Folder | `deployment/accounts/<account>/` | `deployment/accounts/<account>/<env>/`, any name (`prod`, `dev`, `test`) |
| Holds | What the account has one of: `account.tfvars`, Gateway, Zero Trust, WAN, shared lists | Workloads: zones, DNS, WAF, Workers and the like |
| State key | `<account>/<layer>.tfstate` | `<account>/<env>/<layer>.tfstate` |
| GitHub Environments | `<account>-plan`, `<account>-<layer>-apply` | `<account>-<env>-plan`, `<account>-<env>-<layer>-apply` |

- A layer runs in a folder only if that folder holds its `<layer>.tfvars`. An environment folder inherits `account.tfvars` and nothing else.
- A layer's `scope.tf` limits where it can run: `"platform"` means the account folder only, `"single"` (`bulk_redirects`) one folder per account.
- State sits in one shared bucket, `TF_BACKEND_BUCKET`, or in a bucket per account folder and environment folder, `<TF_BACKEND_BUCKET_PREFIX>-<account>-<scope>`. Set exactly one of the two. Upstream recommends the prefix for any account with more than one scope, because each scope then has its own R2 keys.
- Moving a `.tfvars` file between folders changes its state key, and the pipeline does not move state. See [Repositories seeded before environment folders](#repositories-seeded-before-environment-folders).

### Module sources are repointed and pinned

This applies to a source that still carries `modules/`; `cflz-management` layers already name Registry modules and are left as they are. In such a source, a layer sources its modules from `../../../modules/<module>` or from a placeholder, `git::https://github.com/Your-Org/cloudflare-platform-modules//<module>`. Neither resolves once the management repository stands on its own, so each active `source` line is rewritten to the module's published repository:

```hcl
# source with modules/
source = "../../../modules/zone_base"
# management repository
source = "git::https://github.com/<owner>/terraform-cloudflare-lz-zone-base.git?ref=v1.0.0"
```

- **Which ref.** With `ModuleSourceRef` at its default, `latest`, each module is pinned to the highest `vX.Y.Z` tag its repository carries. A repository with no tag yet - a module published for the first time in the same run - is pinned to `v1.0.0`, which is the tag its CI publishes on the first green push to `main`. Pass `-ModuleSourceRef v1.2.0` (or any ref) to pin every module to the same ref instead.
- **Ordering.** Module repositories are released before the management repository in every run, so the tag lookup sees them.
- **What is left alone.** Commented lines (upstream carries a commented example above each module block), registry and provider sources, and any third-party Git source. A layer that sources an upstream module directory that does not exist is reported and left unchanged.
- **Taking a module update later.** The management repository is [seeded once](#the-management-repository-is-seeded-once), so its pins are never moved by a re-release. Bump a layer's `?ref=` by hand when you decide to take a module version.
- `-SkipSourceRewrite`, or `"RewriteModuleSources": false`, publishes the upstream sources unchanged.

`tf-matrix.sh` recognises the layer that creates zones by its `zone_base` source. The current `cflz-management` copy matches a `/zone_base` path, and a per-module repository URL or [Registry address](#sourcing-modules-from-the-terraform-registry) containing `lz-zone-base`, so both rewritten forms are recognised with the default `-ModuleRepoPattern`. An older copy, such as the archived monorepo's, matches only `/zone_base"`. Apply ordering is unaffected either way - `zones` still lands in tier 2 - but with an older copy, or a `-ModuleRepoPattern` that drops `lz-`, the guard that stops `zones` declaring itself into tier 3 in a `tier.tf` no longer fires.

### modules-auth is pointed at the module repositories

In a source that still carries `modules/`, `.github/actions/modules-auth` mints a GitHub App token for one repository, `cloudflare-platform-modules`. Its `repository` default is rewritten to the comma-separated list of module repositories the layers actually source (not `_TEMPLATE`), so no workflow call site needs editing. The App must be **installed on each of those repositories**.

### Sourcing modules from the Terraform Registry

Upstream publishes every module publicly on the Terraform Registry under the `CloudflareLandingZone` namespace. `-ModuleSourceStyle registry` points the management repository's layers there instead of at private module repositories:

```hcl
# source with modules/
source = "../../../modules/zone_base"
# management repository, -ModuleSourceStyle registry
source  = "CloudflareLandingZone/lz-zone-base/cloudflare"
version = "1.4.0"
```

```powershell
.\Invoke-CloudflareLandingZoneRelease.ps1 `
    -TargetOwner "your-organisation" `
    -UseUpstreamSource `
    -OnlyManagement `
    -ModuleSourceStyle registry `
    -WhatIf
```

| | `git` (default) | `registry` |
| :--- | :--- | :--- |
| Module repositories to publish | One per module, under your owner | None - pass `-OnlyManagement` |
| `modules-auth` and the modules-reader GitHub App | Required, installed on every module repository | Not needed: the action is given no repository and skips itself |
| Pin | `?ref=vX.Y.Z` | `version = "X.Y.Z"` |
| `latest` resolves against | Your module repositories' tags | The Registry's latest published version |
| Suits | Supply-chain control, air-gapped runners, modules you change yourself | Everyone else |

- **Exact pins.** `latest` writes the exact version the Registry serves, not a range. Terraform's lock file records providers, not modules, so a range would let a new module release reach an account on the next `terraform init` without anyone choosing it. `-ModuleSourceRef v1.2.0` pins every module to `1.2.0`. Any other value is written as a constraint as-is: `-ModuleSourceRef "~> 1.2"` gives `version = "~> 1.2"`.
- **Formatting.** The inserted `version` line is aligned with the attributes around it the way `terraform fmt` aligns them, so the management repository's `fmt` check stays green.
- **Another namespace.** `-ModuleRegistryNamespace` points at another namespace, such as your own if you publish the modules publicly yourself. The names follow `-ModuleRepoPattern`, which must keep the `terraform-<provider>-<name>` form; the run refuses one that does not.
- **modules-auth.** Its `repository` default is set to `''`. The action skips itself when it has no repository, from the upstream version that added that check. With an older upstream the run warns, because every `terraform init` job would still fail at the action.
- **Not on the Registry.** A module the Registry does not serve, or a run that cannot reach it, is pinned to `1.0.0` with a warning.

### After the first release

The management repository's `ci.yml` and `secret-scanning.yml` run on its first push. Plan and apply are manual, and the nightly drift detection skips itself until a state bucket variable is set, so nothing reaches Cloudflare until the repository is configured. Replace the example accounts with the customer's, then follow `VARIABLES_AND_SECRETS.md` and `.github/workflows/README.md` in the published repository. In short, in upstream's order:

1. **Modules-reader GitHub App, only for private module repositories.** From `cflz-management`, or with `-ModuleSourceStyle registry`, the layers source the public Terraform Registry and `modules-auth` skips itself: skip this step. Where the layers were repointed at module repositories this tool published, create the App (*Contents: Read-only*), install it on every one of them, and set `MODULES_APP_ID` and `MODULES_APP_PRIVATE_KEY`. Until then CI fails at `modules-auth`.
2. **Plan environments, by hand:** `<account>-plan` for each account folder and `<account>-<env>-plan` for each environment folder.
3. **Apply environments:** run `.github/scripts/bootstrap-environments.sh`. It creates `<account>-<layer>-apply` or `<account>-<env>-<layer>-apply` for every `<layer>.tfvars` in the tree, and `<account>-tags-apply`. Run it once per scope with `ONLY_SCOPE` to give environments different reviewers.
4. **Cloudflare tokens:** run `.github/scripts/bootstrap-account-tokens.sh` once for the platform set and once per environment with `TOKEN_ENVIRONMENT=<env>`, and set each token as `CLOUDFLARE_API_TOKEN` in its environment. Layer secrets (`TF_VAR_*`) go in the plan environment of the scope the layer runs in.
5. **State backend:** set `TF_BACKEND_ENDPOINT` and `TF_BACKEND_BUCKET_PREFIX`, then run `.github/scripts/bootstrap-state-backend.sh`. It creates a bucket and an R2 key pair per scope and sets the keys as secrets in that scope's environments. Only for an account tree with a single scope, set `TF_BACKEND_BUCKET` and the repository secrets `R2_ACCESS_KEY_ID` and `R2_SECRET_ACCESS_KEY` instead. Never set both bucket variables.
6. Complete the placeholders in `AGENTS.md`.

### The flat layout

`-DeploymentLayout Flat` (or `"DeploymentLayout": "Flat"`) restores the previous behaviour: only `deployment/` is published, as its own repository root, named by `-DeploymentRepoName`. It carries no pipelines - the upstream workflows address `deployment/layers/*` and cannot run against `layers/*` - so it suits operators who bring their own. Its layer sources are repointed in the same way. The account tree keeps its environment folders, so pipelines you bring need to follow the [folder model](#account-folders-and-environments): run a layer only where its `<layer>.tfvars` is, honour each layer's `scope.tf`, and keep state per folder. Upstream's `tf-matrix.sh`, `layer-scope.sh` and `tf-state-bucket.sh` show how.

---

## Module CI and Versioning

Every module repository is published with a CI scaffold from [templates/module](templates/module), adapted from the upstream Landing Zone pipelines:

| File | Purpose |
| :--- | :--- |
| `.github/workflows/ci.yml` | `terraform fmt`, `tflint`, `terraform init` / `validate`, offline `terraform plan`, and the release tag |
| `.github/workflows/secret-scanning.yml` | betterleaks plus the strict Cloudflare token-prefix guard. Called from `ci.yml` so the tag depends on it |
| `.github/scripts/next-version.sh` | Works out the next SemVer tag |
| `.betterleaks.toml` | Scanner rules, matching upstream |
| `.tflint.hcl` | TFLint rules for a module: the `recommended` preset plus documented and typed variables and outputs |

The checks run on every pull request and every push to `main`. When all of them pass on a push to `main`, the commit is tagged.

### Version keywords

The bump is read from **every commit since the last tag**, not only the head commit, so a keyword anywhere in a multi-commit push or a merged pull request counts. The highest keyword wins.

| Commit message contains | `v1.0.0` becomes |
| :--- | :--- |
| `#major` | `v2.0.0` |
| `#minor` | `v1.1.0` |
| `#patch`, or no keyword | `v1.0.1` |

The first release of a repository is always `v1.0.0`. Keywords are case-insensitive and must stand alone, so `#minor-fix` or `#majority` do not match. Only strict `vX.Y.Z` tags are considered, and a commit that is already tagged is not tagged again.

### How a release carries upstream keywords

A release reaches a module repository as one sync commit, so the upstream commits that carry the keywords never do. The tool carries them across instead:

1. Every module release commit ends with an `Upstream-Commit: <sha>` trailer naming the upstream commit it was cut from.
2. The next release reads that trailer from the published repository, lists the upstream commits that touched `modules/<name>` since (`git log <sha>..HEAD -- modules/<name>`, which follows a merged pull request into its branch), and takes the highest keyword in their messages.
3. That keyword goes on the release commit's subject line, `Update Cloudflare Landing Zone component release #major`. The upstream subjects are listed in the body as a changelog, with their own keywords rewritten as `[major]` and so on, so only the subject line counts.

The run prints the bump and the tag the CI is expected to publish for each module, for example `Version: v1.4.2 -> v2.0.0 if this release commits (#major)`.

When the range cannot be read, the release commit carries no keyword, the CI tags a patch, and the run warns. That happens when:

- the repository was published before this trailer existed - the first release after upgrading records it, and later releases work;
- the trailer names a commit the source does not have - a release cut from unpushed local commits, then from upstream. Cut releases from a pushed `main`, or with `-UseUpstreamSource`;
- the source is not a Git work tree.

Uncommitted changes under a module are published, since the release copies working-tree content, but no message describes them; the run warns about those too.

`-ModuleBump patch|minor|major` (or `"ModuleBump"` in a configuration file) overrides the computed bump for every module in the run, in either direction. Combine it with `-Modules` to force one module. A module's first release is `v1.0.0` regardless. A keyword in `UpdateCommitMsg` itself is ignored.

### Offline plan fixtures

A module cannot be planned without input values. The offline plan uses each `examples/<name>/` directory as a fixture: a root module calling `source = "../.."` with representative inputs. `*.tfvars` files in an example are passed as `-var-file` (`terraform.tfvars` is never committable in a module repository). Without examples the module root is planned directly, which only succeeds when every variable has a default; otherwise the job warns and passes rather than failing. A module that declares a `data "cloudflare_*"` source is skipped, because it reads the API at plan time.

### Opting out and overriding

- `-SkipModuleCI`, or `"IncludeModuleCI": false`, publishes modules without the scaffold. Because module repositories are mirrors, this also removes previously published workflows on the next release.
- A module that ships its own file at the same path (for example `modules/waf/.github/workflows/ci.yml` upstream) keeps it; the scaffold copy is skipped and a warning is printed.
- Edits made directly to the workflows in a published module repository are reverted on the next release. Change `templates/module` here instead.

### Repository settings the tag job needs

- The job pushes tags with `GITHUB_TOKEN` and `contents: write`. If the organisation restricts workflow permissions to read-only at the organisation level, the tag push fails until that is relaxed for these repositories.
- A tag ruleset protecting `v*` blocks the push unless GitHub Actions is on its bypass list.

### Licence, README and description

Besides the module itself and the CI scaffold, every module repository receives:

| File | From |
| :--- | :--- |
| `LICENSE`, `NOTICE` | The source root. Apache 2.0 requires both to travel with a redistribution, and a public repository without a licence is all rights reserved. A missing one is warned about |
| `README.md` | Generated. Upstream keeps no README per module on purpose, so one is built from the module's row in the `## The modules` table of `modules/README.md` (its summary and calling layer), the module block of `examples/basic/main.tf` (the usage example, repointed from `../..` to the published module), and `versions.tf` (the requirements table). Inputs and outputs are left to `variables.tf` and `outputs.tf`, which the Registry renders itself |

A module that ships its own `LICENSE`, `NOTICE` or `README.md` keeps it. Like everything else in a module repository, edits made to these files directly are reverted on the next release.

The generated README's usage block depends on where the repository can be reached from:

- **Public, named `terraform-<provider>-<name>`**: the Registry address with a major-version constraint, `source = "<owner>/lz-zone-base/cloudflare"` and `version = "~> 1.0"`. The major comes from the tag this release is expected to get, so the README changes only on a major bump and never triggers a release by itself.
- **Anything else**: `source = "git::https://github.com/<owner>/<repo>.git?ref=vX.Y.Z"`, since a private mirror has no Registry address.

A new module repository is created with the description `<summary>. Terraform module from the Cloudflare Landing Zone. Community project, not affiliated with Cloudflare, Inc.`, which the Registry shows as the module's summary. The description of an existing repository is not changed. A module with no row in `modules/README.md` is published without a summary, with a warning in the plan.

---

## Publishing to the Terraform Registry

The Registry accepts a module repository that is public, named `terraform-<provider>-<name>`, carries a `vX.Y.Z` tag, and has the standard layout (`main.tf`, `variables.tf`, `outputs.tf`, `README.md`, `examples/`). Module repositories released by this tool with the default `-ModuleRepoPattern` meet all of it once they are public and tagged. `terraform-cloudflare-lz-zone-base` under `your-org` becomes `your-org/lz-zone-base/cloudflare`.

1. Release the modules alone, publicly, without the template:

   ```powershell
   .\Invoke-CloudflareLandingZoneRelease.ps1 `
       -TargetOwner "your-org" `
       -UseUpstreamSource `
       -Visibility public `
       -OnlyModules `
       -ExcludeModules "_TEMPLATE" `
       -WhatIf
   ```

   Check the plan, then run it again without `-WhatIf`. **`-OnlyModules` is essential**: without it the same run would publish the management repository with the same visibility, and that repository carries `deployment/accounts/**`. A public run that includes it is refused before anything is created, unless `-AllowPublicDeployment` is passed.

2. Wait for every module repository's CI to pass and tag `v1.0.0`. The Registry will not publish a repository with no tag.
3. Sign in to [registry.terraform.io](https://registry.terraform.io) with GitHub. For an organisation, grant the Terraform Registry OAuth app access to it (GitHub, *Settings* > *Applications* > *Authorized OAuth Apps*), or ask an organisation owner to approve it.
4. For each repository: *Publish* > *Module*, then pick it. The Registry installs a webhook, so every later tag the module CI pushes is published without further action. A module added upstream later needs this step once.

The namespace is the GitHub owner, and consumers write it into every `source`. Moving the repositories to another owner later gives every module a new address, so settle the owner first.

---

## Agent Context Files

Every published repository receives an `AGENTS.md` and a `CLAUDE.md` from [templates/agents](templates/agents), so coding agents working in it start with the right guidance:

| Template | Published to |
| :--- | :--- |
| [templates/agents/management](templates/agents/management) | The management repository, where upstream does not already ship a root `AGENTS.md` (it currently does, and that wins) |
| [templates/agents/deployment](templates/agents/deployment) | A flat-layout deployment repository |
| [templates/agents/module](templates/agents/module) | Every module repository (the same pair for all of them) |

`AGENTS.md` holds the guidance. `CLAUDE.md` contains only `@AGENTS.md`, which Claude Code resolves as an import, so both tools read one source and the two files cannot drift apart. This matches the upstream Landing Zone repository.

How updates reach published repositories follows the [re-run behaviour](#re-run-behaviour) of each component type:

- **Modules** receive the templates on every release. Editing `templates/agents/module` updates every module repository on the next run, and edits made directly to `AGENTS.md` / `CLAUDE.md` in a published module repository are reverted.
- **The management (or flat deployment) repository** receives the templates only when it is first seeded, or re-released with `-ForceDeploymentUpdate`. Operators can then tailor its `AGENTS.md` in place (customer name, active products) without it being overwritten.
- A component that ships its own `AGENTS.md` or `CLAUDE.md` at source keeps it; the template copy is skipped and a warning is printed.
- `-SkipAgentFiles`, or `"IncludeAgentFiles": false`, publishes without them. For modules this also removes previously published agent files on the next release.

These files are instructions that agents act on, and they are pushed to every repository the tool publishes. Review changes to the templates as you would review code. Never put tokens or other secrets in them, and keep the module template customer-agnostic: it reaches every module repository, including any published with `-Visibility public`.

---

## Re-run Behaviour

Re-running against the same GitHub account is safe and idempotent, but the two component types deliberately behave differently.

### Module repositories are strict mirrors

Every run wipes the staging working tree, re-copies from source, and commits the difference. Source content always wins:

| Situation | Result |
| :--- | :--- |
| Source unchanged | No commit. Reported as `Unchanged` |
| Source changed | One commit on top of existing history. Reported as `Completed` |
| File removed at source | Deletion is committed |
| File edited directly in the published repo | **Reverted** to source content |
| File added directly in the published repo | **Deleted** — it does not exist at source |

The last two matter. A published module repository is a mirror, not a working copy. Edits made directly to it are undone on the next release. The overwriting commit is ordinary Git history, so the change is recoverable with `git revert`, but nobody is notified that it happened. Consumers should fork or vendor these repositories rather than editing them in place.

### The management repository is seeded once

`deployment/accounts/**`, account folders and environment folders alike, is exactly where an operator enters real account identifiers and zones after the repository is handed over, and the layers' module pins are theirs to bump. Applying mirror semantics there would revert those edits and delete any account file added that does not exist upstream.

So by default the management repository (or, in the flat layout, the deployment repository) is published **once**. On any subsequent run, if it already exists and carries commits, it is skipped before anything is fetched, staged, or pushed:

```
[WARNING] Management repository has already been seeded. Operator edits under 'accounts/**'
          would be reverted by a re-release, so it is skipped. Use -ForceDeploymentUpdate to override.
management | cflz-management | Skipped
```

A repository that exists but carries no commits — creation succeeded, first push failed — is still treated as unseeded, so a retry completes the initial release.

To deliberately re-release it, overwriting operator changes with the source as it stands - the source's example accounts included, and, from a source with `modules/`, every module re-pinned to its latest tag:

```powershell
.\Invoke-CloudflareLandingZoneRelease.ps1 -TargetOwner "YourOrgOrUsername" -OnlyManagement -ForceManagementUpdate
```

`-OnlyManagement` and `-ForceManagementUpdate` are aliases of `-OnlyDeployment` and `-ForceDeploymentUpdate`; both spellings work for either layout.

Set `"SeedDeploymentOnce": false` in a configuration file to make the management repository behave as a strict mirror like the modules.

### Repositories seeded before environment folders

[cflz-management#4](https://github.com/CloudflareLandingZone/cflz-management/pull/4) moved upstream to [platform and environment folders](#account-folders-and-environments). A management repository seeded before it keeps the flat account layout and the old pipelines, and this tool will not upgrade it:

- Re-running skips it, because it has already been seeded.
- `-ForceManagementUpdate` is not a migration path. It replaces the customer's account tree with upstream's example accounts, deletes the account files upstream does not have, and leaves the customer's existing state with nothing planning it.

Upgrade it in the customer's repository instead, by a reviewed pull request that takes upstream's changes outside `deployment/accounts/` - `.github/`, `deployment/layers/`, `.gitignore` (which now un-ignores environment-folder `.tfvars`) and the docs - and merges the new bullets into the customer's completed `AGENTS.md`. Upstream's own guides cover the rest:

- **Before upgrading**, give every layer that has state a `<layer>.tfvars` in its folder. A layer now runs only where that file exists, and one that stops running leaves its resources unmanaged. See the "Breaking change for existing accounts" note in upstream's `deployment/README.md`.
- An account with no environment folders keeps its state keys, so nothing has to move on upgrade.
- **Moving a layer into an environment** changes its state key. Copy the state by hand from `<account>/<layer>.tfstate` to `<account>/<env>/<layer>.tfstate` before the first plan, and create that environment's plan and apply environments and tokens with `bootstrap-environments.sh` and `bootstrap-account-tokens.sh`. Follow "Moving a layer into an environment" in upstream's `deployment/README.md`.
- Set exactly one of `TF_BACKEND_BUCKET` or `TF_BACKEND_BUCKET_PREFIX`. An existing `TF_BACKEND_BUCKET` keeps working. To move to a bucket per scope, follow "Moving to a state bucket per scope" in upstream's `.github/workflows/README.md`.
- The plan, apply and drift workflows gained an `environment` input, and environment folders use new GitHub Environment names, so saved dispatches and external automation that call them need updating.

Take a backup of every state object first. State holds secrets in plain text, so treat the backup as one.

---

## Prerequisites

1. **PowerShell 7+** (`pwsh`).
2. **Git** (installed and present in `PATH`).
3. **GitHub Personal Access Token (PAT)** with `repo` and `workflow` permissions (or authenticated `gh` CLI). `workflow` is needed because every published repository carries GitHub Actions workflows; without it GitHub rejects the push. Alternatively, keep a `repo`-only token and push over SSH - see [Pushing over SSH](#pushing-over-ssh).

---

## Authentication Methods

The release manager automatically checks for GitHub authentication credentials in the following order:

1. **CLI Parameter:** `-GitHubToken "ghp_..."` or as a `[SecureString]`.
2. **Environment Variables:** `$env:GITHUB_TOKEN` or `$env:GH_TOKEN`.
3. **GitHub CLI (`gh`):** Active session from `gh auth login`.
4. **Interactive Prompt:** If no token is detected, the script securely prompts for token input.

### Pushing over SSH

The token always drives the GitHub API (owner lookup, repository creation). Git fetches and pushes use it too, unless `-GitTransport ssh` is passed, in which case they authenticate with an SSH key:

```powershell
.\Invoke-CloudflareLandingZoneRelease.ps1 `
    -TargetOwner "YourOrgOrUsername" `
    -UseUpstreamSource `
    -GitTransport ssh `
    -SshKeyPath "$HOME\.ssh\id_ed25519_work"
```

An SSH key is not subject to OAuth scopes, so this publishes the workflows in every repository even when the token lacks `workflow` - the usual state of a `gh auth login` token. Only the named key is offered (`IdentitiesOnly`), so an ssh-agent holding a key for another account cannot be used by mistake; ssh runs in batch mode, so the key must have no passphrase or already be loaded in the agent; and github.com must already be in `known_hosts`. Before anything is created, the tool checks which account the key authenticates as, stops if it authenticates as none, and warns if it differs from the token's account. The SSH settings apply only to the Git processes the tool starts.

---

## Targeting a GitHub Organisation

Set `-TargetOwner` to the organisation login. The owner type is resolved before anything is created: an organisation resolves via `GET /orgs/{owner}` and repositories are created with `POST /orgs/{owner}/repos`, whereas a user account uses `POST /user/repos`.

```powershell
.\Invoke-CloudflareLandingZoneRelease.ps1 `
    -TargetOwner "your-organisation" `
    -GitHubToken $env:GITHUB_TOKEN `
    -UseUpstreamSource `
    -Visibility "private"
```

Confirm the resolution line in the output before letting a run proceed:

```
[INFO] Target owner 'your-organisation' resolved as: Organization.
```

If the owner cannot be resolved, the run **fails before creating anything** rather than assuming a user account. Assuming would place every repository under the authenticated account while still reporting success, which is precisely what happens when an organisation enforcing SAML SSO returns 403 to an unauthorised token.

### Token requirements for organisations

| Token type | Requirement |
| :--- | :--- |
| Classic PAT | `repo` and `workflow` scopes. If the organisation enforces SAML SSO, the token must additionally be **authorised for that organisation** in your token settings |
| Fine-grained PAT | Resource owner must be **the organisation**, with *Administration: Read and write* to create repositories, *Contents: Read and write* to push, and *Workflows: Read and write* to publish the module CI |
| `gh` CLI fallback | Often lacks organisation scopes. Run `gh auth refresh -s admin:org` if relying on it |

The account must also hold repository-creation permission in the organisation. Some organisations restrict this to owners.

### Internal visibility

`-Visibility internal` requires an organisation on GitHub Enterprise Cloud. It is sent as an explicit `visibility` field, because sending only `private = true` would quietly create an ordinary private repository instead. Requesting `internal` against a user account is rejected up front rather than silently downgraded.

---

## Usage Examples

### 1. Interactive Wizard Mode
Run without parameters or with `-Interactive` to be guided through credentials, target owner, repository prefix, and confirmation:
```powershell
.\Invoke-CloudflareLandingZoneRelease.ps1 -Interactive
```

### 2. Fully Automated Execution (CI / Headless)
Pass explicit parameters for unattended release pipelines:
```powershell
.\Invoke-CloudflareLandingZoneRelease.ps1 `
    -TargetOwner "YourOrgOrUsername" `
    -GitHubToken $env:GITHUB_TOKEN `
    -Visibility "private"
```

Cut the release from the upstream GitHub source rather than the local working tree:
```powershell
.\Invoke-CloudflareLandingZoneRelease.ps1 `
    -TargetOwner "YourOrgOrUsername" `
    -GitHubToken $env:GITHUB_TOKEN `
    -UseUpstreamSource `
    -UpstreamRef "main"
```

### 3. Dry-Run / Plan Inspection
Inspect every planned repository (one per module, plus the management repository) and its remote URL without making changes or writing to GitHub:
```powershell
.\Invoke-CloudflareLandingZoneRelease.ps1 `
    -TargetOwner "YourOrgOrUsername" `
    -WhatIf
```

### 4. Release Only the Management Repository or Specific Modules
Release only the management repository. Its module pins resolve against the module repositories already published under the owner, so this is also how to seed it after the module CI has tagged every module:
```powershell
.\Invoke-CloudflareLandingZoneRelease.ps1 `
    -TargetOwner "YourOrgOrUsername" `
    -OnlyManagement
```

Release specific modules:
```powershell
.\Invoke-CloudflareLandingZoneRelease.ps1 `
    -TargetOwner "YourOrgOrUsername" `
    -Modules @("waf", "zerotrust", "gateway")
```

Release every module except the scaffold template:
```powershell
.\Invoke-CloudflareLandingZoneRelease.ps1 `
    -TargetOwner "YourOrgOrUsername" `
    -OnlyModules `
    -ExcludeModules "_TEMPLATE"
```

### 5. Using Configuration Files
Load settings from a reusable configuration file:
```powershell
.\Invoke-CloudflareLandingZoneRelease.ps1 -ConfigFile "release-config.example.json"
```

Save current settings to a new configuration file:
```powershell
.\Invoke-CloudflareLandingZoneRelease.ps1 `
    -TargetOwner "YourOrgOrUsername" `
    -SaveConfig "my-release-config.json" `
    -WhatIf
```

---

## Parameter Reference

| Parameter | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `-SourceRoot` | String | `..\CloudflareLandingZone` beside this repository | Path to root CloudflareLandingZone directory. |
| `-UseUpstreamSource` | Switch | `false` | Cuts the release from a fresh clone of the upstream GitHub repository. |
| `-UpstreamRepoUrl` | String | `https://github.com/CloudflareLandingZone/cflz-management.git` | Upstream repository cloned when `-UseUpstreamSource` is set. |
| `-UpstreamRef` | String | `main` | Branch or tag to clone from upstream. |
| `-TargetOwner` | String | (Authenticated User) | GitHub Organisation or Username owning the repositories. |
| `-GitHubToken` | String / SecureString | (Env / CLI / Prompt) | GitHub Personal Access Token with `repo` scope. |
| `-Prefix` | String | `cflz` | Value substituted into the `{prefix}` token of every name template. |
| `-DeploymentLayout` | String | `Management` | `Management` publishes the source root minus `modules/`, pipelines included. `Flat` publishes `deployment/` alone. See [Management Repository](#management-repository). |
| `-ManagementRepoName` | String | `{prefix}-management` | Name template for the management repository. Supports `{prefix}`. |
| `-DeploymentRepoName` | String | `{prefix}-deployment` | Name template for the flat-layout deployment repository. Supports `{prefix}`. |
| `-ModuleRepoPattern` | String | `terraform-cloudflare-lz-{module}` | Name template for module repositories. Supports `{prefix}` and `{module}`. |
| `-Visibility` | String | `private` | Visibility of created repositories (`private`, `public`, `internal`). |
| `-GitTransport` | String | `https` | `https` pushes with the token; `ssh` pushes with an SSH key. See [Pushing over SSH](#pushing-over-ssh). |
| `-SshKeyPath` | String | (ssh config / agent) | Private key for `-GitTransport ssh`. |
| `-Modules` | String[] | All modules | Specific list of module folder names to publish. |
| `-ExcludeModules` | String[] | `@()` | Module folder names to omit from the release. |
| `-OnlyDeployment` / `-OnlyManagement` | Switch | `false` | When set, only processes the management (or flat deployment) repository. |
| `-OnlyModules` | Switch | `false` | When set, only processes modules. |
| `-ModuleSourceRef` | String | `latest` | The ref layer module sources are pinned to. `latest` resolves each module's highest `vX.Y.Z` tag, or `v1.0.0` where it has none yet. |
| `-SkipSourceRewrite` | Switch | `false` | Leaves the layers' upstream module sources unchanged. |
| `-ModuleSourceStyle` | String | `git` | `git` sources modules from the repositories this tool publishes; `registry` from the public Terraform Registry. See [Sourcing modules from the Terraform Registry](#sourcing-modules-from-the-terraform-registry). |
| `-ModuleRegistryNamespace` | String | `CloudflareLandingZone` | Registry namespace for `-ModuleSourceStyle registry`. |
| `-ModuleBump` | String | `Auto` | `Auto` carries the highest `#major` / `#minor` / `#patch` from the upstream commits since each module's previous release. `patch`, `minor` or `major` forces that bump. See [How a release carries upstream keywords](#how-a-release-carries-upstream-keywords). |
| `-ForceDeploymentUpdate` / `-ForceManagementUpdate` | Switch | `false` | Re-releases an already-seeded management (or flat deployment) repository, overwriting operator edits under `accounts/**` with the source's example accounts. Not a migration path: see [Repositories seeded before environment folders](#repositories-seeded-before-environment-folders). |
| `-AllowPublicDeployment` | Switch | `false` | Permits a `-Visibility public` run to include the management (or flat deployment) repository. Without it such a run is refused before anything is created. |
| `-AllowForcePush` | Switch | `false` | Permits overwriting remote history. Without it, a target repository carrying unrelated commits is reported as failed rather than overwritten. |
| `-SkipModuleCI` | Switch | `false` | Publishes module repositories without the CI scaffold. See [Module CI and Versioning](#module-ci-and-versioning). |
| `-SkipAgentFiles` | Switch | `false` | Publishes repositories without `AGENTS.md` / `CLAUDE.md`. See [Agent Context Files](#agent-context-files). |
| `-ConfigFile` | String | `$null` | Path to JSON configuration file. |
| `-SaveConfig` | String | `$null` | Path to export current configuration JSON. |
| `-Interactive` | Switch | `false` | Activates interactive console wizard. |
| `-WhatIf` / `-DryRun` | Switch | `false` | Displays release execution plan without executing changes. |


---

## Security Considerations

Read this before running the tool against a real GitHub account.

- **The token is a credential with write access to your repositories.** A PAT with `repo` scope can create, read and write every repository the account can reach. Supply it via `$env:GITHUB_TOKEN`, an authenticated `gh` CLI session, or the interactive `SecureString` prompt. Do not hard-code it into a script or commit it to a configuration file.
- **The token is never written to disk by this tool.** Staging repositories store only the clean `https://github.com/<owner>/<repo>.git` remote URL. The authenticated URL is passed as a transient command argument to `git fetch` and `git push` only, so it never reaches `.git/config`. Git output is redacted before being logged or included in an error message.
- **`-SaveConfig` never persists secrets.** Only non-sensitive settings are exported.
- **Repositories are created as private by default.** Passing `-Visibility public` publishes the Terraform tree, including the `deployment/accounts/**` variable files that carry Cloudflare account identifiers and domain names, to the open internet. Treat that as a deliberate disclosure decision, not a formatting choice. A public run that includes the management repository is refused unless `-AllowPublicDeployment` is passed; to publish modules alone, use `-OnlyModules`. Visibility is applied only when a repository is created, so an existing repository keeps its visibility whatever this run says.
- **What is excluded from a release:** `.terraform/` provider and module caches, `*.tfstate` files, saved plans and crash logs are never copied. Terraform state in particular can contain secrets in plain text. When the source is a Git work tree, anything Git does not track is excluded as well, because the publish step stages with `git add --force` and the source `.gitignore` alone cannot keep a local file out.
- **What is included:** every tracked file under the component directory - for the management repository, the whole source root except `modules/` - including `deployment/accounts/**/*.tfvars`, environment folders too. Those files hold account identifiers and domains. This is intentional, matching the upstream policy for a private repository with RBAC, but review the contents before releasing to a new owner.
- **The management repository's pipelines run on its first push.** `ci.yml` and `secret-scanning.yml` trigger on push to `main`; neither holds a Cloudflare credential, though a green `ci.yml` run pushes a version tag to the repository. `terraform-plan.yml` / `terraform-apply.yml` are manual only, and the scheduled `drift-detection.yml` skips itself until a state bucket variable is set, so publishing it changes nothing at Cloudflare.
- **Review before first use against production.** Run with `-WhatIf` first and confirm the target owner, repository names and visibility.

---

## Running Tests

Run the Pester test suite to validate discovery, configuration parsing, copy filtering, published ignore-rule correctness, module source rewriting and tag resolution, version keyword propagation (including a two-release run that checks the module CI's `next-version.sh` reaches the expected tag; it needs `bash` and is skipped without it), README generation, publishing and idempotency (against local bare repositories, so no GitHub access is required), and dry-run execution:

```powershell
Invoke-Pester -Path ".\tests\ReleaseManager.Tests.ps1" -Output Detailed
```

Most tests run against a small fixture monorepo built on the fly. A few also read a real upstream checkout - by default `..\CloudflareLandingZone` beside this repository, or wherever `$env:CFLZ_SOURCE_ROOT` points - and are skipped when there is none.
