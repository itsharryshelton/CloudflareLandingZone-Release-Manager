<#
.SYNOPSIS
    Automated Release Manager for Cloudflare Landing Zones.
.DESCRIPTION
    Provisions private GitHub repositories and synchronises source data as-is
    for the Cloudflare Landing Zone management repository and all individual modules.

    By default the orchestration repository is a management repository: the upstream
    repository root minus 'modules/', so the plan / apply pipelines under '.github/' ship
    with it and still find 'deployment/layers/*' at the path they expect. Its layers are
    repointed at the per-module repositories published in the same run, pinned to a tag.
.PARAMETER SourceRoot
    Path to the source repository: a management repository such as cflz-management
    ('deployment' and '.github'), or a monorepo that also carries 'modules'.
.PARAMETER DeploymentLayout
    'Management' (default) publishes the source root minus 'modules/' as '{prefix}-management'.
    'Flat' publishes only the 'deployment/' directory, as its own repository root, under
    -DeploymentRepoName. The flat layout carries no pipelines.
.PARAMETER ManagementRepoName
    Name template for the management repository. Supports the '{prefix}' token.
    Default: '{prefix}-management', which resolves to 'cflz-management'.
.PARAMETER UseUpstreamSource
    Cuts the release from a fresh shallow clone of the upstream GitHub repository rather than
    from the local working tree, guaranteeing the published content matches what is on GitHub.
.PARAMETER UpstreamRepoUrl
    Upstream repository to clone when -UseUpstreamSource is specified.
    Default: 'https://github.com/CloudflareLandingZone/cflz-management.git', the template
    management repository. Point it at a monorepo with 'modules/' to publish module
    repositories as well.
.PARAMETER UpstreamRef
    Branch or tag to clone from the upstream repository. Default: 'main'.
.PARAMETER TargetOwner
    Target GitHub Organisation or User account name where repositories will be created.
.PARAMETER GitHubToken
    GitHub Personal Access Token (PAT) with 'repo' scope. If not supplied, checks
    environment variables (GITHUB_TOKEN, GH_TOKEN), local 'gh' CLI, or prompts interactively.
.PARAMETER Prefix
    Short organisation prefix substituted into the '{prefix}' token of a repository name
    template. Default: 'cflz'.
.PARAMETER DeploymentRepoName
    Name template for the flat deployment repository, used when -DeploymentLayout is 'Flat'.
    Supports the '{prefix}' token. Default: '{prefix}-deployment', which resolves to 'cflz-deployment'.
.PARAMETER ModuleRepoPattern
    Name template for per-module repositories. Supports the '{prefix}' and '{module}' tokens.
    Default: 'terraform-cloudflare-lz-{module}'.
    All resolved names are normalised to lowercase kebab-case, so a module directory named
    'account_governance' publishes as 'terraform-cloudflare-lz-account-governance'.
.PARAMETER Visibility
    Repository visibility ('private', 'public', 'internal'). Default: 'private'.
.PARAMETER GitTransport
    How Git fetches from and pushes to the target repositories. 'https' (default) authenticates
    with the token. 'ssh' authenticates with an SSH key; GitHub API calls still use the token.
    An SSH key is not subject to OAuth scopes, so it can publish workflows where the token
    lacks the 'workflow' scope.
.PARAMETER SshKeyPath
    Private key used when -GitTransport is 'ssh'. Only this key is offered (IdentitiesOnly), and
    it must not need a passphrase unless it is loaded in ssh-agent. When omitted, ssh's own
    configuration and agent decide.
.PARAMETER Modules
    Optional list of specific module names to release. If omitted, all discovered modules are released.
.PARAMETER ExcludeModules
    Optional list of module names to omit from the release.
.PARAMETER OnlyDeployment
    If specified, only creates and synchronises the orchestration repository (management or
    flat deployment, per -DeploymentLayout). Alias: -OnlyManagement.
.PARAMETER OnlyModules
    If specified, only creates and synchronises the module repositories.
.PARAMETER ModuleSourceRef
    The ref every repointed module source is pinned to. 'latest' (default) pins each module to
    the highest vX.Y.Z tag its published repository carries, or 'v1.0.0' - the first tag the
    module CI publishes - where it has none yet. Any other value is used as-is for every module.
.PARAMETER ModuleSourceStyle
    How the orchestration repository's layers source their modules. 'git' (default) points
    each at the module repository this tool publishes, with '?ref=<tag>', read through the
    modules-auth GitHub App. 'registry' points each at the public Terraform Registry,
    '<namespace>/lz-<module>/cloudflare' with an exact 'version', and empties modules-auth:
    no module repositories need publishing and no App is needed. -ModuleSourceRef applies
    to either: 'latest' pins the latest release, a tag such as 'v1.2.0' pins that version,
    and in registry style any other value is written as a version constraint.
.PARAMETER ModuleRegistryNamespace
    Terraform Registry namespace the registry source style points at. Default
    'CloudflareLandingZone', where upstream publishes the modules.
.PARAMETER ModuleBump
    The version bump each module release commit asks the module CI for. 'Auto' (default) reads
    the upstream commits that touched the module since its previous release - recorded in an
    'Upstream-Commit:' trailer on that release commit - and carries the highest '#major',
    '#minor' or '#patch' they contain. 'patch', 'minor' or 'major' forces that bump for every
    module in the run; combine with -Modules to force one. A module's first release is always
    v1.0.0, whatever this says.
.PARAMETER SkipSourceRewrite
    Publishes the orchestration repository with the layers' upstream module sources unchanged.
    They point at '../../../modules/<module>' or a 'cloudflare-platform-modules' placeholder,
    neither of which resolves downstream, so the operator must repoint them by hand.
.PARAMETER ForceDeploymentUpdate
    Re-releases the orchestration repository even though it has already been seeded.
    Alias: -ForceManagementUpdate.
    By default an existing orchestration repository is skipped, because a release wipes and
    re-copies the working tree, which would revert operator edits under 'accounts/**' (account
    folders and their environment folders) and delete any account file added there that does
    not exist upstream. A forced update replaces the tree with upstream's example accounts and
    their prod / dev / test folders. On a repository seeded before upstream split accounts into
    environment folders, that brings in the new layout too: workload tfvars sit under an
    environment folder, whose state key (<account>/<env>/<layer>.tfstate) differs from the
    account folder's. Module repositories are unaffected: they carry no per-tenant content and
    are always re-synchronised.
.PARAMETER AllowForcePush
    Permits overwriting remote history when a target repository already carries unrelated commits.
    Without this switch such a repository is reported as failed rather than being overwritten.
.PARAMETER AllowPublicDeployment
    Permits a public run to include the management (or flat deployment) repository. Without it
    such a run stops before anything is created, because that repository carries
    'deployment/accounts/**' - account identifiers and domains. Publishing modules to the
    Terraform Registry needs -OnlyModules, not this.
.PARAMETER SkipModuleCI
    Publishes module repositories without the CI scaffold under 'templates/module' (fmt, validate,
    offline plan, secret scan and SemVer tagging). Because module repositories are strict mirrors,
    this also removes previously published workflows on the next release.
.PARAMETER SkipAgentFiles
    Publishes repositories without the AGENTS.md / CLAUDE.md agent context files under
    'templates/agents'. The management repository receives 'templates/agents/management', a flat
    deployment repository 'templates/agents/deployment', and every module repository
    'templates/agents/module'. A file the source already ships wins over the template.
.PARAMETER ConfigFile
    Path to a JSON configuration file to load settings from.
.PARAMETER SaveConfig
    Path to save the current configuration for reproducible future runs.
.PARAMETER Interactive
    Enables interactive wizard mode for parameter prompting.
.PARAMETER WhatIf
    Displays planned repository creations and synchronisations without executing changes.
.PARAMETER DryRun
    Alias for WhatIf.
.EXAMPLE
    # Interactive wizard mode:
    .\Invoke-CloudflareLandingZoneRelease.ps1 -Interactive

.EXAMPLE
    # Automated execution against the upstream GitHub source:
    .\Invoke-CloudflareLandingZoneRelease.ps1 `
        -TargetOwner "my-organisation" `
        -GitHubToken $token `
        -UseUpstreamSource `
        -Visibility "private"

.EXAMPLE
    # Inspect planned repository creation without making changes:
    .\Invoke-CloudflareLandingZoneRelease.ps1 -TargetOwner "my-organisation" -WhatIf
#>

[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter(Mandatory = $false)]
    [string]$SourceRoot,

    [Parameter(Mandatory = $false)]
    [switch]$UseUpstreamSource,

    [Parameter(Mandatory = $false)]
    [string]$UpstreamRepoUrl,

    [Parameter(Mandatory = $false)]
    [string]$UpstreamRef,

    [Parameter(Mandatory = $false)]
    [string]$TargetOwner,

    [Parameter(Mandatory = $false)]
    [object]$GitHubToken,

    [Parameter(Mandatory = $false)]
    [string]$Prefix,

    [Parameter(Mandatory = $false)]
    [ValidateSet("Management", "Flat")]
    [string]$DeploymentLayout,

    [Parameter(Mandatory = $false)]
    [string]$ManagementRepoName,

    [Parameter(Mandatory = $false)]
    [string]$DeploymentRepoName,

    [Parameter(Mandatory = $false)]
    [string]$ModuleRepoPattern,

    [Parameter(Mandatory = $false)]
    [ValidateSet("private", "public", "internal")]
    [string]$Visibility,

    [Parameter(Mandatory = $false)]
    [ValidateSet("https", "ssh")]
    [string]$GitTransport,

    [Parameter(Mandatory = $false)]
    [string]$SshKeyPath,

    [Parameter(Mandatory = $false)]
    [string[]]$Modules = @(),

    [Parameter(Mandatory = $false)]
    [string[]]$ExcludeModules = @(),

    [Parameter(Mandatory = $false)]
    [Alias("OnlyManagement")]
    [switch]$OnlyDeployment,

    [Parameter(Mandatory = $false)]
    [switch]$OnlyModules,

    [Parameter(Mandatory = $false)]
    [string]$ModuleSourceRef,

    [Parameter(Mandatory = $false)]
    [ValidateSet("git", "registry")]
    [string]$ModuleSourceStyle,

    [Parameter(Mandatory = $false)]
    [string]$ModuleRegistryNamespace,

    [Parameter(Mandatory = $false)]
    [ValidateSet("Auto", "patch", "minor", "major")]
    [string]$ModuleBump,

    [Parameter(Mandatory = $false)]
    [switch]$SkipSourceRewrite,

    [Parameter(Mandatory = $false)]
    [Alias("ForceManagementUpdate")]
    [switch]$ForceDeploymentUpdate,

    [Parameter(Mandatory = $false)]
    [switch]$AllowForcePush,

    [Parameter(Mandatory = $false)]
    [switch]$AllowPublicDeployment,

    [Parameter(Mandatory = $false)]
    [switch]$SkipModuleCI,

    [Parameter(Mandatory = $false)]
    [switch]$SkipAgentFiles,

    [Parameter(Mandatory = $false)]
    [string]$ConfigFile,

    [Parameter(Mandatory = $false)]
    [string]$SaveConfig,

    [Parameter(Mandatory = $false)]
    [switch]$Interactive,

    [Parameter(Mandatory = $false)]
    [switch]$DryRun,

    [Parameter(Mandatory = $false)]
    [bool]$CleanStaging = $true
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# Import internal modules
$moduleDir = Join-Path -Path $PSScriptRoot -ChildPath "src"
Import-Module (Join-Path -Path $moduleDir -ChildPath "UiHelper.psm1") -Force
Import-Module (Join-Path -Path $moduleDir -ChildPath "ConfigManager.psm1") -Force
Import-Module (Join-Path -Path $moduleDir -ChildPath "GitHubApi.psm1") -Force
Import-Module (Join-Path -Path $moduleDir -ChildPath "RepoPublisher.psm1") -Force
Import-Module (Join-Path -Path $moduleDir -ChildPath "SourceRewriter.psm1") -Force
Import-Module (Join-Path -Path $moduleDir -ChildPath "ReleaseVersioning.psm1") -Force
Import-Module (Join-Path -Path $moduleDir -ChildPath "ModuleDocs.psm1") -Force

Write-ReleaseHeader -Title "Cloudflare Landing Zone - Release Manager" -Subtitle "Automated Private Repository Provisioning and Synchronisation"

# 1. Resolve and Load Configuration
$config = Get-ReleaseDefaultConfig

if (-not [string]::IsNullOrWhiteSpace($ConfigFile)) {
    Write-ReleaseInfo "Loading configuration from file: $ConfigFile"
    $fileConfig = Import-ReleaseConfigFile -Path $ConfigFile
    $merged = Merge-ReleaseConfig -BaseConfig $config -Overrides $fileConfig
    $config = $merged.Config
}

# Override config with explicit parameters if provided
if (-not [string]::IsNullOrWhiteSpace($SourceRoot)) { $config.SourceRoot = $SourceRoot }
if (-not [string]::IsNullOrWhiteSpace($TargetOwner)) { $config.TargetOwner = $TargetOwner }
if (-not [string]::IsNullOrWhiteSpace($Prefix)) { $config.Prefix = $Prefix }
if (-not [string]::IsNullOrWhiteSpace($DeploymentLayout)) { $config.DeploymentLayout = $DeploymentLayout }
if (-not [string]::IsNullOrWhiteSpace($ManagementRepoName)) { $config.ManagementRepoName = $ManagementRepoName }
if (-not [string]::IsNullOrWhiteSpace($DeploymentRepoName)) { $config.DeploymentRepoName = $DeploymentRepoName }
if (-not [string]::IsNullOrWhiteSpace($ModuleSourceRef)) { $config.ModuleSourceRef = $ModuleSourceRef }
if ($SkipSourceRewrite.IsPresent) { $config.RewriteModuleSources = $false }
if (-not [string]::IsNullOrWhiteSpace($ModuleRepoPattern)) { $config.ModuleRepoPattern = $ModuleRepoPattern }
if (-not [string]::IsNullOrWhiteSpace($Visibility)) { $config.Visibility = $Visibility }
if (-not [string]::IsNullOrWhiteSpace($GitTransport)) { $config.GitTransport = $GitTransport }
if (-not [string]::IsNullOrWhiteSpace($SshKeyPath)) { $config.SshKeyPath = $SshKeyPath }
if (-not [string]::IsNullOrWhiteSpace($UpstreamRepoUrl)) { $config.UpstreamRepoUrl = $UpstreamRepoUrl }
if (-not [string]::IsNullOrWhiteSpace($UpstreamRef)) { $config.UpstreamRef = $UpstreamRef }
if ($UseUpstreamSource.IsPresent) { $config.UseUpstreamSource = $true }
if ($SkipModuleCI.IsPresent) { $config.IncludeModuleCI = $false }
if ($SkipAgentFiles.IsPresent) { $config.IncludeAgentFiles = $false }
if ($Modules.Count -gt 0) { $config.IncludeModules = $Modules }
if ($ExcludeModules.Count -gt 0) { $config.ExcludeModules = $ExcludeModules }
if (-not [string]::IsNullOrWhiteSpace($ModuleBump)) { $config.ModuleBump = $ModuleBump }
if (-not [string]::IsNullOrWhiteSpace($ModuleSourceStyle)) { $config.ModuleSourceStyle = $ModuleSourceStyle }
if (-not [string]::IsNullOrWhiteSpace($ModuleRegistryNamespace)) { $config.ModuleRegistryNamespace = $ModuleRegistryNamespace }

# A configuration file bypasses the parameters' ValidateSet, so these are checked here.
if ($config.ModuleSourceStyle -notin @("git", "registry")) {
    throw [System.ArgumentException]::new("ModuleSourceStyle must be 'git' or 'registry', not '$($config.ModuleSourceStyle)'.")
}
if ($config.ModuleSourceStyle -eq "registry") {
    if ([string]::IsNullOrWhiteSpace($config.ModuleRegistryNamespace)) {
        throw [System.ArgumentException]::new("ModuleRegistryNamespace must be set when ModuleSourceStyle is 'registry'.")
    }
    if ($null -eq (Get-RegistryModuleAddress -Owner $config.ModuleRegistryNamespace -RepoName (Expand-RepoNameTemplate -Template $config.ModuleRepoPattern -Prefix $config.Prefix -ModuleName "zone_base"))) {
        throw [System.ArgumentException]::new("ModuleRepoPattern '$($config.ModuleRepoPattern)' does not produce 'terraform-<provider>-<name>' names, so the registry source style has no addresses to point at.")
    }
}
if ($config.ModuleBump -notin @("Auto", "patch", "minor", "major")) {
    throw [System.ArgumentException]::new("ModuleBump must be 'Auto', 'patch', 'minor' or 'major', not '$($config.ModuleBump)'.")
}

if ($config.DeploymentLayout -notin @("Management", "Flat")) {
    throw [System.ArgumentException]::new("DeploymentLayout must be 'Management' or 'Flat', not '$($config.DeploymentLayout)'.")
}
$orchestrationType = if ($config.DeploymentLayout -eq "Management") { "Management" } else { "Deployment" }

if ($config.GitTransport -notin @("https", "ssh")) {
    throw [System.ArgumentException]::new("GitTransport must be 'https' or 'ssh', not '$($config.GitTransport)'.")
}
if ($config.GitTransport -eq "ssh" -and -not [string]::IsNullOrWhiteSpace($config.SshKeyPath) -and -not (Test-Path -Path $config.SshKeyPath -PathType Leaf)) {
    throw [System.IO.FileNotFoundException]::new("SSH key not found at '$($config.SshKeyPath)'.")
}
# Applied to the Git processes this tool starts only; the caller's environment is untouched.
if ($config.GitTransport -eq "ssh") {
    Set-GitSshCommand -KeyPath $config.SshKeyPath
}
else {
    Set-GitSshCommand -Clear
}

$isDryRun = $DryRun.IsPresent -or $WhatIfPreference
$stagingRoot = $config.StagingDirectory

# Checked up front: discovering a missing scaffold mid-run would leave some module
# repositories published with CI and some without.
$moduleScaffoldDir = Join-Path -Path $PSScriptRoot -ChildPath "templates\module"
if ($config.IncludeModuleCI -and -not (Test-Path -Path $moduleScaffoldDir)) {
    throw [System.IO.DirectoryNotFoundException]::new("Module CI scaffold not found at '$moduleScaffoldDir'. Restore it, or pass -SkipModuleCI.")
}

# The orchestration repository and the module repositories need different agent guidance,
# so each component type has its own template set.
$agentTemplatesRoot = Join-Path -Path $PSScriptRoot -ChildPath "templates\agents"
$agentTemplateDirs = @{
    Management = Join-Path -Path $agentTemplatesRoot -ChildPath "management"
    Deployment = Join-Path -Path $agentTemplatesRoot -ChildPath "deployment"
    Module     = Join-Path -Path $agentTemplatesRoot -ChildPath "module"
}
if ($config.IncludeAgentFiles) {
    foreach ($dir in @($agentTemplateDirs[$orchestrationType], $agentTemplateDirs["Module"])) {
        if (-not (Test-Path -Path $dir)) {
            throw [System.IO.DirectoryNotFoundException]::new("Agent file templates not found at '$dir'. Restore them, or pass -SkipAgentFiles.")
        }
    }
}

# 2. Resolve GitHub Credentials
$token = Resolve-GitHubToken -ExplicitToken $GitHubToken

if ([string]::IsNullOrWhiteSpace($token) -and ($Interactive.IsPresent -or (-not $isDryRun -and [string]::IsNullOrWhiteSpace($config.TargetOwner)))) {
    Write-SectionHeader -Title "GitHub Authentication Required"
    Write-ReleaseInfo "A GitHub Personal Access Token (PAT) with 'repo' and 'workflow' scopes is required to create private repositories and publish module CI."
    $rawToken = Request-UserText -Prompt "Enter GitHub Personal Access Token" -AsSecureString
    $token = Resolve-GitHubToken -ExplicitToken $rawToken
}

$currentUser = $null
if (-not [string]::IsNullOrWhiteSpace($token)) {
    try {
        $currentUser = Get-GitHubCurrentUser -Token $token
        Write-ReleaseSuccess "Authenticated with GitHub as user '$($currentUser.Login)' ($($currentUser.Name))."
        if ([string]::IsNullOrWhiteSpace($config.TargetOwner)) {
            $config.TargetOwner = $currentUser.Login
        }
    }
    catch {
        Write-ReleaseWarning "Unable to authenticate with GitHub using resolved token: $($_.Exception.Message)"
    }
}

# 3. Resolve the Release Source
$upstreamInfo = $null
if ($config.UseUpstreamSource) {
    Write-SectionHeader -Title "Upstream Source Synchronisation"
    $upstreamWorkspace = Join-Path -Path $stagingRoot -ChildPath "_upstream"
    Write-ReleaseInfo "Cloning upstream source '$($config.UpstreamRepoUrl)' at ref '$($config.UpstreamRef)'..."

    if ($isDryRun) {
        Write-ReleaseInfo "Dry run: the upstream clone is skipped and the local source tree is inspected instead."
    }
    else {
        $upstreamAuthUrl = ""
        if (-not [string]::IsNullOrWhiteSpace($token) -and $config.UpstreamRepoUrl -match "^https://github\.com/") {
            $upstreamAuthUrl = $config.UpstreamRepoUrl -replace "^https://", "https://x-access-token:$token@"
        }

        $upstreamInfo = Sync-UpstreamSource `
            -RepositoryUrl $config.UpstreamRepoUrl `
            -DestinationPath $upstreamWorkspace `
            -Ref $config.UpstreamRef `
            -AuthenticatedUrl $upstreamAuthUrl

        $config.SourceRoot = $upstreamInfo.Path
        Write-ReleaseSuccess "Upstream source cloned at commit $($upstreamInfo.CommitSha.Substring(0, [Math]::Min(8, $upstreamInfo.CommitSha.Length))) - $($upstreamInfo.CommitSubject)"
    }
}

# 4. Discover Source Structure
Write-ReleaseInfo "Analysing source repository structure at '$($config.SourceRoot)'..."
try {
    $discovery = Get-SourceDiscovery -SourceRoot $config.SourceRoot
}
catch {
    Write-ReleaseError "Source directory discovery failed: $($_.Exception.Message)"
    throw
}

if (-not $discovery.HasDeployment -and -not $OnlyModules) {
    Write-ReleaseWarning "Deployment folder was not detected at '$($config.SourceRoot)\deployment'."
}

if ($orchestrationType -eq "Management" -and $discovery.HasDeployment -and -not $discovery.HasPipelines -and -not $OnlyModules) {
    Write-ReleaseWarning "No '.github\workflows' under '$($config.SourceRoot)'. The management repository will be published without plan / apply pipelines."
}

Write-ReleaseSuccess "Discovered $(@($discovery.Modules).Count) modules and deployment framework."

# The module table in modules/README.md supplies each module repository's description and
# the summary line of its generated README.
$moduleCatalogue = @{}
if ($discovery.ModulesDirectory) {
    $moduleCatalogue = Get-ModuleCatalogue -ReadmePath (Join-Path -Path $discovery.ModulesDirectory -ChildPath "README.md")
}

# Prompt interactively for missing core fields if Interactive switch is active
if ($Interactive.IsPresent) {
    Write-SectionHeader -Title "Interactive Configuration Wizard"
    $config.TargetOwner = Request-UserText -Prompt "Target GitHub Owner (Organisation or Username)" -DefaultValue $config.TargetOwner
    $config.Prefix = Request-UserText -Prompt "Repository name prefix" -DefaultValue $config.Prefix
    $config.DeploymentLayout = Request-UserChoice -Prompt "Orchestration repository layout (Management = root with pipelines; Flat = deployment/ only)" -Options @("Management", "Flat") -DefaultIndex $(if ($config.DeploymentLayout -eq "Flat") { 1 } else { 0 })
    $orchestrationType = if ($config.DeploymentLayout -eq "Management") { "Management" } else { "Deployment" }
    if ($orchestrationType -eq "Management") {
        $config.ManagementRepoName = Request-UserText -Prompt "Management repository name template (tokens: {prefix})" -DefaultValue $config.ManagementRepoName
    }
    else {
        $config.DeploymentRepoName = Request-UserText -Prompt "Deployment repository name template (tokens: {prefix})" -DefaultValue $config.DeploymentRepoName
    }
    $config.ModuleRepoPattern = Request-UserText -Prompt "Module repository name template (tokens: {prefix}, {module})" -DefaultValue $config.ModuleRepoPattern
    $config.Visibility = Request-UserChoice -Prompt "Repository Visibility" -Options @("private", "public", "internal") -DefaultIndex 0

    $orchestrationTemplate = if ($orchestrationType -eq "Management") { $config.ManagementRepoName } else { $config.DeploymentRepoName }
    Write-ReleaseInfo "$orchestrationType repository resolves to: $(Expand-RepoNameTemplate -Template $orchestrationTemplate -Prefix $config.Prefix)"
    Write-ReleaseInfo "Module repositories resolve to, for example: $(Expand-RepoNameTemplate -Template $config.ModuleRepoPattern -Prefix $config.Prefix -ModuleName 'zone_base')"
}

if ([string]::IsNullOrWhiteSpace($config.TargetOwner)) {
    throw [System.ArgumentException]::new("Target GitHub Owner must be specified via -TargetOwner or interactive prompt.")
}

# Determine Target Owner Type (Organisation vs User)
$ownerDetails = $null
$ownerResolutionError = $null
if (-not [string]::IsNullOrWhiteSpace($token)) {
    try {
        $ownerDetails = Get-GitHubOwnerType -Token $token -Owner $config.TargetOwner
        if ($ownerDetails.Found) {
            Write-ReleaseInfo "Target owner '$($config.TargetOwner)' resolved as: $($ownerDetails.Type)."
        }
        else {
            $ownerResolutionError = "The owner does not exist, or is not visible to the supplied token."
            Write-ReleaseWarning "Target owner '$($config.TargetOwner)' was not found or is inaccessible with current token."
        }
    }
    catch {
        $ownerResolutionError = $_.Exception.Message
        Write-ReleaseWarning "Could not verify owner type: $($_.Exception.Message)"
    }
}

# 5. Build Release Execution Plan
Write-SectionHeader -Title "Release Execution Plan"

$releasePlan = @()

# Module repositories first. The orchestration repository pins each layer's module source
# to the latest tag of that module's repository, so it is released last, once every module
# repository in this run exists.
if (-not $OnlyDeployment.IsPresent) {
    $selectedModules = @($discovery.Modules)
    if (@($config.IncludeModules).Count -gt 0 -and @($config.IncludeModules)[0] -ne "All") {
        $selectedModules = @($selectedModules | Where-Object { $_.ModuleName -in $config.IncludeModules })
    }
    if (@($config.ExcludeModules).Count -gt 0) {
        $selectedModules = @($selectedModules | Where-Object { $_.ModuleName -notin $config.ExcludeModules })
    }

    foreach ($mod in $selectedModules) {
        $repoName = Expand-RepoNameTemplate -Template $config.ModuleRepoPattern -Prefix $config.Prefix -ModuleName $mod.ModuleName
        $releasePlan += [PSCustomObject]@{
            ComponentType = "Module"
            ComponentName = $mod.ModuleName
            SourcePath    = $mod.SourcePath
            RepoName      = $repoName
            TargetOwner   = $config.TargetOwner
            RemoteUrl     = "https://github.com/$($config.TargetOwner)/$repoName.git"
            Visibility    = $config.Visibility
        }
    }
}

# Add the orchestration repository if selected: the management repository (the source root
# minus 'modules/') or, in the flat layout, the 'deployment/' directory on its own.
if (-not $OnlyModules.IsPresent -and $discovery.HasDeployment) {
    $orchestrationTemplate = if ($orchestrationType -eq "Management") { $config.ManagementRepoName } else { $config.DeploymentRepoName }
    $repoName = Expand-RepoNameTemplate -Template $orchestrationTemplate -Prefix $config.Prefix
    $releasePlan += [PSCustomObject]@{
        ComponentType = $orchestrationType
        ComponentName = $orchestrationType.ToLowerInvariant()
        SourcePath    = if ($orchestrationType -eq "Management") { $discovery.SourceRoot } else { $discovery.DeploymentDirectory }
        RepoName      = $repoName
        TargetOwner   = $config.TargetOwner
        RemoteUrl     = "https://github.com/$($config.TargetOwner)/$repoName.git"
        Visibility    = $config.Visibility
    }
}

# Display plan table
Write-Host ("{0,-12} | {1,-26} | {2,-52} | {3,-10}" -f "Type", "Component", "Repository Name", "Visibility") -ForegroundColor Cyan
Write-Host ("-" * 108) -ForegroundColor DarkGray
foreach ($item in $releasePlan) {
    Write-Host ("{0,-12} | {1,-26} | {2,-52} | {3,-10}" -f $item.ComponentType, $item.ComponentName, $item.RepoName, $item.Visibility)
}
Write-Host ("-" * 108) -ForegroundColor DarkGray
Write-ReleaseInfo "Source: $($config.SourceRoot)"
Write-ReleaseInfo "Orchestration layout: $($config.DeploymentLayout)$(if ($orchestrationType -eq 'Management') { " (source root minus 'modules/', pipelines included)" } else { " ('deployment/' only, no pipelines)" })"
$examplePin = Expand-RepoNameTemplate -Template $config.ModuleRepoPattern -Prefix $config.Prefix -ModuleName "zone_base"
$hasOrchestration = @($releasePlan | Where-Object { $_.ComponentType -ne "Module" }).Count -gt 0
if ($hasOrchestration) {
    $sourceDescription = if (-not $config.RewriteModuleSources) {
        'left as upstream wrote them'
    }
    elseif (@($discovery.Modules).Count -eq 0) {
        # A management repository source, such as cflz-management, has no 'modules/': its
        # layers already name released modules, so nothing is there to repoint.
        "left as the source has them - it has no 'modules/', so its layers already name released modules"
    }
    elseif ($config.ModuleSourceStyle -eq "registry") {
        "repointed to the Terraform Registry: $(Get-RegistryModuleAddress -Owner $config.ModuleRegistryNamespace -RepoName $examplePin), version <$($config.ModuleSourceRef)> (and so on per module); modules-auth gets no repository"
    }
    else {
        "repointed to git::https://github.com/$($config.TargetOwner)/$examplePin.git?ref=<$($config.ModuleSourceRef)> (and so on per module)"
    }
    Write-ReleaseInfo "Layer module sources: $sourceDescription"

    if ($config.RewriteModuleSources -and $config.ModuleSourceStyle -eq "registry" -and @($releasePlan | Where-Object { $_.ComponentType -eq "Module" }).Count -gt 0) {
        Write-ReleaseWarning "The registry source style points the layers at '$($config.ModuleRegistryNamespace)' on the Terraform Registry, not at the module repositories this run publishes. Add -OnlyDeployment unless you mean to publish them too."
    }
}
Write-ReleaseInfo "Git transport: $(if ($config.GitTransport -eq 'ssh') { "SSH$(if ($config.SshKeyPath) { " with key '$($config.SshKeyPath)'" })" } else { 'HTTPS with the token' })"
Write-ReleaseInfo "Module CI scaffold: $(if ($config.IncludeModuleCI) { "included from '$moduleScaffoldDir'" } else { 'skipped' })"
Write-ReleaseInfo "Agent files (AGENTS.md / CLAUDE.md): $(if ($config.IncludeAgentFiles) { "included from '$agentTemplatesRoot'" } else { 'skipped' })"
if (@($releasePlan | Where-Object { $_.ComponentType -eq "Module" }).Count -gt 0) {
    Write-ReleaseInfo "Module extras: LICENSE and NOTICE from the source root, and a generated README.md, unless a module ships its own."
    Write-ReleaseInfo "Module version bump: $(if ($config.ModuleBump -eq 'Auto') { 'Auto - the highest #major / #minor / #patch in the upstream commits since each module''s previous release' } else { "forced to '$($config.ModuleBump)' for every module in this run" })"
    $registryExample = if ($config.TargetOwner) { Get-RegistryModuleAddress -Owner $config.TargetOwner -RepoName $examplePin } else { $null }
    if ($config.Visibility -eq "public" -and $registryExample) {
        Write-ReleaseInfo "Terraform Registry address, once published there: $registryExample (and so on per module)"
    }
    elseif ($config.Visibility -eq "public") {
        Write-ReleaseWarning "'$examplePin' is not named 'terraform-<provider>-<name>', so the Terraform Registry will not accept these repositories."
    }
    $uncatalogued = @($releasePlan | Where-Object { $_.ComponentType -eq "Module" -and -not $moduleCatalogue.ContainsKey($_.ComponentName) } | ForEach-Object { $_.ComponentName })
    if ($uncatalogued.Count -gt 0) {
        Write-ReleaseWarning "No row in modules/README.md for: $($uncatalogued -join ', '). Their repository description and README carry no summary."
    }
}
Write-ReleaseInfo "Total repositories to release: $(@($releasePlan).Count)"

# Publishing modules for the Terraform Registry means a public run, and forgetting -OnlyModules
# in it would expose the account tree. That is not undone by making the repository private again.
$publicOrchestration = @($releasePlan | Where-Object { $_.ComponentType -ne "Module" -and $_.Visibility -eq "public" })
$publicOrchestrationBlocked = ($publicOrchestration.Count -gt 0 -and -not $AllowPublicDeployment.IsPresent)
if ($publicOrchestrationBlocked) {
    Write-ReleaseWarning "This run would make '$($publicOrchestration[0].RepoName)' public, and it carries 'deployment/accounts/**'. Add -OnlyModules to publish modules alone, or -AllowPublicDeployment if that disclosure is intended. Execution will refuse it."
}

# Optional Save Configuration
if (-not [string]::IsNullOrWhiteSpace($SaveConfig)) {
    Export-ReleaseConfigFile -Config $config -Path $SaveConfig
    Write-ReleaseSuccess "Configuration saved to: $SaveConfig"
}

if ($isDryRun) {
    Write-SectionHeader -Title "Dry Run Complete"
    Write-ReleaseInfo "Dry-run / WhatIf requested. No remote repositories or commits were created."
    if (-not $OnlyModules.IsPresent -and $config.SeedDeploymentOnce -and -not $ForceDeploymentUpdate.IsPresent) {
        Write-ReleaseInfo "Note: an already-seeded $($orchestrationType.ToLowerInvariant()) repository is skipped at execution time. Use -ForceDeploymentUpdate to re-release it."
    }
    return $releasePlan
}

# Prompt confirmation in interactive mode
if ($Interactive.IsPresent) {
    $proceed = Request-UserConfirmation -Prompt "Proceed with creating repositories and publishing data?" -DefaultYes $true
    if (-not $proceed) {
        Write-ReleaseWarning "Operation cancelled by user."
        return $null
    }
}

if ($publicOrchestrationBlocked) {
    throw [System.InvalidOperationException]::new(
        "Refusing to make '$($publicOrchestration[0].RepoName)' public: it carries 'deployment/accounts/**'. " +
        "Pass -OnlyModules to publish the modules alone, or -AllowPublicDeployment if that disclosure is intended. Nothing was created.")
}

if ([string]::IsNullOrWhiteSpace($token)) {
    throw [System.InvalidOperationException]::new("A valid GitHub Personal Access Token is required to execute repository publishing.")
}

# The owner type decides the creation endpoint: '/orgs/{owner}/repos' or '/user/repos'.
# Guessing 'User' when the organisation lookup failed would silently create every repository
# under the authenticated account instead of the organisation, and still report success.
# An organisation enforcing SAML SSO returns 403 to an unauthorised token, which is exactly
# the case that must not be guessed.
if ($null -eq $ownerDetails -or -not $ownerDetails.Found) {
    $detail = if ($ownerResolutionError) { " Reason: $ownerResolutionError" } else { "" }
    throw [System.InvalidOperationException]::new(
        "Unable to confirm whether target owner '$($config.TargetOwner)' is an organisation or a user account.$detail " +
        "Refusing to continue, because assuming a user account would create the repositories under the authenticated account " +
        "instead of the intended owner. If the target is an organisation enforcing SAML SSO, authorise the token for that " +
        "organisation; a fine-grained token additionally requires 'Administration: Read and write' on the organisation.")
}

$ownerType = $ownerDetails.Type

# Checked before anything is created: a key that does not authenticate would otherwise leave
# every repository created and empty.
if ($config.GitTransport -eq "ssh") {
    $sshIdentity = Test-GitHubSshIdentity
    if (-not $sshIdentity.Login) {
        throw [System.InvalidOperationException]::new(
            "The SSH key did not authenticate to GitHub, so nothing was created. ssh said: $($sshIdentity.Output)")
    }
    Write-ReleaseInfo "Git transport: SSH, authenticating as '$($sshIdentity.Login)'."
    if ($null -ne $currentUser -and $sshIdentity.Login -ne $currentUser.Login) {
        Write-ReleaseWarning "The SSH key authenticates as '$($sshIdentity.Login)' but the token as '$($currentUser.Login)'. Repositories are created by '$($currentUser.Login)' and pushed by '$($sshIdentity.Login)', which needs write access to each of them."
    }
}

if ($config.Visibility -eq "internal" -and $ownerType -ne "Organization") {
    throw [System.InvalidOperationException]::new(
        "Visibility 'internal' is only available for organisation repositories on GitHub Enterprise Cloud. " +
        "Target owner '$($config.TargetOwner)' resolved as '$ownerType'.")
}

# 6. Execute Repository Creation and Publishing
Write-SectionHeader -Title "Executing Releases"

if (-not (Test-Path -Path $stagingRoot)) {
    New-Item -Path $stagingRoot -ItemType Directory -Force | Out-Null
}

$results = [System.Collections.Generic.List[object]]::new()
$stepIndex = 1
$totalSteps = @($releasePlan).Count

foreach ($planItem in $releasePlan) {
    Write-ReleaseStep -StepNumber $stepIndex -TotalSteps $totalSteps -Description "Processing $($planItem.ComponentType) [$($planItem.ComponentName)] -> $($planItem.RepoName)"
    $stepIndex++

    $itemResult = [PSCustomObject]@{
        ComponentName = $planItem.ComponentName
        ComponentType = $planItem.ComponentType
        RepoName      = $planItem.RepoName
        RemoteUrl     = $planItem.RemoteUrl
        RepoCreated   = $false
        Published     = $false
        Committed     = $false
        FileCount     = 0
        Status        = "Pending"
        ErrorMessage  = ""
    }

    try {
        # A. Verify / Create Remote GitHub Repository
        Write-ReleaseInfo "Checking remote repository '$($planItem.TargetOwner)/$($planItem.RepoName)' on GitHub..."
        $existingRepo = Get-GitHubRepoDetails -Token $token -Owner $planItem.TargetOwner -RepoName $planItem.RepoName
        $authPushUrl = Get-GitRemoteUrl -Transport $config.GitTransport -Owner $planItem.TargetOwner -RepoName $planItem.RepoName -Token $token

        $remoteHasCommits = $false
        if ($existingRepo.Exists) {
            $remoteState = Get-RemoteRepositoryState -WorkingDirectory $stagingRoot -AuthenticatedUrl $authPushUrl -DefaultBranch $config.DefaultBranch
            $remoteHasCommits = -not $remoteState.IsEmpty
        }

        $releaseAction = Get-ComponentReleaseAction `
            -ComponentType $planItem.ComponentType `
            -RepoExists $existingRepo.Exists `
            -RemoteHasCommits $remoteHasCommits `
            -SeedDeploymentOnce ([bool]$config.SeedDeploymentOnce) `
            -ForceDeploymentUpdate $ForceDeploymentUpdate.IsPresent

        if ($releaseAction.Action -eq "Skip") {
            $itemResult.Status = "Skipped"
            Write-ReleaseWarning $releaseAction.Reason
            $results.Add($itemResult)
            continue
        }

        if ($releaseAction.Action -eq "Update" -and $planItem.ComponentType -ne "Module") {
            # Only reached past the seed-once policy, by -ForceDeploymentUpdate or SeedDeploymentOnce = false.
            Write-ReleaseWarning $releaseAction.Reason
        }
        elseif ($existingRepo.Exists) {
            Write-ReleaseInfo "Repository already exists on GitHub; the release will be applied as an update."
        }
        else {
            Write-ReleaseInfo "Creating new $($planItem.Visibility) repository '$($planItem.RepoName)' under '$($planItem.TargetOwner)'..."
            # The Terraform Registry shows a module repository's description as its summary.
            $desc = if ($planItem.ComponentType -eq "Module") {
                $entry = $moduleCatalogue[$planItem.ComponentName]
                Get-ModuleRepoDescription -ModuleName $planItem.ComponentName -Manages $(if ($entry) { $entry.Manages } else { $null })
            }
            else {
                "Cloudflare Landing Zone - $($planItem.ComponentType): $($planItem.ComponentName)"
            }
            New-GitHubRemoteRepository -Token $token -Owner $planItem.TargetOwner -OwnerType $ownerType -RepoName $planItem.RepoName -Description $desc -Visibility $planItem.Visibility | Out-Null
            $itemResult.RepoCreated = $true
            Write-ReleaseSuccess "Remote repository created successfully."
        }

        # B. Prepare the staging working tree, preserving any existing remote history
        $itemStagingDir = Join-Path -Path $stagingRoot -ChildPath $planItem.RepoName

        $stagingState = Initialize-StagingRepository `
            -StagingPath $itemStagingDir `
            -RemoteUrl $planItem.RemoteUrl `
            -AuthenticatedUrl $authPushUrl `
            -DefaultBranch $config.DefaultBranch

        # C. Copy Source Data As-Is. The management repository is the source root, so the
        # modules - each published as its own repository - are left out of it.
        Write-ReleaseInfo "Copying source data from '$($planItem.SourcePath)'..."
        $copyResult = Copy-SourceDataAsIs `
            -SourceDirectory $planItem.SourcePath `
            -DestinationDirectory $itemStagingDir `
            -ComponentType $planItem.ComponentType `
            -ExcludeTopLevel $(if ($planItem.ComponentType -eq "Management") { @("modules") } else { @() })
        $itemResult.FileCount = $copyResult.FileCount

        # Repoint layer module sources at the published module repositories. Upstream they
        # name '../../../modules/<module>' or a 'cloudflare-platform-modules' placeholder,
        # and neither resolves once the orchestration repository stands on its own.
        if ($planItem.ComponentType -ne "Module" -and $config.RewriteModuleSources) {
            # Every discovered module, not only those selected for this run: a layer may source
            # a module whose repository was published by an earlier release.
            $moduleRepoNames = @{}
            foreach ($mod in $discovery.Modules) {
                $moduleRepoNames[$mod.ModuleName] = Expand-RepoNameTemplate -Template $config.ModuleRepoPattern -Prefix $config.Prefix -ModuleName $mod.ModuleName
            }

            $owner = $planItem.TargetOwner
            $transport = $config.GitTransport
            $resolveTag = {
                param($moduleRepo)
                Get-LatestSemVerTag -WorkingDirectory $stagingRoot -AuthenticatedUrl (Get-GitRemoteUrl -Transport $transport -Owner $owner -RepoName $moduleRepo -Token $token)
            }.GetNewClosure()

            # The Registry's own API is what 'terraform init' resolves against, so the pin is
            # whatever it currently serves as the latest version.
            $resolveRegistry = {
                param($address)
                try {
                    $info = Invoke-RestMethod -Uri "https://registry.terraform.io/v1/modules/$address" -TimeoutSec 30 -ErrorAction Stop
                    [PSCustomObject]@{ Found = $true; Version = $info.version }
                }
                catch {
                    [PSCustomObject]@{ Found = $false; Version = $null }
                }
            }

            $rewrite = Set-OrchestrationModuleSource `
                -StagingDirectory $itemStagingDir `
                -ComponentType $planItem.ComponentType `
                -ModuleRepoNames $moduleRepoNames `
                -Owner $owner `
                -ModuleSourceRef $config.ModuleSourceRef `
                -ResolveLatestTag $resolveTag `
                -SourceStyle $config.ModuleSourceStyle `
                -RegistryNamespace $config.ModuleRegistryNamespace `
                -ResolveRegistryVersion $resolveRegistry

            foreach ($unknown in $rewrite.UnknownModules) {
                Write-ReleaseWarning "A layer sources upstream module '$unknown', which is not under 'modules/'. Its source was left unchanged and will not resolve."
            }

            $registryStyle = ($config.ModuleSourceStyle -eq "registry")
            Write-ReleaseInfo "Repointed $(@($rewrite.Rewrites).Count) module sources in $($rewrite.LayerCount) layers at $(@($rewrite.Pins).Count) $(if ($registryStyle) { 'Terraform Registry modules' } else { 'module repositories' }):"
            foreach ($pin in $rewrite.Pins) {
                $pinText = if ($registryStyle) { "{0} version {1}" -f $pin.Repo, $pin.Ref } else { "{0}?ref={1}" -f $pin.Repo, $pin.Ref }
                Write-ReleaseInfo ("  {0,-28} -> {1} ({2})" -f $pin.Module, $pinText, $pin.State)
            }
            foreach ($missing in @($rewrite.Pins | Where-Object { $_.State -eq "repository not found" })) {
                Write-ReleaseWarning "Module repository '$owner/$($missing.Repo)' does not exist. Publish it, or 'terraform init' fails for every layer that sources '$($missing.Module)'."
            }
            foreach ($missing in @($rewrite.Pins | Where-Object { $_.State -eq "not on the Registry" })) {
                Write-ReleaseWarning "'$($missing.Repo)' is not on the Terraform Registry, or the Registry could not be reached. It was pinned to 1.0.0; 'terraform init' fails for every layer that sources '$($missing.Module)' until it is published."
            }

            if ($null -ne $rewrite.ModulesAuth) {
                if (-not $rewrite.ModulesAuth.Updated) {
                    Write-ReleaseWarning "modules-auth was not updated ($($rewrite.ModulesAuth.Reason)). $(if ($registryStyle) { "Pass it an empty 'repository' at every call site." } else { "Pass the module repositories to it as a comma-separated 'repository' at every call site." })"
                }
                elseif ($registryStyle -and $rewrite.ModulesAuth.SkipsWhenEmpty) {
                    Write-ReleaseInfo "modules-auth has no repository to cover and skips itself. The modules-reader GitHub App and MODULES_APP_ID / MODULES_APP_PRIVATE_KEY are not needed."
                }
                elseif ($registryStyle) {
                    Write-ReleaseWarning "modules-auth was given no repository, but this version of the action does not skip itself when empty, so every 'terraform init' job fails at it. Release from an upstream whose modules-auth checks for an empty 'repository'."
                }
                else {
                    Write-ReleaseInfo "modules-auth now mints its token for those $(@($rewrite.Pins).Count) repositories. Install the modules-reader GitHub App on each of them."
                }
            }
        }

        if ($planItem.ComponentType -eq "Module" -and $config.IncludeModuleCI) {
            $scaffoldResult = Copy-ComponentScaffold -ScaffoldDirectory $moduleScaffoldDir -DestinationDirectory $itemStagingDir
            $itemResult.FileCount += $scaffoldResult.FileCount
            Write-ReleaseInfo "Added $($scaffoldResult.FileCount) CI scaffold files."
            foreach ($kept in $scaffoldResult.KeptFromSource) {
                Write-ReleaseWarning "Module ships its own '$kept'; the scaffold copy was not applied."
            }
        }

        if ($config.IncludeAgentFiles) {
            $agentResult = Copy-ComponentScaffold -ScaffoldDirectory $agentTemplateDirs[$planItem.ComponentType] -DestinationDirectory $itemStagingDir
            $itemResult.FileCount += $agentResult.FileCount
            Write-ReleaseInfo "Added $($agentResult.FileCount) agent context files."
            foreach ($kept in $agentResult.KeptFromSource) {
                # Upstream's root AGENTS.md / CLAUDE.md are written for the management repository,
                # so keeping them is the expected outcome there rather than something to flag.
                if ($planItem.ComponentType -eq "Management") {
                    Write-ReleaseInfo "Kept the source's own '$kept'; the agent template was not applied."
                }
                else {
                    Write-ReleaseWarning "$($planItem.ComponentType) ships its own '$kept'; the agent template was not applied."
                }
            }
        }

        $commitMessage = if ($stagingState.HistoryFetched) { $config.UpdateCommitMsg } else { $config.InitialCommitMsg }

        if ($planItem.ComponentType -eq "Module") {
            $licenceResult = Copy-SourceRootFile -SourceRoot $discovery.SourceRoot -FileNames @("LICENSE", "NOTICE") -DestinationDirectory $itemStagingDir
            $itemResult.FileCount += $licenceResult.FileCount
            foreach ($missing in $licenceResult.Missing) {
                Write-ReleaseWarning "The source root has no '$missing', so '$($planItem.RepoName)' is published without one."
            }

            # The module CI reads the bump from the release commit alone, since the upstream
            # commits that carry it never reach the module repository.
            $publishedUpstream = if ($stagingState.HistoryFetched) { Get-PublishedUpstreamCommit -StagingPath $itemStagingDir } else { $null }
            $change = Get-ModuleUpstreamChange -ModuleDirectory $planItem.SourcePath -SinceCommit $publishedUpstream
            if ($change.Dirty) {
                Write-ReleaseWarning "'modules/$($planItem.ComponentName)' has uncommitted changes. They are published, but no commit message describes them, so they cannot raise the version bump."
            }

            $bump = $null
            $latestTag = $null
            if ($stagingState.HistoryFetched) {
                $latestTag = (Get-LatestSemVerTag -WorkingDirectory $stagingRoot -AuthenticatedUrl $authPushUrl).Tag
                if ($config.ModuleBump -ne "Auto") {
                    $bump = $config.ModuleBump
                }
                elseif ($change.Available) {
                    $bump = $change.Bump
                }
                else {
                    Write-ReleaseWarning "The version bump for '$($planItem.ComponentName)' cannot be derived: $($change.Reason). If this release commits, the module CI tags it a patch. Pass -ModuleBump minor or major in this run if it is not one; this release records the marker the next one reads."
                }
            }

            $nextVersion = Get-NextReleaseVersion -LatestTag $latestTag -Bump $bump
            Write-ReleaseInfo "Version: $(if ($latestTag) { $latestTag } else { 'none yet' }) -> $nextVersion if this release commits ($(if ($bump) { "#$bump" } elseif ($latestTag) { 'no keyword: patch' } else { 'first release' }))."

            $readmePath = Join-Path -Path $itemStagingDir -ChildPath "README.md"
            if (Test-Path -Path $readmePath) {
                Write-ReleaseInfo "Module ships its own README.md; none was generated."
            }
            else {
                $entry = $moduleCatalogue[$planItem.ComponentName]
                $readme = New-ModuleReadmeContent `
                    -ModuleName $planItem.ComponentName `
                    -Owner $planItem.TargetOwner `
                    -RepoName $planItem.RepoName `
                    -ModuleDirectory $planItem.SourcePath `
                    -Visibility $planItem.Visibility `
                    -NextVersion $nextVersion `
                    -Manages $(if ($entry) { $entry.Manages } else { $null }) `
                    -Layer $(if ($entry) { $entry.Layer } else { $null }) `
                    -UpstreamUrl $config.UpstreamRepoUrl
                [System.IO.File]::WriteAllText($readmePath, $readme, [System.Text.UTF8Encoding]::new($false))
                $itemResult.FileCount += 1
            }

            $commitMessage = New-ModuleReleaseCommitMessage `
                -Subject $commitMessage `
                -Bump $bump `
                -Subjects $(if ($stagingState.HistoryFetched -and $change.Available) { $change.Subjects } else { @() }) `
                -UpstreamCommit $change.HeadCommit
        }

        Write-ReleaseInfo "Staged $($itemResult.FileCount) files for release."

        # D. Commit and Push
        Write-ReleaseInfo "Publishing to remote '$($config.DefaultBranch)' branch..."

        $publishRes = Publish-LocalRepository `
            -StagingPath $itemStagingDir `
            -RemoteUrl $planItem.RemoteUrl `
            -AuthenticatedPushUrl $authPushUrl `
            -DefaultBranch $config.DefaultBranch `
            -CommitMessage $commitMessage `
            -AllowForcePush:$AllowForcePush

        $itemResult.Published = $true
        $itemResult.Committed = $publishRes.Committed
        $itemResult.Status = if ($publishRes.Committed) { "Completed" } else { "Unchanged" }

        if ($publishRes.Committed) {
            Write-ReleaseSuccess "Successfully published $($planItem.RepoName) to $($planItem.RemoteUrl)."
        }
        else {
            Write-ReleaseSuccess "$($planItem.RepoName) is already up to date; no commit was required."
        }
    }
    catch {
        $errMsg = $_.Exception.Message
        $itemResult.Status = "Failed"
        $itemResult.ErrorMessage = $errMsg
        Write-ReleaseError "Failed to release $($planItem.RepoName): $errMsg"
    }

    $results.Add($itemResult)
}

# 7. Clean Up Staging Directory
if ($CleanStaging -and (Test-Path -Path $stagingRoot)) {
    try {
        Remove-Item -Path $stagingRoot -Recurse -Force -ErrorAction SilentlyContinue | Out-Null
        Write-ReleaseInfo "Staging workspace cleaned up."
    }
    catch {
        # Ignore cleanup lock issues
    }
}

# 8. Final Summary
if ($orchestrationType -eq "Management" -and @($results | Where-Object { $_.ComponentType -eq "Management" -and $_.Status -eq "Completed" }).Count -gt 0) {
    Write-SectionHeader -Title "Management Repository: Next Steps"
    # A source with no 'modules/' (cflz-management) already sources every module from the
    # Registry, so the modules-reader App is only needed when this run repointed the layers
    # at module repositories.
    $moduleSourceKind = if (@($discovery.Modules).Count -eq 0 -or ($config.RewriteModuleSources -and $config.ModuleSourceStyle -eq "registry")) {
        "Registry"
    }
    elseif ($config.RewriteModuleSources) {
        "PrivateRepositories"
    }
    else {
        "Unchanged"
    }
    foreach ($line in (Get-ManagementNextStep -ModuleSource $moduleSourceKind)) {
        Write-ReleaseInfo $line
    }
}

Write-SectionHeader -Title "Release Execution Summary"
$successCount = @($results | Where-Object { $_.Status -in @("Completed", "Unchanged", "Skipped") }).Count
$failedCount = @($results | Where-Object { $_.Status -eq "Failed" }).Count

Write-Host ("{0,-28} | {1,-52} | {2,-12}" -f "Component", "Repository", "Status") -ForegroundColor Cyan
Write-Host ("-" * 98) -ForegroundColor DarkGray
foreach ($res in $results) {
    $col = switch ($res.Status) {
        "Completed" { [System.ConsoleColor]::Green }
        "Unchanged" { [System.ConsoleColor]::DarkGray }
        "Skipped" { [System.ConsoleColor]::Yellow }
        default { [System.ConsoleColor]::Red }
    }
    Write-Host ("{0,-28} | {1,-52} | {2,-12}" -f $res.ComponentName, $res.RepoName, $res.Status) -ForegroundColor $col
}
Write-Host ("-" * 98) -ForegroundColor DarkGray

if ($failedCount -eq 0) {
    Write-ReleaseSuccess "All $successCount repositories processed successfully."
}
else {
    Write-ReleaseWarning "Release completed with $successCount succeeded and $failedCount failed."
}

return $results.ToArray()
