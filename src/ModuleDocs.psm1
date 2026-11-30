<#
.SYNOPSIS
    Module documentation module for Cloudflare Landing Zone Release Manager.
.DESCRIPTION
    Upstream deliberately keeps no README per module: a module documents itself in its
    variable descriptions, where the text cannot drift from the code. A published module
    repository still needs a README, because the Terraform Registry renders it as the
    module's landing page, and a repository description, which the Registry uses as the
    module's summary.

    Both are generated at release time from material that already exists upstream: the
    "Manages" column of the module table in modules/README.md, the module's versions.tf, and
    the module block of examples/basic/main.tf, which the module CI plans on every push. The
    Registry renders the inputs and outputs itself from variables.tf and outputs.tf, so the
    README does not repeat them.
#>

function Get-ModuleCatalogue {
    <#
    .SYNOPSIS
        Reads the module table in modules/README.md into a map of module name to Layer / Manages.
    .DESCRIPTION
        Only the table under the '## The modules' heading is read, so other tables in the file
        that also start with a backticked name (the file anatomy table) are not mistaken for
        modules. Returns an empty map when the file or the section is missing.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$ReadmePath
    )

    $catalogue = @{}
    if (-not (Test-Path -Path $ReadmePath -PathType Leaf)) { return $catalogue }

    $inSection = $false
    foreach ($line in (Get-Content -Path $ReadmePath)) {
        if ($line -match '^##\s+(.+?)\s*$') {
            $inSection = ($Matches[1] -eq "The modules")
            continue
        }
        if (-not $inSection) { continue }

        if ($line -match '^\|\s*`(?<name>[^`]+)`\s*\|\s*(?<layer>[^|]*?)\s*\|\s*(?<manages>.+?)\s*\|\s*$') {
            $catalogue[$Matches["name"]] = [PSCustomObject]@{
                Layer   = ($Matches["layer"] -replace '`', '').Trim()
                Manages = $Matches["manages"].Trim()
            }
        }
    }

    return $catalogue
}

function Get-RegistryModuleAddress {
    <#
    .SYNOPSIS
        Returns the Terraform Registry address '<owner>/<name>/<provider>' for a repository, or $null.
    .DESCRIPTION
        The Registry only accepts repositories named 'terraform-<provider>-<name>'; the provider
        is the segment up to the second hyphen and the name is the rest, hyphens included.
    .EXAMPLE
        Get-RegistryModuleAddress -Owner "CloudflareLandingZone" -RepoName "terraform-cloudflare-lz-zone-base"
        # CloudflareLandingZone/lz-zone-base/cloudflare
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Owner,

        [Parameter(Mandatory = $true)]
        [string]$RepoName
    )

    if ($RepoName -cmatch '^terraform-(?<provider>[a-z0-9]+)-(?<name>[a-z0-9][a-z0-9-]*)$') {
        return "$Owner/$($Matches['name'])/$($Matches['provider'])"
    }
    return $null
}

function Get-ModuleRepoDescription {
    <#
    .SYNOPSIS
        Builds the GitHub repository description for a published module.
    .DESCRIPTION
        GitHub caps a description at 350 characters. Markdown backticks are dropped, since
        neither GitHub nor the Registry renders them there.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$ModuleName,

        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Manages
    )

    $suffix = "Terraform module from the Cloudflare Landing Zone. Community project, not affiliated with Cloudflare, Inc."
    $lead = if ([string]::IsNullOrWhiteSpace($Manages)) { "$ModuleName." } else { ($Manages -replace '`', '').Trim().TrimEnd('.') + "." }

    $description = "$lead $suffix"
    if ($description.Length -gt 350) {
        $room = 350 - $suffix.Length - 5
        $description = $lead.Substring(0, $room).TrimEnd() + "... $suffix"
    }
    return $description
}

function Get-ModuleVersionConstraint {
    <#
    .SYNOPSIS
        Reads required_version and required_providers from a module's versions.tf.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$ModuleDirectory
    )

    $result = [PSCustomObject]@{
        Terraform = $null
        Providers = @()
    }

    $path = Join-Path -Path $ModuleDirectory -ChildPath "versions.tf"
    if (-not (Test-Path -Path $path -PathType Leaf)) { return $result }

    # Comments carry prose such as "1.12 is the floor because ...", so they are dropped first.
    $text = (Get-Content -Path $path -Raw) -replace '(?m)^\s*(#|//).*$', ''

    if ($text -match 'required_version\s*=\s*"(?<v>[^"]+)"') {
        $result.Terraform = $Matches["v"]
    }

    $providers = @()
    foreach ($m in [regex]::Matches($text, '(?ms)^\s*(?<name>[a-z0-9_-]+)\s*=\s*\{(?<body>[^{}]*)\}')) {
        $body = $m.Groups["body"].Value
        if ($body -notmatch 'source\s*=\s*"(?<s>[^"]+)"') { continue }
        $source = $Matches["s"]
        $version = if ($body -match 'version\s*=\s*"(?<v>[^"]+)"') { $Matches["v"] } else { $null }
        $providers += [PSCustomObject]@{ Name = $m.Groups["name"].Value; Source = $source; Version = $version }
    }
    $result.Providers = $providers

    return $result
}

function Get-ExampleModuleBlock {
    <#
    .SYNOPSIS
        Returns the module block of an example that calls the module itself (source "../.."), or $null.
    .DESCRIPTION
        The example is terraform-fmt'd, so a top-level block closes with '}' in column one.
        Returns the block's lines.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$ExampleFile
    )

    if (-not (Test-Path -Path $ExampleFile -PathType Leaf)) { return $null }

    $lines = @(Get-Content -Path $ExampleFile)
    $block = $null
    foreach ($line in $lines) {
        if ($null -eq $block) {
            if ($line -match '^module\s+"[^"]+"\s*\{\s*$') { $block = [System.Collections.Generic.List[string]]::new(); $block.Add($line) }
            continue
        }
        $block.Add($line)
        if ($line -match '^\}\s*$') {
            if (@($block | Where-Object { $_ -match '^\s+source\s*=\s*"\.\./\.\."\s*$' }).Count -gt 0) {
                return , $block.ToArray()
            }
            $block = $null
        }
    }
    return $null
}

function Get-ModuleExampleUsage {
    <#
    .SYNOPSIS
        Rewrites an example's module block to call the published module instead of "../..".
    .DESCRIPTION
        -SourceLines replace the 'source = "../.."' line. They are aligned the way terraform fmt
        aligns consecutive attributes: 'version' is one character longer than 'source'.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string[]]$Block,

        [Parameter(Mandatory = $true)]
        [string]$Source,

        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Version
    )

    $out = [System.Collections.Generic.List[string]]::new()
    foreach ($line in $Block) {
        if ($line -match '^(?<indent>\s+)source\s*=\s*"\.\./\.\."\s*$') {
            $indent = $Matches["indent"]
            if ([string]::IsNullOrWhiteSpace($Version)) {
                $out.Add("$($indent)source = `"$Source`"")
            }
            else {
                $out.Add("$($indent)source  = `"$Source`"")
                $out.Add("$($indent)version = `"$Version`"")
            }
            continue
        }
        $out.Add($line)
    }
    return , $out.ToArray()
}

function New-ModuleReadmeContent {
    <#
    .SYNOPSIS
        Generates the README.md published at the root of a module repository.
    .DESCRIPTION
        A public repository named for the Registry is shown with its Registry address and a
        major-version constraint, '~> <major>.0', taken from the version the module CI will tag
        for this release. A '~> X.0' constraint changes only on a major bump, so the README does
        not change, and trigger a release of its own, on every run.

        Anything else - a private or internal mirror, or a repository named outside the
        Registry's convention - is shown with a git:: source and a placeholder tag, since its
        Registry address would not resolve.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$ModuleName,

        [Parameter(Mandatory = $true)]
        [string]$Owner,

        [Parameter(Mandatory = $true)]
        [string]$RepoName,

        [Parameter(Mandatory = $true)]
        [string]$ModuleDirectory,

        [Parameter(Mandatory = $false)]
        [string]$Visibility = "private",

        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$NextVersion,

        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Manages,

        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Layer,

        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$UpstreamUrl
    )

    $registryAddress = Get-RegistryModuleAddress -Owner $Owner -RepoName $RepoName
    $onRegistry = ($Visibility -eq "public" -and $null -ne $registryAddress)

    $major = if ($NextVersion -match '^v(\d+)\.') { $Matches[1] } else { "1" }
    $source = if ($onRegistry) { $registryAddress } else { "git::https://github.com/$Owner/$RepoName.git?ref=vX.Y.Z" }
    $version = if ($onRegistry) { "~> $major.0" } else { $null }

    $upstream = if ([string]::IsNullOrWhiteSpace($UpstreamUrl)) { $null } else { $UpstreamUrl -replace '\.git$', '' }
    $nl = "`n"
    $sb = [System.Text.StringBuilder]::new()

    [void]$sb.Append("<!-- Generated by the Cloudflare Landing Zone Release Manager from upstream modules/$ModuleName. Edit it there: changes made in this repository are overwritten by the next release. -->$nl$nl")
    [void]$sb.Append("# $RepoName$nl$nl")

    if (-not [string]::IsNullOrWhiteSpace($Manages)) {
        [void]$sb.Append("$($Manages.Trim().TrimEnd('.')).$nl$nl")
    }

    $origin = if ($upstream) { "[Cloudflare Landing Zone]($upstream)" } else { "Cloudflare Landing Zone" }
    $calledBy = if (-not [string]::IsNullOrWhiteSpace($Layer) -and $Layer -ne "-") { ", where the ``$Layer`` layer calls it" } else { "" }
    [void]$sb.Append("A module of the $origin$calledBy. It knows nothing about accounts, layers or customers: it takes real Cloudflare IDs and validated inputs, and manages one resource group. To manage many, call it with ``for_each``.$nl$nl")

    [void]$sb.Append("## Usage$nl$nl")
    $exampleFile = Join-Path -Path (Join-Path -Path $ModuleDirectory -ChildPath "examples\basic") -ChildPath "main.tf"
    $block = Get-ExampleModuleBlock -ExampleFile $exampleFile
    [void]$sb.Append('```hcl' + $nl)
    if ($null -ne $block) {
        [void]$sb.Append(((Get-ModuleExampleUsage -Block $block -Source $source -Version $version) -join $nl) + $nl)
    }
    else {
        $label = $ModuleName -replace '[^A-Za-z0-9_]', '_'
        [void]$sb.Append("module `"$label`" {$nl")
        if ($version) {
            [void]$sb.Append("  source  = `"$source`"$nl  version = `"$version`"$nl")
        }
        else {
            [void]$sb.Append("  source = `"$source`"$nl")
        }
        [void]$sb.Append("$nl  # inputs: see variables.tf$nl}$nl")
    }
    [void]$sb.Append('```' + $nl + $nl)

    if (-not $onRegistry) {
        [void]$sb.Append("Pin ``?ref=`` to a release tag of this repository.$nl$nl")
    }

    [void]$sb.Append("The values are placeholders, taken from [examples/basic](examples/basic/main.tf). ")
    [void]$sb.Append("Every input is documented in its description in [variables.tf](variables.tf)$(if ($onRegistry) { ', which the Registry shows under Inputs' }). ")
    [void]$sb.Append("The module declares no provider block: configure ``provider `"cloudflare`" {}`` in the calling root module.$nl$nl")

    $constraints = Get-ModuleVersionConstraint -ModuleDirectory $ModuleDirectory
    if ($constraints.Terraform -or @($constraints.Providers).Count -gt 0) {
        [void]$sb.Append("## Requirements$nl$nl| Name | Version |$nl|---|---|$nl")
        if ($constraints.Terraform) {
            [void]$sb.Append("| terraform | ``$($constraints.Terraform)`` |$nl")
        }
        foreach ($p in $constraints.Providers) {
            [void]$sb.Append("| $($p.Source) | ``$(if ($p.Version) { $p.Version } else { 'any' })`` |$nl")
        }
        [void]$sb.Append($nl)
    }

    $examplesDir = Join-Path -Path $ModuleDirectory -ChildPath "examples"
    if (Test-Path -Path $examplesDir) {
        $examples = @(Get-ChildItem -Path $examplesDir -Directory | Sort-Object -Property Name)
        if ($examples.Count -gt 0) {
            [void]$sb.Append("## Examples$nl$nl")
            foreach ($e in $examples) {
                [void]$sb.Append("- [$($e.Name)](examples/$($e.Name)) - planned offline by this repository's CI on every push$nl")
            }
            [void]$sb.Append($nl)
        }
    }

    [void]$sb.Append("## Versioning$nl$nl")
    [void]$sb.Append("Releases are SemVer tags. A major version makes existing input invalid, removes an output, or changes resource addresses so that something is replaced. Minor versions add inputs, still backwards compatible; patch versions fix. Each release commit lists the upstream changes it carries.$nl$nl")

    [void]$sb.Append("## Contributing$nl$nl")
    if ($upstream) {
        [void]$sb.Append("This repository is a mirror of [``modules/$ModuleName``]($upstream/tree/main/modules/$ModuleName). Open issues and pull requests upstream; changes made here are overwritten by the next release.$nl$nl")
    }
    else {
        [void]$sb.Append("This repository is a mirror of upstream ``modules/$ModuleName``. Changes made here are overwritten by the next release.$nl$nl")
    }

    [void]$sb.Append("## Licence$nl$nl")
    [void]$sb.Append("Apache License 2.0 - see [LICENSE](LICENSE) and [NOTICE](NOTICE).$nl$nl")
    [void]$sb.Append("Cloudflare is a trademark of Cloudflare, Inc. This is an independent community project, not affiliated with, endorsed by or sponsored by Cloudflare, Inc.$nl")

    return $sb.ToString()
}

Export-ModuleMember -Function @(
    "Get-ModuleCatalogue",
    "Get-RegistryModuleAddress",
    "Get-ModuleRepoDescription",
    "Get-ModuleVersionConstraint",
    "Get-ExampleModuleBlock",
    "Get-ModuleExampleUsage",
    "New-ModuleReadmeContent"
)
