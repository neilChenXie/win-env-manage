#Requires -Version 5.1
<#
.SYNOPSIS
    Report which processes are running from, or holding files inside, a folder.

.DESCRIPTION
    Three probes, cheapest first:
      1. Processes whose executable lives inside the folder (e.g. Edge's msedge.exe
         is not there, but portable apps and Electron helpers often are).
      2. Processes whose name matches the -ProcessName list taken from the skill's
         APP table (msedge, chrome, WeChat, WXWork, QQ, wps ...).
      3. Open handles via Sysinternals handle.exe / handle64.exe, when available
         (needs elevation for a complete list; silently skipped otherwise).

    The definitive lock test remains step C of move-folder.ps1: renaming the folder
    fails while any process holds it. Use this script to know what to close first.

.PARAMETER Path
    The C: folder to inspect. Example: C:\Users\me\AppData\Local\Microsoft\Edge

.PARAMETER ProcessName
    Process names without .exe. Example: msedge, msedgewebview2

.OUTPUTS
    Single-line JSON. Exit code is always 0 unless the path does not exist.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Path,
    [string[]]$ProcessName = @()
)

$ErrorActionPreference = 'SilentlyContinue'

function Write-Result {
    param([hashtable]$Data, [int]$Code = 0)
    $Data | ConvertTo-Json -Depth 5 -Compress
    exit $Code
}

$Path = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
    Write-Result @{ ok = $false; error = "Folder not found: $Path" } 2
}

$out = @{ path = $Path; exeInFolder = @(); nameMatches = @(); handleHits = @(); notes = @() }

# 1) executable inside the folder
$out['exeInFolder'] = @(
    Get-Process | ForEach-Object {
        $p = $_
        try {
            if ($p.Path -and $p.Path.StartsWith($Path + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
                [pscustomobject]@{ pid = $p.Id; name = $p.ProcessName; exe = $p.Path }
            }
        } catch { }
    }
)

# 2) process names from the APP table
if ($ProcessName.Count -gt 0) {
    $wanted = $ProcessName | ForEach-Object { ($_ -replace '\.exe$', '').Trim() } | Where-Object { $_ }
    $out['nameMatches'] = @(
        Get-Process | Where-Object { $wanted -contains $_.ProcessName } |
        ForEach-Object { [pscustomobject]@{ pid = $_.Id; name = $_.ProcessName } }
    )
}

# 3) open handles (optional, Sysinternals)
$handleExe = Get-Command handle64.exe, handle.exe -ErrorAction SilentlyContinue |
    Sort-Object Name -Descending | Select-Object -First 1
if ($handleExe) {
    $lines = & $handleExe.Source -accepteula -nobanner $Path 2>$null
    $out['handleHits'] = @(
        $lines | ForEach-Object {
            if ($_ -match '^(?<name>.+?)\s+pid:\s*(?<pid>\d+)\s+type:\s*(?<type>\S+)') {
                [pscustomobject]@{ process = $Matches['name'].Trim(); pid = [int]$Matches['pid']; type = $Matches['type'] }
            }
        } | Sort-Object pid -Unique
    )
} else {
    $out['notes'] += 'handle.exe / handle64.exe not found - open-handle probe skipped (run elevated with Sysinternals for a full list).'
}

$busy = ($out['exeInFolder'].Count + $out['nameMatches'].Count + $out['handleHits'].Count) -gt 0
$out['ok'] = $true
$out['verdict'] = if ($busy) { 'busy' } else { 'likely-clear' }

if ($busy) {
    $out['action'] = 'Ask the user to quit the listed processes (tray icon too), then re-run this check. Do not proceed while verdict is busy.'
} else {
    $out['action'] = 'No obvious holder. Proceed to move-folder.ps1; if the rename step fails, a process still holds the folder - reboot and retry.'
}

Write-Result $out 0
