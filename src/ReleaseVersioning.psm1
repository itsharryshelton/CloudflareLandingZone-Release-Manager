<#
.SYNOPSIS
    Release versioning module for Cloudflare Landing Zone Release Manager.
.DESCRIPTION
    A module repository's CI tags each green push to 'main' with the next SemVer version,
    reading '#major', '#minor' or '#patch' from every commit message since the last tag
    (templates/module/.github/scripts/next-version.sh). A release lands in a module
    repository as a single sync commit, so the upstream commits that carry those keywords
    never reach it: without help, every release would be tagged a patch, breaking changes
    included.

    Each module release commit therefore records the upstream commit it was cut from in an
    'Upstream-Commit:' trailer. The next release reads that trailer back, collects the
    upstream commits that touched the module since, and puts the highest keyword they carry
    on its own subject line.
#>

$script:UpstreamCommitTrailer = "Upstream-Commit"
$script:BumpOrder = @("major", "minor", "patch")

function Get-ReleaseBumpKeyword {
    <#
    .SYNOPSIS
        Returns the highest bump keyword ('major', 'minor', 'patch') in a set of commit messages, or $null.
    .DESCRIPTION
        Mirrors has_keyword in the module CI's next-version.sh, so this tool and the CI that
        acts on its commits agree on what counts: the keyword must stand alone, case-insensitive,
        so '#majority' or 'PR #minor-fix' do not match.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Messages
    )

    if ([string]::IsNullOrEmpty($Messages)) { return $null }

    foreach ($bump in $script:BumpOrder) {
        if ($Messages -match "(?im)(^|[^a-z0-9_#])#$bump([^a-z0-9_-]|$)") {
            return $bump
        }
    }
    return $null
}

function Remove-ReleaseBumpKeyword {
    <#
    .SYNOPSIS
        Rewrites '#major' / '#minor' / '#patch' as '[major]' and so on, so the text no longer bumps.
    .DESCRIPTION
        Upstream subjects are listed in the release commit body as a changelog. Left as they are,
        their keywords would be read by the module CI alongside the computed one on the subject
        line, and an operator's -ModuleBump override could never lower a bump.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Text
    )

    if ([string]::IsNullOrEmpty($Text)) { return "" }
    return ($Text -replace "(?i)(?<![a-z0-9_#])#(major|minor|patch)(?![a-z0-9_-])", '[$1]')
}

function Get-UpstreamCommitMarker {
    <#
    .SYNOPSIS
        Reads the upstream commit SHA from a release commit's 'Upstream-Commit:' trailer, or $null.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$CommitMessage
    )

    if ([string]::IsNullOrEmpty($CommitMessage)) { return $null }

    $found = [regex]::Matches($CommitMessage, "(?im)^$([regex]::Escape($script:UpstreamCommitTrailer)):\s*([0-9a-f]{40})\s*$")
    if ($found.Count -eq 0) { return $null }
    # The last one wins, as Git's own trailer parsing reads the final paragraph.
    return $found[$found.Count - 1].Groups[1].Value.ToLowerInvariant()
}

function Get-PublishedUpstreamCommit {
    <#
    .SYNOPSIS
        Returns the upstream commit the published repository was last released from, or $null.
    .DESCRIPTION
        Reads the trailer of the staging repository's HEAD, which Initialize-StagingRepository
        has checked out from the remote. A repository released before this trailer existed, or
        edited by hand since, has none.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$StagingPath
    )

    $res = Invoke-GitCommand -WorkingDirectory $StagingPath -Arguments @("log", "-1", "--format=%B")
    if ($res.ExitCode -ne 0) { return $null }
    return (Get-UpstreamCommitMarker -CommitMessage $res.Output)
}

function Get-ModuleUpstreamChange {
    <#
    .SYNOPSIS
        Collects the upstream commits that touched a module since a given upstream commit.
    .DESCRIPTION
        Runs in the source tree the release is cut from. 'Available' is $false, with a
        'Reason', when the range cannot be read: the source is not a Git work tree, there is no
        previous marker, or the marker names a commit the source does not have (a release cut
        from a fork, or a shallow clone). 'HeadCommit' is returned whenever the source is a
        work tree, so the release can still record a marker for next time.

        'Dirty' reports uncommitted changes under the module. They are published, since the
        release copies working-tree content, but no commit message describes them.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$ModuleDirectory,

        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$SinceCommit
    )

    $result = [PSCustomObject]@{
        Available  = $false
        Reason     = ""
        HeadCommit = $null
        Dirty      = $false
        Subjects   = @()
        Bump       = $null
    }

    $inside = Invoke-GitCommand -WorkingDirectory $ModuleDirectory -Arguments @("rev-parse", "--is-inside-work-tree")
    if ($inside.ExitCode -ne 0 -or $inside.Output -ne "true") {
        $result.Reason = "the source is not a Git work tree"
        return $result
    }

    $head = Invoke-GitCommand -WorkingDirectory $ModuleDirectory -Arguments @("rev-parse", "HEAD")
    if ($head.ExitCode -ne 0) {
        $result.Reason = "the source has no commits"
        return $result
    }
    $result.HeadCommit = $head.Output.ToLowerInvariant()

    $status = Invoke-GitCommand -WorkingDirectory $ModuleDirectory -Arguments @("status", "--porcelain", "--", ".")
    $result.Dirty = ($status.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($status.Output))

    if ([string]::IsNullOrWhiteSpace($SinceCommit)) {
        $result.Reason = "the published repository records no upstream commit"
        return $result
    }

    $known = Invoke-GitCommand -WorkingDirectory $ModuleDirectory -Arguments @("cat-file", "-e", "$SinceCommit^{commit}")
    if ($known.ExitCode -ne 0) {
        $result.Reason = "upstream commit $($SinceCommit.Substring(0, [Math]::Min(8, $SinceCommit.Length))) is not in the source's history"
        return $result
    }

    # '.' resolves against the module directory, so the range is limited to this module.
    # Default history simplification follows a pull request's merge into its branch, so the
    # commits that carry the keywords are listed, not just the merge.
    $range = "$SinceCommit..HEAD"
    $bodies = Invoke-GitCommand -WorkingDirectory $ModuleDirectory -Arguments @("log", "--format=%B", $range, "--", ".")
    $subjects = Invoke-GitCommand -WorkingDirectory $ModuleDirectory -Arguments @("log", "--no-merges", "--format=%s", $range, "--", ".")
    if ($bodies.ExitCode -ne 0 -or $subjects.ExitCode -ne 0) {
        $result.Reason = "git log failed: $($bodies.Error)$($subjects.Error)"
        return $result
    }

    $result.Available = $true
    $result.Bump = Get-ReleaseBumpKeyword -Messages $bodies.Output
    $result.Subjects = @($subjects.Output -split "`r?`n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    return $result
}

function Get-NextReleaseVersion {
    <#
    .SYNOPSIS
        Predicts the tag the module CI will publish, given the latest tag and the bump.
    .DESCRIPTION
        Same arithmetic as next-version.sh: no previous tag is always v1.0.0, and no keyword
        is a patch.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$LatestTag,

        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Bump
    )

    if ([string]::IsNullOrWhiteSpace($LatestTag) -or $LatestTag -notmatch '^v(\d+)\.(\d+)\.(\d+)$') {
        return "v1.0.0"
    }

    $major = [int]$Matches[1]; $minor = [int]$Matches[2]; $patch = [int]$Matches[3]
    switch ($Bump) {
        "major" { return "v$($major + 1).0.0" }
        "minor" { return "v$major.$($minor + 1).0" }
        default { return "v$major.$minor.$($patch + 1)" }
    }
}

function New-ModuleReleaseCommitMessage {
    <#
    .SYNOPSIS
        Builds a module release commit message: subject with the bump keyword, changelog, marker.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Subject,

        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Bump,

        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [string[]]$Subjects = @(),

        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$UpstreamCommit
    )

    # The configured subject may carry a keyword of its own; only the computed one may count.
    $line = (Remove-ReleaseBumpKeyword -Text $Subject).Trim()
    if (-not [string]::IsNullOrWhiteSpace($Bump)) {
        $line += " #$Bump"
    }

    $paragraphs = [System.Collections.Generic.List[string]]::new()
    $paragraphs.Add($line)

    $listed = @($Subjects | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($listed.Count -gt 0) {
        $lines = @("Upstream changes:") + @($listed | ForEach-Object { "- $(Remove-ReleaseBumpKeyword -Text $_)" })
        $paragraphs.Add(($lines -join "`n"))
    }

    if (-not [string]::IsNullOrWhiteSpace($UpstreamCommit)) {
        $paragraphs.Add("$($script:UpstreamCommitTrailer): $UpstreamCommit")
    }

    return ($paragraphs -join "`n`n")
}

Export-ModuleMember -Function @(
    "Get-ReleaseBumpKeyword",
    "Remove-ReleaseBumpKeyword",
    "Get-UpstreamCommitMarker",
    "Get-PublishedUpstreamCommit",
    "Get-ModuleUpstreamChange",
    "Get-NextReleaseVersion",
    "New-ModuleReleaseCommitMessage"
)
