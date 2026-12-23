#Requires -Version 5.1
<#
.SYNOPSIS
    Delete the <name>_bak folder left behind by move-folder.ps1 - with guards.

.DESCRIPTION
    Refuses to delete unless every guard passes:
      1. <Source> is currently a junction / symbolic link (migration really happened)
      2. <Source>_bak exists and is a real folder (not a link, not a drive root)
      3. -Confirm equals the _bak path exactly (a deliberate, hand-typed gate)
    Then it reports file count / size and deletes permanently.

    Permanent deletion (not Recycle Bin) is intentional: a multi-GB _bak moved into
    the Recycle Bin would keep occupying the same C: drive. Prefer waiting a few
    days before running this.

.PARAMETER Source
    The original C: path, e.g. C:\Users\me\AppData\Local\Microsoft\Edge

.PARAMETER Confirm
    Must be the exact _bak path. Example: C:\Users\me\AppData\Local\Microsoft_Edge_bak

.PARAMETER DryRun
    Run all guards and report size only.

.OUTPUTS
    Single-line JSON. Exit codes: 0 deleted | 20 guard failed | 21 delete failed
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter(Mandatory = $true)][string]$Confirm,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

function Write-Result {
    param([hashtable]$Data, [int]$Code = 0)
    $Data | ConvertTo-Json -Depth 5 -Compress
    exit $Code
}

function Get-TreeStat {
    param([string]$Path)
    $bytes = [long]0; $files = 0; $dirs = 0
    $stack = New-Object System.Collections.Stack
    $stack.Push($Path)
    while ($stack.Count -gt 0) {
        $dir = $stack.Pop(); $dirs++
        try { foreach ($f in [System.IO.Directory]::EnumerateFiles($dir)) { try { $bytes += ([System.IO.FileInfo]$f).Length; $files++ } catch { } } } catch { }
        try { foreach ($d in [System.IO.Directory]::EnumerateDirectories($dir)) { $stack.Push($d) } } catch { }
    }
    [pscustomobject]@{ Bytes = $bytes; Files = $files; Dirs = $dirs }
}

$Source = [System.IO.Path]::GetFullPath($Source).TrimEnd('\')
$leaf = Split-Path $Source -Leaf
$bak = Join-Path (Split-Path $Source -Parent) ($leaf + '_bak')

$out = @{ source = $Source; bak = $bak }

if (-not (Test-Path -LiteralPath $Source -PathType Container)) {
    $out['ok'] = $false; $out['error'] = "Source does not exist: $Source"
    Write-Result $out 20
}

$srcItem = Get-Item -LiteralPath $Source -Force
if (-not ($srcItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
    $out['ok'] = $false
    $out['error'] = "$Source is a real folder, not a link. Migration was never completed, so deleting _bak would destroy data. Aborted."
    Write-Result $out 20
}

if (-not (Test-Path -LiteralPath $bak -PathType Container)) {
    $out['ok'] = $false; $out['error'] = "Backup folder not found: $bak"
    Write-Result $out 20
}

if ((Split-Path $bak -Leaf) -notlike '*_bak') {
    $out['ok'] = $false; $out['error'] = "Guard: backup folder name does not end with _bak ($bak)"
    Write-Result $out 20
}

$bakItem = Get-Item -LiteralPath $bak -Force
if ($bakItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
    $out['ok'] = $false; $out['error'] = "$bak is itself a link. Aborted, inspect manually."
    Write-Result $out 20
}

$confirmNorm = [System.IO.Path]::GetFullPath($Confirm).TrimEnd('\')
if ($confirmNorm -ine $bak) {
    $out['ok'] = $false
    $out['error'] = "Confirmation string mismatch. Pass exactly: $bak"
    Write-Result $out 20
}

$stat = Get-TreeStat -Path $bak
$out['files'] = $stat.Files
$out['sizeGB'] = [math]::Round($stat.Bytes / 1GB, 2)

if ($DryRun) {
    $out['ok'] = $true; $out['dryRun'] = $true; $out['deleted'] = $false
    $out['next'] = "Re-run without -DryRun to delete $bak"
    Write-Result $out 0
}

try {
    # \\?\ prefix lifts the 260-char limit; Directory.Delete does not follow reparse points
    [System.IO.Directory]::Delete('\\?\' + $bak, $true)
} catch {
    $out['ok'] = $false; $out['error'] = "Delete failed: $($_.Exception.Message)"
    Write-Result $out 21
}

$remaining = Test-Path -LiteralPath $bak
$out['ok'] = -not $remaining
$out['deleted'] = -not $remaining
if ($remaining) { $out['error'] = "Folder still exists after delete (locked files?). Reboot or close apps, then retry." }

Write-Result $out $(if ($remaining) { 21 } else { 0 })
