#Requires -Version 5.1
<#
.SYNOPSIS
  Detect Hiddify install paths, running processes, tunnel adapter, and system proxy.
  Prints values for config/stopinet.hiddify.toml and a ready TOML snippet.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Continue'

function Find-HiddifyExes {
    $candidates = New-Object System.Collections.Generic.List[string]
    $roots = @(
        "${env:ProgramFiles}\Hiddify",
        "${env:ProgramFiles(x86)}\Hiddify",
        "$env:LOCALAPPDATA\Programs\Hiddify",
        "$env:LOCALAPPDATA\Hiddify"
    )
    foreach ($root in $roots) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        Get-ChildItem -LiteralPath $root -Recurse -Filter '*.exe' -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^(Hiddify|HiddifyCli|HiddifyCore|HiddifyCoreEngine)\.exe$' } |
            ForEach-Object { $candidates.Add($_.FullName) }
    }

    Get-CimInstance Win32_Process -Filter "Name LIKE 'Hiddify%'" -ErrorAction SilentlyContinue |
        ForEach-Object {
            if ($_.ExecutablePath) { $candidates.Add($_.ExecutablePath) }
        }

    Get-Service -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match 'Hiddify|hiddify' -or $_.DisplayName -match 'Hiddify' } |
        ForEach-Object {
            $qc = & sc.exe qc $_.Name 2>$null | Out-String
            if ($qc -match 'BINARY_PATH_NAME\s*:\s*(.+)$') {
                $bin = $Matches[1].Trim().Trim('"')
                if ($bin -match '\.exe') {
                    $exe = ($bin -split '\.exe')[0] + '.exe'
                    if (Test-Path -LiteralPath $exe) { $candidates.Add($exe) }
                }
            }
        }

    $candidates | Sort-Object -Unique
}

function Find-TunnelAdapter {
    Get-NetAdapter -IncludeHidden -ErrorAction SilentlyContinue |
        Where-Object {
            $_.Name -eq 'HiddifyTunnel' -or
            $_.Name -eq 'tun0' -or
            $_.Name -match 'Hiddify' -or
            $_.InterfaceDescription -match 'Hiddify|Wintun|sing-tun|sing-box' -or
            $_.DriverFileName -match 'wintun'
        } |
        Select-Object Name, InterfaceDescription, Status, DriverFileName, MacAddress, ifIndex
}

Write-Host '=== Hiddify executables ==='
$exes = Find-HiddifyExes
if (-not $exes) {
    Write-Host 'NONE FOUND' -ForegroundColor Yellow
} else {
    $exes | ForEach-Object { Write-Host $_ }
}

Write-Host ''
Write-Host '=== Tunnel adapters (Hiddify / Wintun) ==='
$adapters = @(Find-TunnelAdapter)
if (-not $adapters) {
    Write-Host 'No Hiddify/sing-tun adapter (VPN/TUN probably down). Often named tun0 (sing-tun Tunnel) or HiddifyTunnel.' -ForegroundColor Yellow
} else {
    $adapters | Format-Table -AutoSize | Out-String | Write-Host
}

Write-Host '=== System proxy ==='
$proxy = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
Write-Host ("ProxyEnable={0} ProxyServer={1}" -f $proxy.ProxyEnable, $proxy.ProxyServer)

Write-Host ''
Write-Host '=== Suggested stopinet.hiddify.toml fragment ==='
# Hiddify GUI often owns the outbound VPN sockets; CLI/core may also carry them.
# Prefer both in tunnel_apps so TunnelOnly does not cut the wire link.
$tunnelApps = @($exes | Where-Object { $_ -match 'Hiddify(Cli|CoreEngine|Core)?\.exe$' -and $_ -notmatch 'unins' })
$proxyApps = @($exes | Where-Object { $_ -match 'Hiddify\.exe$|HiddifyCli\.exe$' })
if (-not $tunnelApps) { $tunnelApps = @($exes | Where-Object { $_ -notmatch 'unins' }) }
if (-not $proxyApps) { $proxyApps = $tunnelApps }

function Format-TomlList([string[]]$items) {
    if (-not $items -or $items.Count -eq 0) { return '[]' }
    $quoted = $items | ForEach-Object { "'" + ($_ -replace "'", "''") + "'" }
    return '[' + ($quoted -join ', ') + ']'
}

$adapterName = 'tun0'
if ($adapters) {
    $preferred = $adapters | Where-Object { $_.Status -eq 'Up' -and ($_.Name -eq 'tun0' -or $_.Name -eq 'HiddifyTunnel' -or $_.InterfaceDescription -match 'sing-tun') } | Select-Object -First 1
    if (-not $preferred) { $preferred = $adapters | Where-Object { $_.Status -eq 'Up' } | Select-Object -First 1 }
    if (-not $preferred) { $preferred = $adapters | Select-Object -First 1 }
    $adapterName = $preferred.Name
}

@"
[tunnel]
adapter_name = "$adapterName"
driver = "Wintun"

[client]
tunnel_apps = $(Format-TomlList $tunnelApps)
proxy_apps = $(Format-TomlList $proxyApps)

[direct]
apps = []

[network]
allow_lan = true

[normal_mode]
durations_min = [15, 60, 0]
"@ | Write-Host
