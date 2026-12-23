#Requires -Version 5.1
<#
.SYNOPSIS
    List the biggest folders on C: so the APP table can be filled in or refreshed.

.DESCRIPTION
    Walks the given roots (defaults: LocalAppData, Roaming, ProgramData, both
    Program Files, the user profile) down to -Depth levels and reports every
    folder at or above -MinGB.

    Sizes are computed in one pass: the deepest folders are measured once and the
    parents are rolled up in memory, so nothing is scanned twice. Junction /
    symlink children are skipped so sizes are not double counted.

    Read only. Nothing is moved or deleted.

.PARAMETER Root
    Folders to scan. Defaults to the usual C: space hogs.

.PARAMETER Depth
    Levels to descend. 1 = direct children. 2 is right for AppData, where the fat
    folders sit at Local\Microsoft\Edge, Local\Google\Chrome ...

.PARAMETER MinGB
    Only report folders at least this large. Default 0.5.

.PARAMETER Top
    Keep the largest N folders. Default 25.

.PARAMETER Format
    json (default, single line) or table (human readable).

.EXAMPLE
    pwsh -File scan-large-folders.ps1 -Format table
.EXAMPLE
    pwsh -File scan-large-folders.ps1 -Root "$env:LOCALAPPDATA" -Depth 2 -MinGB 1 -Format table
#>
[CmdletBinding()]
param(
    [string[]]$Root,
    [int]$Depth = 2,
    [double]$MinGB = 0.5,
    [int]$Top = 25,
    [ValidateSet('json', 'table')][string]$Format = 'json'
)

$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'

if (-not $Root -or $Root.Count -eq 0) {
    $Root = @($env:LOCALAPPDATA, $env:APPDATA, 'C:\ProgramData', 'C:\Program Files', 'C:\Program Files (x86)', $env:USERPROFILE)
}
$Root = $Root | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Container) } | Select-Object -Unique
if (-not $Root) { @{ ok = $false; error = 'No scannable root folder.' } | ConvertTo-Json -Compress; exit 2 }

function Test-IsLink([System.IO.FileSystemInfo]$Item) {
    return [bool]($Item.Attributes -band [System.IO.FileAttributes]::ReparsePoint)
}

function Get-DirectFileStat {
    param([string]$Path)
    $bytes = [long]0; $files = 0
    try { foreach ($f in [System.IO.Directory]::EnumerateFiles($Path)) { try { $bytes += ([System.IO.FileInfo]$f).Length; $files++ } catch { } } } catch { }
    [pscustomobject]@{ Bytes = $bytes; Files = $files }
}

function Get-SubTreeStat {
    param([string]$Path)
    $bytes = [long]0; $files = 0
    $stack = New-Object System.Collections.Stack
    $stack.Push($Path)
    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        try { foreach ($f in [System.IO.Directory]::EnumerateFiles($dir)) { try { $bytes += ([System.IO.FileInfo]$f).Length; $files++ } catch { } } } catch { }
        try {
            foreach ($d in [System.IO.Directory]::EnumerateDirectories($dir)) {
                try { if (Test-IsLink (New-Object System.IO.DirectoryInfo $d)) { continue } } catch { }
                $stack.Push($d)
            }
        } catch { }
    }
    [pscustomobject]@{ Bytes = $bytes; Files = $files }
}

function Get-ChildFolders {
    param([string]$Path)
    try {
        foreach ($d in [System.IO.Directory]::EnumerateDirectories($Path)) {
            try {
                $di = New-Object System.IO.DirectoryInfo $d
                if (Test-IsLink $di) { continue }
                $di
            } catch { }
        }
    } catch { }
}

# ---- build the shallow tree (nodes up to -Depth) -----------------------------
$all = New-Object System.Collections.Generic.List[object]

function New-Node {
    param([string]$Path, [int]$Level)
    $node = [pscustomobject]@{
        path     = $Path
        level    = $Level
        ownBytes = [long]0
        ownFiles = 0
        bytes    = [long]0
        files    = 0
        children = New-Object System.Collections.Generic.List[object]
        reported = $false
    }
    $direct = Get-DirectFileStat $Path
    $node.ownBytes = $direct.Bytes
    $node.ownFiles = $direct.Files
    if ($Level -lt $Depth) {
        foreach ($child in (Get-ChildFolders $Path)) {
            $node.children.Add((New-Node -Path $child.FullName -Level ($Level + 1)))
        }
    }
    if ($Level -eq $Depth) {
        $sub = Get-SubTreeStat $Path      # measured exactly once
        $node.bytes = $sub.Bytes
        $node.files = $sub.Files
    } else {
        $node.bytes = $node.ownBytes
        $node.files = $node.ownFiles
        foreach ($c in $node.children) { $node.bytes += $c.bytes; $node.files += $c.files }
    }

    # report a folder only when no child is reported, so the list stays actionable
    $childReported = @($node.children | Where-Object { $_.reported }).Count -gt 0
    $node.reported = (-not $childReported) -and (($node.bytes / 1GB) -ge $MinGB)
    if ($node.reported) { $script:all.Add($node) }
    $node
}

foreach ($r in $Root) {
    foreach ($child in (Get-ChildFolders $r)) {
        New-Node -Path $child.FullName -Level 1 | Out-Null
    }
}

$sorted = $all |
    Sort-Object bytes -Descending |
    Select-Object -First $Top |
    ForEach-Object {
        [pscustomobject]@{
            path  = $_.path
            level = $_.level
            gb    = [math]::Round($_.bytes / 1GB, 2)
            files = $_.files
        }
    }

if ($Format -eq 'json') {
    @{ ok = $true; scannedRoots = $Root; minGB = $MinGB; count = @($sorted).Count; folders = @($sorted) } |
        ConvertTo-Json -Depth 5 -Compress
    exit 0
}

Write-Output ("{0,-9} {1,-10} {2}" -f 'SIZE_GB', 'FILES', 'PATH')
foreach ($s in $sorted) {
    Write-Output ("{0,-9} {1,-10} {2}" -f $s.gb, $s.files, $s.path)
}
Write-Output ''
Write-Output ''
Write-Output ("Folders >= {0} GB: {1}" -f $MinGB, @($sorted).Count)
