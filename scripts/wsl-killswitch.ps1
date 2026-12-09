#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
  Hyper-V Firewall Strict mode for WSL2 (mirrored networking).

.DESCRIPTION
  -On:  backup settings, DefaultOutboundAction=Block, AllowHostPolicyMerge=False,
        LoopbackEnabled=True, LAN allow rules (HiddifyKS-*).
  -Off: remove HiddifyKS-* rules, restore backup (fallback: Allow outbound).
  -Status: JSON with Strict state, rules, .wslconfig hints.

  Internet from WSL must go through Hiddify mixed proxy 127.0.0.1:12334 (loopback).
#>
[CmdletBinding(DefaultParameterSetName = 'Status')]
param(
    [Parameter(ParameterSetName = 'On')]
    [switch]$On,

    [Parameter(ParameterSetName = 'Off')]
    [switch]$Off,

    [Parameter(ParameterSetName = 'Status')]
    [switch]$Status,

    [string]$BackupPath = $(Join-Path $env:APPDATA 'HiddifyKillSwitch\wsl-backup.json')
)

$ErrorActionPreference = 'Stop'

$WslVmCreatorId = '{40E0AC32-46A5-438A-A0B2-2B479E8F2E90}'
$RulePrefix = 'HiddifyKS-'

# RFC1918 / link-local / ULA
$LanCidrs = @(
    '10.0.0.0/8',
    '172.16.0.0/12',
    '192.168.0.0/16',
    '169.254.0.0/16',
    'fc00::/7',
    'fe80::/10'
)

function Get-WslVmSetting {
    Get-NetFirewallHyperVVMSetting -PolicyStore ActiveStore -Name $WslVmCreatorId
}

function ConvertTo-GpoBool([bool]$Value) {
    # Set-NetFirewallHyperVVMSetting expects GpoBoolean, not System.Boolean.
    if ($Value) { return 'True' }
    return 'False'
}

function Set-WslVmSetting {
    param(
        [bool]$Enabled,
        [ValidateSet('Allow', 'Block', 'NotConfigured')]
        [string]$DefaultInboundAction,
        [ValidateSet('Allow', 'Block', 'NotConfigured')]
        [string]$DefaultOutboundAction,
        [bool]$LoopbackEnabled,
        [bool]$AllowHostPolicyMerge
    )
    Set-NetFirewallHyperVVMSetting -Name $WslVmCreatorId `
        -Enabled (ConvertTo-GpoBool $Enabled) `
        -DefaultInboundAction $DefaultInboundAction `
        -DefaultOutboundAction $DefaultOutboundAction `
        -LoopbackEnabled (ConvertTo-GpoBool $LoopbackEnabled) `
        -AllowHostPolicyMerge (ConvertTo-GpoBool $AllowHostPolicyMerge)
}

function Save-Backup {
    $s = Get-WslVmSetting
    $dir = Split-Path -Parent $BackupPath
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
    [ordered]@{
        SavedAt               = (Get-Date).ToString('o')
        Enabled               = [bool]$s.Enabled
        DefaultInboundAction  = $s.DefaultInboundAction.ToString()
        DefaultOutboundAction = $s.DefaultOutboundAction.ToString()
        LoopbackEnabled       = [bool]$s.LoopbackEnabled
        AllowHostPolicyMerge  = [bool]$s.AllowHostPolicyMerge
    } | ConvertTo-Json | Set-Content -LiteralPath $BackupPath -Encoding utf8
    Write-Verbose "Backup written: $BackupPath"
    Write-Host "Backup written: $BackupPath"
}

function Restore-Backup {
    if (-not (Test-Path -LiteralPath $BackupPath)) {
        Write-Warning "No backup at $BackupPath; applying safe defaults (outbound Allow)"
        Set-WslVmSetting -Enabled $true -DefaultInboundAction Block -DefaultOutboundAction Allow `
            -LoopbackEnabled $true -AllowHostPolicyMerge $true
        return
    }
    $b = Get-Content -LiteralPath $BackupPath -Raw | ConvertFrom-Json
    $inAction = [string]$b.DefaultInboundAction
    $outAction = [string]$b.DefaultOutboundAction
    if ($inAction -notin @('Allow', 'Block', 'NotConfigured')) { $inAction = 'Block' }
    if ($outAction -notin @('Allow', 'Block', 'NotConfigured')) { $outAction = 'Allow' }

    Set-WslVmSetting `
        -Enabled ([bool]$b.Enabled) `
        -DefaultInboundAction $inAction `
        -DefaultOutboundAction $outAction `
        -LoopbackEnabled ([bool]$b.LoopbackEnabled) `
        -AllowHostPolicyMerge ([bool]$b.AllowHostPolicyMerge)

    $after = Get-WslVmSetting
    if ($after.DefaultOutboundAction.ToString() -ne $outAction) {
        throw "Restore failed: outbound is $($after.DefaultOutboundAction), expected $outAction"
    }
    Write-Host "Restored Hyper-V VM settings from $BackupPath (outbound=$outAction)"
}

function Get-HiddifyRules {
    @(Get-NetFirewallHyperVRule -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like "$RulePrefix*" -or $_.DisplayName -like "$RulePrefix*" })
}

function Remove-HiddifyRules {
    foreach ($r in Get-HiddifyRules) {
        Remove-NetFirewallHyperVRule -Name $r.Name -ErrorAction Continue
        Write-Host "Removed rule $($r.Name)"
    }
}

function Add-LanAllowRules {
    $i = 0
    foreach ($cidr in $LanCidrs) {
        $i++
        $name = '{0}LAN-{1}' -f $RulePrefix, $i
        $existing = Get-NetFirewallHyperVRule -Name $name -ErrorAction SilentlyContinue
        if ($existing) {
            Remove-NetFirewallHyperVRule -Name $name -ErrorAction SilentlyContinue
        }
        try {
            New-NetFirewallHyperVRule `
                -Name $name `
                -DisplayName $name `
                -Direction Outbound `
                -Action Allow `
                -Enabled True `
                -VMCreatorId $WslVmCreatorId `
                -RemoteAddresses $cidr | Out-Null
            Write-Host "Added $name -> $cidr"
        }
        catch {
            Write-Warning "Failed to add $name ($cidr): $_"
        }
    }
    $created = @(Get-HiddifyRules)
    if ($created.Count -eq 0) {
        throw 'No HiddifyKS LAN rules were created'
    }
}

function Get-WslConfigHints {
    $path = Join-Path $env:USERPROFILE '.wslconfig'
    $hints = [ordered]@{
        path           = $path
        exists         = (Test-Path -LiteralPath $path)
        networkingMode = $null
        firewall       = $null
        dnsTunneling   = $null
        autoProxy      = $null
    }
    if ($hints.exists) {
        $raw = Get-Content -LiteralPath $path -Raw
        if ($raw -match '(?im)^\s*networkingMode\s*=\s*(\S+)') { $hints.networkingMode = $Matches[1] }
        if ($raw -match '(?im)^\s*firewall\s*=\s*(\S+)') { $hints.firewall = $Matches[1] }
        if ($raw -match '(?im)^\s*dnsTunneling\s*=\s*(\S+)') { $hints.dnsTunneling = $Matches[1] }
        if ($raw -match '(?im)^\s*autoProxy\s*=\s*(\S+)') { $hints.autoProxy = $Matches[1] }
    }
    return $hints
}

function Test-IsStrict {
    $s = Get-WslVmSetting
    return (
        [string]$s.DefaultOutboundAction -eq 'Block' -and
        -not [bool]$s.AllowHostPolicyMerge -and
        [bool]$s.LoopbackEnabled -and
        [bool]$s.Enabled
    )
}

function Show-Status {
    $s = Get-WslVmSetting
    $rules = @(Get-HiddifyRules | Select-Object Name, DisplayName, Direction, Action, Enabled, RemoteAddresses)
    [ordered]@{
        strict                = [bool](Test-IsStrict)
        vmCreatorId           = $WslVmCreatorId
        enabled               = [bool]$s.Enabled
        defaultInboundAction  = $s.DefaultInboundAction.ToString()
        defaultOutboundAction = $s.DefaultOutboundAction.ToString()
        loopbackEnabled       = [bool]$s.LoopbackEnabled
        allowHostPolicyMerge  = [bool]$s.AllowHostPolicyMerge
        backupPath            = $BackupPath
        backupExists          = (Test-Path -LiteralPath $BackupPath)
        rules                 = $rules
        wslconfig             = Get-WslConfigHints
        windowsVersion        = [System.Environment]::OSVersion.Version.ToString()
        notes                 = @(
            'WSL outbound Internet must use Hiddify proxy http://127.0.0.1:12334',
            'Require .wslconfig firewall=true (default) and preferably networkingMode=mirrored'
        )
    } | ConvertTo-Json -Depth 6
}

function Enable-Strict {
    Write-Host 'Enabling WSL Hyper-V Strict...'
    Save-Backup
    Set-WslVmSetting -Enabled $true -DefaultInboundAction Block -DefaultOutboundAction Block `
        -LoopbackEnabled $true -AllowHostPolicyMerge $false
    Remove-HiddifyRules
    Add-LanAllowRules
    if (-not (Test-IsStrict)) {
        throw 'Strict mode not active after apply; check Get-NetFirewallHyperVVMSetting'
    }
    Write-Host 'WSL Strict is ON. Direct Internet from WSL is blocked; use 127.0.0.1:12334.'
    Show-Status
}

function Disable-Strict {
    Write-Host 'Disabling WSL Hyper-V Strict...'
    Remove-HiddifyRules
    try {
        Restore-Backup
    }
    catch {
        Write-Warning "Backup restore failed ($_); forcing outbound Allow"
        Set-WslVmSetting -Enabled $true -DefaultInboundAction Block -DefaultOutboundAction Allow `
            -LoopbackEnabled $true -AllowHostPolicyMerge $true
    }
    $after = Get-WslVmSetting
    if ([string]$after.DefaultOutboundAction -eq 'Block' -and (Test-Path -LiteralPath $BackupPath)) {
        $b = Get-Content -LiteralPath $BackupPath -Raw | ConvertFrom-Json
        if ([string]$b.DefaultOutboundAction -ne 'Block') {
            throw "Disable-Strict left outbound Block; expected $($b.DefaultOutboundAction)"
        }
    }
    Write-Host 'WSL Strict is OFF.'
    Show-Status
}

if (-not $On -and -not $Off -and -not $Status) {
    $Status = $true
}

try {
    if ($On) { Enable-Strict; exit 0 }
    if ($Off) { Disable-Strict; exit 0 }
    if ($Status) { Show-Status; exit 0 }
}
catch {
    Write-Error $_
    exit 1
}
