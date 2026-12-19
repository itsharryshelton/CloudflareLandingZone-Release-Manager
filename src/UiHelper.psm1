<#
.SYNOPSIS
    UI Helper module for Cloudflare Landing Zone Release Manager.
.DESCRIPTION
    Provides clean, styled terminal output adhering strictly to British English
    and zero emoji usage.
#>

function Write-ReleaseHeader {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Title,

        [Parameter(Mandatory = $false)]
        [string]$Subtitle = ""
    )

    $width = 76
    $border = "=" * $width
    Write-Host ""
    Write-Host $border -ForegroundColor Cyan
    Write-Host "  $Title" -ForegroundColor White
    if (-not [string]::IsNullOrWhiteSpace($Subtitle)) {
        Write-Host "  $Subtitle" -ForegroundColor DarkGray
    }
    Write-Host $border -ForegroundColor Cyan
    Write-Host ""
}

function Write-SectionHeader {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Title
    )

    Write-Host ""
    Write-Host "--- $Title ---" -ForegroundColor Cyan
    Write-Host ""
}

function Write-ReleaseInfo {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Message
    )

    Write-Host "[INFO] $Message" -ForegroundColor Cyan
}

function Write-ReleaseSuccess {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Message
    )

    Write-Host "[SUCCESS] $Message" -ForegroundColor Green
}

function Write-ReleaseWarning {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Message
    )

    Write-Warning "[WARNING] $Message"
}

function Write-ReleaseError {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Message
    )

    Write-Host "[ERROR] $Message" -ForegroundColor Red
}

function Write-ReleaseStep {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [int]$StepNumber,

        [Parameter(Mandatory = $true)]
        [int]$TotalSteps,

        [Parameter(Mandatory = $true)]
        [string]$Description
    )

    Write-Host "[$StepNumber/$TotalSteps] $Description" -ForegroundColor Yellow
}

function Request-UserText {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Prompt,

        [Parameter(Mandatory = $false)]
        [string]$DefaultValue = "",

        [Parameter(Mandatory = $false)]
        [switch]$AsSecureString
    )

    $promptText = if ($DefaultValue) { "$($Prompt) [$DefaultValue]: " } else { "$($Prompt): " }

    if ($AsSecureString) {
        $secureInput = Read-Host -Prompt $promptText -AsSecureString
        return $secureInput
    }
    else {
        $inputVal = Read-Host -Prompt $promptText
        if ([string]::IsNullOrWhiteSpace($inputVal)) {
            return $DefaultValue
        }
        return $inputVal.Trim()
    }
}

function Request-UserChoice {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Prompt,

        [Parameter(Mandatory = $true)]
        [string[]]$Options,

        [Parameter(Mandatory = $false)]
        [int]$DefaultIndex = 0
    )

    Write-Host $Prompt -ForegroundColor Cyan
    for ($i = 0; $i -lt $Options.Count; $i++) {
        $marker = if ($i -eq $DefaultIndex) { "*" } else { " " }
        Write-Host "  [$($i + 1)]$marker $($Options[$i])"
    }

    $defaultChoice = $DefaultIndex + 1
    $response = Read-Host -Prompt "Select an option [1-$($Options.Count), default: $defaultChoice]"
    if ([string]::IsNullOrWhiteSpace($response)) {
        return $Options[$DefaultIndex]
    }

    $parsedIndex = 0
    if ([int]::TryParse($response, [ref]$parsedIndex) -and $parsedIndex -ge 1 -and $parsedIndex -le $Options.Count) {
        return $Options[$parsedIndex - 1]
    }

    Write-ReleaseWarning "Invalid choice entered. Falling back to default: $($Options[$DefaultIndex])"
    return $Options[$DefaultIndex]
}

function Request-UserConfirmation {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Prompt,

        [Parameter(Mandatory = $false)]
        [bool]$DefaultYes = $true
    )

    $defaultStr = if ($DefaultYes) { "Y/n" } else { "y/N" }
    $response = Read-Host -Prompt "$Prompt [$defaultStr]"

    if ([string]::IsNullOrWhiteSpace($response)) {
        return $DefaultYes
    }

    return ($response.Trim().ToLower() -in @("y", "yes"))
}

function Get-ManagementNextStep {
    <#
    .SYNOPSIS
        Returns the lines printed after a management repository release: what the operator sets up before the pipelines can run.
    .DESCRIPTION
        Follows upstream's setup order (deployment/README.md, "Adding an environment to an account"):
        an account folder is the platform scope and each folder inside it (prod, dev, ...) an
        environment, each with its own plan environment, apply environments, tokens and state.
        bootstrap-state-backend.sh only sets secrets in environments that already exist, so it
        comes after the environments are created.

        -ModuleSource says where the layers' modules come from after this release:
          Registry             the public Terraform Registry; modules-auth skips itself.
          PrivateRepositories  module repositories read through the modules-reader GitHub App.
          Unchanged            left as the source wrote them, so not resolvable as published.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateSet("Registry", "PrivateRepositories", "Unchanged")]
        [string]$ModuleSource
    )

    $steps = [System.Collections.Generic.List[string]]::new()
    if ($ModuleSource -eq "PrivateRepositories") {
        $steps.Add("Create the modules-reader GitHub App, install it on every module repository listed above, and set MODULES_APP_ID and MODULES_APP_PRIVATE_KEY.")
    }
    $steps.Add("Create the plan environments by hand: <account>-plan for each account folder under deployment/accounts/, and <account>-<env>-plan for each environment folder inside it (prod, dev, ...).")
    $steps.Add("Run .github/scripts/bootstrap-environments.sh. It creates <account>-<layer>-apply and <account>-<env>-<layer>-apply for every <layer>.tfvars, and <account>-tags-apply.")
    $steps.Add("Run .github/scripts/bootstrap-account-tokens.sh, and again with TOKEN_ENVIRONMENT=<env> for each environment folder, and set each CLOUDFLARE_API_TOKEN in its own environment.")
    $steps.Add("Set TF_BACKEND_ENDPOINT and exactly one of TF_BACKEND_BUCKET_PREFIX (recommended: a state bucket per scope; then run .github/scripts/bootstrap-state-backend.sh, which creates the buckets and sets each scope's R2 keys in its environments) or TF_BACKEND_BUCKET (one shared bucket; set R2_ACCESS_KEY_ID and R2_SECRET_ACCESS_KEY as repository secrets). Then complete AGENTS.md.")

    $lines = [System.Collections.Generic.List[string]]::new()
    for ($i = 0; $i -lt $steps.Count; $i++) {
        $lines.Add("$($i + 1). $($steps[$i])")
    }

    $lines.Add($(switch ($ModuleSource) {
                "Registry" { "Modules come from the Terraform Registry, so no modules-reader GitHub App is needed. See VARIABLES_AND_SECRETS.md and .github/workflows/README.md there." }
                "PrivateRepositories" { "Until step 1 is done the management repository's CI fails at 'modules-auth'. See VARIABLES_AND_SECRETS.md and .github/workflows/README.md there." }
                "Unchanged" { "The layers' module sources were left as the source wrote them; repoint them before the first plan. See VARIABLES_AND_SECRETS.md and .github/workflows/README.md there." }
            }))

    return $lines.ToArray()
}

Export-ModuleMember -Function @(
    "Write-ReleaseHeader",
    "Write-SectionHeader",
    "Write-ReleaseInfo",
    "Write-ReleaseSuccess",
    "Write-ReleaseWarning",
    "Write-ReleaseError",
    "Write-ReleaseStep",
    "Request-UserText",
    "Request-UserChoice",
    "Request-UserConfirmation",
    "Get-ManagementNextStep"
)
