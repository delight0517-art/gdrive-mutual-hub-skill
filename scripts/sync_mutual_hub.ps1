<#
.SYNOPSIS
  Ultra-low-token bidirectional Google Drive sharing & shared-hub setup via `gdrive` CLI.
.DESCRIPTION
  Modes:
    SetupHub (default) - Idempotently creates <Prefix><local> hub on each account, shares as writer,
                         moves non-hub/non-shortcut root items inside, and adds cross-account root shortcuts.
    ShareAll           - Shares all root items bidirectionally as writer in-place (no moves).
    Verify             - Prints compact root listing & hub item counts for both accounts.
  Requires: `gdrive` CLI authenticated for both accounts (Antigravity AGY_ACCOUNT switching).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$AccountA,
    [Parameter(Mandatory = $true)][string]$AccountB,
    [ValidateSet("SetupHub", "ShareAll", "Verify")][string]$Mode = "SetupHub",
    [string]$Prefix = "00_Shared_",
    [int]$DelayMs = 300,
    [int]$MaxRetries = 4,
    [switch]$DryRun
)

$ErrorActionPreference = "Continue"

function Invoke-GdriveRetry {
    param([string]$Account, [string[]]$GArgs)
    $env:AGY_ACCOUNT = $Account
    for ($attempt = 1; $attempt -le $MaxRetries; $attempt++) {
        $out = & gdrive @GArgs 2>&1
        $text = ($out | Out-String).Trim()
        if ($LASTEXITCODE -eq 0) {
            return @{ ok = $true; text = $text }
        }
        if ($text -match "rateLimitExceeded|Quota exceeded|RATE_LIMIT_EXCEEDED") {
            Start-Sleep -Seconds (5 * $attempt)
            continue
        }
        return @{ ok = $false; text = $text }
    }
    return @{ ok = $false; text = "rate_limit_exhausted" }
}

function Get-LocalPart {
    param([string]$Email)
    return ($Email -split "@")[0] -replace "[^A-Za-z0-9._-]", "_"
}

function Get-RootItems {
    param([string]$Account)
    $r = Invoke-GdriveRetry -Account $Account -GArgs @("readonly", "ls", "root", "--max", "0", "--json")
    if (-not $r.ok) { throw "ls root failed for ${Account}: $($r.text)" }
    if ([string]::IsNullOrWhiteSpace($r.text) -or $r.text -eq "null") { return @() }
    $parsed = $r.text | ConvertFrom-Json
    return @($parsed)
}

function Ensure-ShareWriter {
    param([string]$Owner, [string]$TargetEmail, [string]$FileId)
    $p = Invoke-GdriveRetry -Account $Owner -GArgs @("readonly", "permissions", $FileId, "--json")
    if ($p.ok -and $p.text) {
        $perms = @($p.text | ConvertFrom-Json)
        $existing = $perms | Where-Object { $_.emailAddress -eq $TargetEmail } | Select-Object -First 1
        if ($existing -and ($existing.role -eq "writer" -or $existing.role -eq "owner")) {
            return "skip"
        }
    }
    if ($DryRun) { return "would_share" }
    $s = Invoke-GdriveRetry -Account $Owner -GArgs @("mutate", "share", $FileId, "--email", $TargetEmail, "--role", "writer", "--notify=false")
    if ($s.ok) { return "ok" }
    return "fail:$($s.text)"
}

function Ensure-HubFolder {
    param([string]$Owner, [string]$HubName, [array]$RootItems)
    $found = $RootItems | Where-Object {
        $_.mimeType -eq "application/vnd.google-apps.folder" -and $_.name -eq $HubName
    } | Select-Object -First 1
    if ($found) { return $found.id }
    if ($DryRun) { return "DRYRUN_HUB_ID" }
    $m = Invoke-GdriveRetry -Account $Owner -GArgs @("mutate", "mkdir", $HubName)
    if (-not $m.ok) { throw "mkdir $HubName failed for ${Owner}: $($m.text)" }
    if ($m.text -match "ID:\s*([A-Za-z0-9_-]+)") { return $Matches[1] }
    throw "Could not parse folder ID from: $($m.text)"
}

function Ensure-Shortcut {
    param([string]$Account, [string]$TargetId, [string]$TargetName, [array]$RootItems)
    $exists = $RootItems | Where-Object {
        $_.mimeType -eq "application/vnd.google-apps.shortcut" -and $_.shortcutDetails.targetId -eq $TargetId
    } | Select-Object -First 1
    if ($exists) { return "skip" }
    if ($DryRun) { return "would_shortcut" }
    $c = Invoke-GdriveRetry -Account $Account -GArgs @("mutate", "create-shortcut", $TargetId, "root")
    if ($c.ok) { return "ok" }
    return "fail:$($c.text)"
}

$hubNameA = "$Prefix$(Get-LocalPart $AccountA)"
$hubNameB = "$Prefix$(Get-LocalPart $AccountB)"
$rootA = Get-RootItems -Account $AccountA
$rootB = Get-RootItems -Account $AccountB

if ($Mode -eq "Verify") {
    $hubA = $rootA | Where-Object { $_.mimeType -eq "application/vnd.google-apps.folder" -and $_.name -eq $hubNameA } | Select-Object -First 1
    $hubB = $rootB | Where-Object { $_.mimeType -eq "application/vnd.google-apps.folder" -and $_.name -eq $hubNameB } | Select-Object -First 1
    $cntA = if ($hubA) { (Invoke-GdriveRetry -Account $AccountA -GArgs @("readonly", "count", $hubA.id)).text } else { "missing" }
    $cntB = if ($hubB) { (Invoke-GdriveRetry -Account $AccountB -GArgs @("readonly", "count", $hubB.id)).text } else { "missing" }
    Write-Output "A($AccountA): root=$($rootA.Count) hub=$(if($hubA){$hubA.id}else{'none'}) [$cntA]"
    Write-Output "B($AccountB): root=$($rootB.Count) hub=$(if($hubB){$hubB.id}else{'none'}) [$cntB]"
    exit 0
}

if ($Mode -eq "ShareAll") {
    foreach ($pair in @(
        @{ owner = $AccountA; target = $AccountB; items = $rootA },
        @{ owner = $AccountB; target = $AccountA; items = $rootB }
    )) {
        $ok = 0; $skip = 0; $fail = 0
        foreach ($it in $pair.items) {
            $res = Ensure-ShareWriter -Owner $pair.owner -TargetEmail $pair.target -FileId $it.id
            if ($res -eq "ok" -or $res -eq "would_share") { $ok++ }
            elseif ($res -eq "skip") { $skip++ }
            else { $fail++; Write-Warning "$($pair.owner) share fail $($it.name): $res" }
            if ($DelayMs -gt 0 -and -not $DryRun) { Start-Sleep -Milliseconds $DelayMs }
        }
        Write-Output "SHARE $($pair.owner)->$($pair.target): total=$($pair.items.Count) shared=$ok skip=$skip fail=$fail dryRun=$DryRun"
    }
    exit 0
}

# SetupHub
$hubIdA = Ensure-HubFolder -Owner $AccountA -HubName $hubNameA -RootItems $rootA
$hubIdB = Ensure-HubFolder -Owner $AccountB -HubName $hubNameB -RootItems $rootB

$shareA = if ($DryRun -and $hubIdA -eq "DRYRUN_HUB_ID") { "would_share" } else { Ensure-ShareWriter -Owner $AccountA -TargetEmail $AccountB -FileId $hubIdA }
$shareB = if ($DryRun -and $hubIdB -eq "DRYRUN_HUB_ID") { "would_share" } else { Ensure-ShareWriter -Owner $AccountB -TargetEmail $AccountA -FileId $hubIdB }

foreach ($cfg in @(
    @{ owner = $AccountA; target = $AccountB; hubId = $hubIdA; otherHubId = $hubIdB; hubName = $hubNameA; items = $rootA; hubShare = $shareA },
    @{ owner = $AccountB; target = $AccountA; hubId = $hubIdB; otherHubId = $hubIdA; hubName = $hubNameB; items = $rootB; hubShare = $shareB }
)) {
    $toMove = @($cfg.items | Where-Object {
        $_.id -ne $cfg.hubId -and
        -not ($_.mimeType -eq "application/vnd.google-apps.shortcut" -and $_.shortcutDetails.targetId -eq $cfg.otherHubId)
    })
    $moved = 0; $fail = 0
    foreach ($it in $toMove) {
        if ($DryRun) { $moved++; continue }
        $r = Invoke-GdriveRetry -Account $cfg.owner -GArgs @("mutate", "mv", $it.id, $cfg.hubId)
        if ($r.ok) { $moved++ }
        else { $fail++; Write-Warning "$($cfg.owner) mv fail $($it.name): $($r.text)" }
        if ($DelayMs -gt 0) { Start-Sleep -Milliseconds $DelayMs }
    }
    $sc = if ($DryRun -and $cfg.otherHubId -eq "DRYRUN_HUB_ID") { "would_shortcut" } else { Ensure-Shortcut -Account $cfg.owner -TargetId $cfg.otherHubId -TargetName "" -RootItems $cfg.items }
    Write-Output "HUB $($cfg.owner): hub=$($cfg.hubName)($($cfg.hubId)) share=$($cfg.hubShare) moved=$moved/$($toMove.Count) fail=$fail shortcut=$sc dryRun=$DryRun"
}
