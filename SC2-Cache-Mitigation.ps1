#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Experimental StarCraft II cache write restriction for Windows 10/11.
.DESCRIPTION
    Applies the tested granular NTFS deny rule to Battle.net\Cache\TMP
    for the Windows account running this script. Does not modify the game,
    change Defender settings, delete maps, or access the network.
    This is NOT a verified fix for the reported SC2 security issue.
    Do not use this script as a reason to launch a potentially vulnerable game.
    Run from an elevated Windows PowerShell session under your gaming account.
    Close SC2 and Battle.net before Enable or Disable. Keep Defender enabled.
    Back up the original directory DACL before any modification.
    Affects new writes to this directory by this account only; it does not
    guarantee protection for existing content, other processes, other paths,
    directory replacement, or memory-based exploitation.
.EXAMPLE
    .\SC2-Cache-Mitigation.ps1 -Action Enable
.EXAMPLE
    .\SC2-Cache-Mitigation.ps1 -Action Status
.EXAMPLE
    .\SC2-Cache-Mitigation.ps1 -Action Disable
#>
[CmdletBinding()]
param(
    [ValidateSet('Enable', 'Disable', 'Status', 'Menu')]
    [string]$Action = 'Menu'
)

$ErrorActionPreference = 'Stop'
$Cache = Join-Path $env:ProgramData 'Blizzard Entertainment\Battle.net\Cache'
$Tmp = Join-Path $Cache 'TMP'
$Identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$SID = $Identity.User.Value
$BackupDir = Join-Path $env:LOCALAPPDATA 'SC2-Cache-Mitigation'
$Backup = Join-Path $BackupDir ("TMP-original-{0}.acl" -f $SID)
$Icacls = Join-Path $env:SystemRoot 'System32\icacls.exe'
$WriteMask = [int]([Security.AccessControl.FileSystemRights]::WriteData -bor
    [Security.AccessControl.FileSystemRights]::AppendData -bor
    [Security.AccessControl.FileSystemRights]::WriteExtendedAttributes -bor
    [Security.AccessControl.FileSystemRights]::WriteAttributes)
$InheritMask = [int]([Security.AccessControl.InheritanceFlags]::ObjectInherit -bor
    [Security.AccessControl.InheritanceFlags]::ContainerInherit)

function Invoke-Icacls {
    param([string[]]$Arguments)
    & $Icacls @Arguments | ForEach-Object { Write-Host $_ }
    if ($LASTEXITCODE -ne 0) {
        throw "icacls returned exit code $LASTEXITCODE. Check output before proceeding."
    }
}

function Assert-CachePath {
    # Never create a missing cache, or operate through a junction/symlink.
    if (-not (Test-Path -LiteralPath $Tmp -PathType Container)) {
        throw "Cache directory is missing or inaccessible: $Tmp"
    }
    $item = Get-Item -LiteralPath $Tmp -Force
    while ($null -ne $item) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Refusing to modify a reparse point: $($item.FullName)"
        }
        $item = $item.Parent
    }
}

function Assert-GameClosed {
    $running = @(Get-Process -Name 'SC2*','Battle.net','Agent' -ErrorAction SilentlyContinue)
    if ($running.Count -gt 0) {
        $running | Select-Object ProcessName, Id | Format-Table | Out-Host
        throw 'Close SC2 and Battle.net (including its update agent) before changing permissions.'
    }
}

function Get-ExplicitUserDenials {
    $acl = Get-Acl -LiteralPath $Tmp
    $acl.GetAccessRules($true, $false, [Security.Principal.SecurityIdentifier]) |
        Where-Object {
            $_.IdentityReference.Value -eq $SID -and
            $_.AccessControlType -eq [Security.AccessControl.AccessControlType]::Deny
        }
}

function Test-ExpectedRule {
    $rules = @(Get-ExplicitUserDenials)
    foreach ($rule in $rules) {
        if ((([int]$rule.FileSystemRights -band $WriteMask) -eq $WriteMask) -and
            (([int]$rule.InheritanceFlags -band $InheritMask) -eq $InheritMask) -and
            ($rule.PropagationFlags -eq [Security.AccessControl.PropagationFlags]::None)) {
            return $true
        }
    }
    return $false
}

function Show-Status {
    Write-Host "`nAccount: $($Identity.Name)"
    Write-Host "Target:  $Tmp"
    Write-Host "Backup:  $Backup"
    if (Test-ExpectedRule) {
        Write-Host 'Expected write-deny rule is present on the directory.' -ForegroundColor Green
    } else {
        Write-Host 'Expected write-deny rule was not found on the directory.' -ForegroundColor Yellow
    }
    Write-Host "Original ACL backup exists: $(Test-Path -LiteralPath $Backup -PathType Leaf)"
    Write-Host 'This is an ACL check, NOT a confirmation that SC2 is safe.'
}

function Enable-Mitigation {
    Assert-GameClosed
    if (Test-Path -LiteralPath $Backup) {
        throw 'An original ACL backup already exists. Use Status or Disable first; it will not be overwritten.'
    }
    if (@(Get-ExplicitUserDenials).Count -gt 0) {
        throw 'This account already has an explicit deny rule. Restore your previous ACL backup first. No changes were made.'
    }
    New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
    # Backup the directory DACL only. Child inherited rules follow the
    # directory; protected/individually configured child ACLs may differ.
    Push-Location -LiteralPath $Cache
    try {
        Invoke-Icacls -Arguments @('TMP', '/save', $Backup)
    } finally {
        Pop-Location
    }
    if (-not (Test-Path -LiteralPath $Backup -PathType Leaf)) {
        throw 'ACL backup was not created. Nothing has been changed.'
    }

    try {
        Invoke-Icacls -Arguments @($Tmp, '/deny', "*${SID}:(OI)(CI)(WD,AD,WEA,WA)")
        if (-not (Test-ExpectedRule)) {
            throw 'The target rule could not be verified.'
        }
    } catch {
        Write-Warning "Enable failed or verification failed. The original ACL backup is retained at $Backup. Run Disable to restore it."
        throw
    }

    Write-Host "`nTargeted write restriction applied." -ForegroundColor Green
    Show-Status
}

function Disable-Mitigation {
    Assert-GameClosed
    if (-not (Test-Path -LiteralPath $Backup -PathType Leaf)) {
        throw 'No original ACL backup exists for this account. No permissions were changed.'
    }
    Invoke-Icacls -Arguments @($Cache, '/restore', $Backup)
    if (@(Get-ExplicitUserDenials).Count -gt 0) {
        throw 'An explicit denial remains. The backup has been retained; inspect the ACL manually.'
    }
    $Archived = "$Backup.restored-$(Get-Date -Format 'yyyyMMdd-HHmmssfff')"
    Move-Item -LiteralPath $Backup -Destination $Archived
    Write-Host "`nOriginal directory ACL restored. Backup archived at: $Archived" -ForegroundColor Green
    Show-Status
}

try {
    if ($env:OS -ne 'Windows_NT') {
        throw 'This script is for Windows only.'
    }
    Assert-CachePath
    Write-Host 'SC2 experimental cache mitigation' -ForegroundColor Cyan
    Write-Host "Windows account: $($Identity.Name)"
    Write-Host 'This does NOT guarantee protection against the reported SC2 vulnerability.'
    if ($Action -eq 'Menu') {
        Write-Host "`n1. Enable the write restriction"
        Write-Host '2. Disable and restore original permissions'
        Write-Host '3. Show status'
        Write-Host '4. Exit'
        switch (Read-Host 'Select an option') {
            '1' { $Action = 'Enable' }
            '2' { $Action = 'Disable' }
            '3' { $Action = 'Status' }
            '4' { exit 0 }
            default { throw 'Invalid option.' }
        }
    }
    switch ($Action) {
        'Enable'  { Enable-Mitigation }
        'Disable' { Disable-Mitigation }
        'Status'  { Show-Status }
    }
} catch {
    Write-Host "`nERROR: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
