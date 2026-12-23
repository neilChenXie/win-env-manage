#Requires -Version 5.1
<#
.SYNOPSIS
    Migrate one folder from C: to another drive, then leave a directory link behind.

.DESCRIPTION
    Pipeline (this script never deletes the original data):
      A. robocopy <Source> <TargetRoot>\<Name> /E /COPYALL /R:3 /W:5 /MT:8
      B. verify file count and total bytes on both sides
      C. rename <Source> to <Leaf>_bak   (rollback point)
      D. create a junction (default) or symbolic link at <Source> -> <TargetRoot>\<Name>
      E. verify the link resolves and lists the same number of files

    /COPYALL copies NTFS auditing info and therefore requires the "Manage auditing
    and security log" privilege, i.e. an elevated process. Without it robocopy
    aborts with exit code 16 and copies nothing. This script detects that and:
      * -Elevate given  -> relaunch itself elevated (UAC prompt), wait, relay the result
      * -Elevate absent -> stop with stage=privilege and the exact command to run

    The _bak folder must be removed later by the user's explicit confirmation,
    through scripts/remove-bak.ps1.

.PARAMETER Source
    Existing folder on C:. Example: C:\Users\me\AppData\Local\Microsoft\Edge

.PARAMETER TargetRoot
    Root folder on another drive. Example: E:\C_AppData

.PARAMETER Name
    Sub folder name under TargetRoot. Derived from Source when omitted
    (local_microsoft_edge / roaming_kingsoft / programdata_xxx / user_xxx).

.PARAMETER LinkType
    Junction (default, no elevation needed, local drives only) or SymbolicLink.

.PARAMETER Resume
    Allow the target folder to already exist (continue an interrupted copy).

.PARAMETER DryRun
    Print the plan, sizes and free space only. Nothing is copied, renamed or linked.

.PARAMETER Elevate
    Relaunch this script elevated when the current process is not administrator.

.PARAMETER ResultFile
    Internal: where the elevated child writes its JSON result.

.OUTPUTS
    A single-line JSON object. Exit codes:
      0 success | 10 precheck failed | 11 not enough free space
      12 copy failed | 13 verify mismatch | 14 rename failed | 15 link failed
      16 needs elevation (or UAC declined)

.EXAMPLE
    pwsh -File move-folder.ps1 -Source "$env:LOCALAPPDATA\Microsoft\Edge" -TargetRoot E:\C_AppData -DryRun

.EXAMPLE
    pwsh -File move-folder.ps1 -Source "$env:LOCALAPPDATA\Microsoft\Edge" -TargetRoot E:\C_AppData -Elevate
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter(Mandatory = $true)][string]$TargetRoot,
    [string]$Name,
    [ValidateSet('Junction', 'SymbolicLink')][string]$LinkType = 'Junction',
    [switch]$Resume,
    [switch]$DryRun,
    [switch]$Elevate,
    [string]$ResultFile
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$script:ResultFile = $ResultFile

function Write-Result {
    param([hashtable]$Data, [int]$Code = 0)
    if (-not $Data.ContainsKey('linkTypeHint')) {
        $Data['linkTypeHint'] = 'Junction = mklink /J (no admin needed); SymbolicLink = mklink /D (needs admin)'
    }
    $json = $Data | ConvertTo-Json -Depth 6 -Compress
    if ($script:ResultFile) {
        try { Set-Content -LiteralPath $script:ResultFile -Value $json -Encoding UTF8 } catch { }
    }
    $json
    exit $Code
}

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-TreeStat {
    param([string]$Path, [switch]$FollowLinks)

    $bytes = [long]0
    $files = 0
    $dirs = 0
    $stack = New-Object System.Collections.Stack
    $stack.Push($Path)

    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        $dirs++
        try {
            foreach ($f in [System.IO.Directory]::EnumerateFiles($dir)) {
                try { $bytes += ([System.IO.FileInfo]$f).Length; $files++ } catch { }
            }
        } catch { }
        try {
            foreach ($d in [System.IO.Directory]::EnumerateDirectories($dir)) {
                if (-not $FollowLinks) {
                    try {
                        $di = New-Object System.IO.DirectoryInfo $d
                        if ($di.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { continue }
                    } catch { }
                }
                $stack.Push($d)
            }
        } catch { }
    }

    [pscustomobject]@{ Bytes = $bytes; Files = $files; Dirs = $dirs }
}

function Format-GB([long]$b) { [math]::Round($b / 1GB, 2) }

# ---------------------------------------------------------------- precheck ---
$Source = [System.IO.Path]::GetFullPath($Source).TrimEnd('\')
$TargetRoot = [System.IO.Path]::GetFullPath($TargetRoot).TrimEnd('\')

if (-not (Test-Path -LiteralPath $Source -PathType Container)) {
    Write-Result @{ ok = $false; stage = 'precheck'; error = "Source folder not found: $Source" } 10
}

# ------------------------------------------------------------- elevation -----
$isAdmin = Test-Admin
if (-not $isAdmin -and -not $DryRun) {
    $exe = Join-Path $PSHOME 'pwsh.exe'
    if (-not (Test-Path -LiteralPath $exe)) { $exe = (Get-Process -Id $PID).Path }

    $cmdArgs = @{
        '-Source'     = $Source
        '-TargetRoot' = $TargetRoot
    }
    if ($Name) { $cmdArgs['-Name'] = $Name }
    if ($LinkType -ne 'Junction') { $cmdArgs['-LinkType'] = $LinkType }
    if ($Resume) { $cmdArgs['-Resume'] = $true }
    if ($DryRun) { $cmdArgs['-DryRun'] = $true }

    $quoted = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $PSCommandPath))
    foreach ($k in $cmdArgs.Keys) {
        $v = $cmdArgs[$k]
        $quoted += $k
        if ($v -is [bool]) { continue }   # plain switch, key only
        $quoted += ('"{0}"' -f ($v -replace '"', '\"'))
    }

    $manifest = ('{0} {1}' -f $exe, ($quoted -join ' '))

    if (-not $Elevate) {
        Write-Result @{
            ok = $false; stage = 'privilege'
            error = "/COPYALL needs elevation (Manage auditing and security log). Re-run with -Elevate, or run this command in an elevated PowerShell window."
            command = $manifest
            note = 'UAC: consent as the SAME user (do not "run as another user"), otherwise %LOCALAPPDATA% points to the wrong profile.'
        } 16
    }

    $resultFile = Join-Path $env:TEMP ('cdm-result-' + [Guid]::NewGuid().ToString('N') + '.json')
    $quoted += '-ResultFile'
    $quoted += ('"{0}"' -f $resultFile)
    $manifest = ('{0} {1}' -f $exe, ($quoted -join ' '))

    try {
        $proc = Start-Process -FilePath $exe -Verb RunAs -ArgumentList ($quoted -join ' ') -Wait -PassThru
    } catch {
        Write-Result @{
            ok = $false; stage = 'privilege'
            error = "Elevation was declined or failed: $($_.Exception.Message)"
            command = $manifest
        } 16
    }

    if (Test-Path -LiteralPath $resultFile) {
        $json = Get-Content -LiteralPath $resultFile -Raw
        Remove-Item -LiteralPath $resultFile -Force -ErrorAction SilentlyContinue
        $json.Trim()
        exit $proc.ExitCode
    }

    Write-Result @{
        ok = $false; stage = 'privilege'
        error = "Elevated run finished (exit $($proc.ExitCode)) but produced no result file."
        command = $manifest
    } 16
}

# --------------------------------------------------------------- validation --
$srcItem = Get-Item -LiteralPath $Source -Force
if ($srcItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
    Write-Result @{ ok = $false; stage = 'precheck'; error = "Source is already a link/junction (migration done before?): $Source" } 10
}

$profileRoot = $env:USERPROFILE.TrimEnd('\')
$protected = @(
    'C:\', 'C:\Windows', 'C:\Program Files', 'C:\Program Files (x86)', 'C:\ProgramData', 'C:\Users',
    $profileRoot,
    "$profileRoot\AppData", "$profileRoot\AppData\Local", "$profileRoot\AppData\Roaming", "$profileRoot\AppData\LocalLow",
    "$profileRoot\AppData\Local\Packages",
    "$profileRoot\Desktop", "$profileRoot\Documents", "$profileRoot\Downloads",
    "$profileRoot\Pictures", "$profileRoot\Videos", "$profileRoot\Music", "$profileRoot\OneDrive"
)

foreach ($p in $protected) {
    if ($Source -ieq ([System.IO.Path]::GetFullPath($p).TrimEnd('\'))) {
        Write-Result @{ ok = $false; stage = 'precheck'; error = "Refusing to migrate a protected folder: $Source. Move a sub folder, or use the app's own relocation setting." } 10
    }
}

if ($Source -notmatch '^[A-Za-z]:\\') {
    Write-Result @{ ok = $false; stage = 'precheck'; error = "Source must be an absolute path: $Source" } 10
}

if (-not (Test-Path -LiteralPath $TargetRoot -PathType Container)) {
    if ($DryRun) {
        Write-Result @{ ok = $false; stage = 'precheck'; error = "TargetRoot does not exist yet (it would be created): $TargetRoot" } 10
    }
    New-Item -ItemType Directory -Force -Path $TargetRoot | Out-Null
}

$targetDrive = [System.IO.Path]::GetPathRoot($TargetRoot)
$srcDrive = [System.IO.Path]::GetPathRoot($Source)
if ($targetDrive -ieq $srcDrive) {
    Write-Result @{ ok = $false; stage = 'precheck'; error = "Target must be on another drive. Source=$srcDrive Target=$targetDrive" } 10
}

# ------------------------------------------------------------------- name ----
if ([string]::IsNullOrWhiteSpace($Name)) {
    $local = $env:LOCALAPPDATA.TrimEnd('\')
    $roaming = $env:APPDATA.TrimEnd('\')
    $rel = $null
    if ($Source.StartsWith($local + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
        $rel = 'local_' + $Source.Substring($local.Length + 1)
    } elseif ($Source.StartsWith($roaming + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
        $rel = 'roaming_' + $Source.Substring($roaming.Length + 1)
    } elseif ($Source.StartsWith('C:\ProgramData\', [System.StringComparison]::OrdinalIgnoreCase)) {
        $rel = 'programdata_' + $Source.Substring('C:\ProgramData\'.Length)
    } elseif ($Source.StartsWith($profileRoot + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
        $rel = 'user_' + $Source.Substring($profileRoot.Length + 1)
    } else {
        $rel = 'c_' + ($Source -replace '^[A-Za-z]:\\', '')
    }
    $Name = ($rel -replace '[\\/:*?"<>|\s]+', '_').ToLower()
}

$target = Join-Path $TargetRoot $Name
$leaf = Split-Path $Source -Leaf
$bak = Join-Path (Split-Path $Source -Parent) ($leaf + '_bak')

# ------------------------------------------------------------ space / state ---
$srcStat = Get-TreeStat -Path $Source
$targetExists = Test-Path -LiteralPath $target -PathType Container
if ($targetExists -and -not $Resume) {
    Write-Result @{
        ok = $false; stage = 'precheck'
        error = "Target folder already exists: $target. Use -Resume to continue an interrupted copy, or pick another -Name."
    } 10
}

$dstStat = if ($targetExists) { Get-TreeStat -Path $target } else { [pscustomobject]@{ Bytes = 0; Files = 0; Dirs = 0 } }
$needBytes = [long](($srcStat.Bytes - $dstStat.Bytes) * 1.05)
$driveInfo = New-Object System.IO.DriveInfo $targetDrive
$freeBytes = $driveInfo.AvailableFreeSpace

if ($needBytes -gt 0 -and $freeBytes -lt $needBytes) {
    Write-Result @{
        ok = $false; stage = 'freespace'
        error = "Not enough free space on $targetDrive"
        needGB = Format-GB $needBytes; freeGB = Format-GB $freeBytes
    } 11
}

if (Test-Path -LiteralPath $bak) {
    Write-Result @{ ok = $false; stage = 'precheck'; error = "Backup path already exists, resolve it first: $bak" } 10
}

$plan = @{
    ok               = $false
    stage            = 'plan'
    source           = $Source
    target           = $target
    bakPath          = $bak
    linkType         = $LinkType
    sourceSizeGB     = Format-GB $srcStat.Bytes
    sourceFiles      = $srcStat.Files
    targetSizeGB     = Format-GB $dstStat.Bytes
    targetFiles      = $dstStat.Files
    freeGB           = Format-GB $freeBytes
    resume           = [bool]$Resume
    elevated         = $isAdmin
}

if ($DryRun) {
    $plan['dryRun'] = $true
    Write-Result $plan 0
}

# ---------------------------------------------------------------- A. copy ----
$logDir = Join-Path $env:TEMP 'c-drive-folder-mover'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$log = Join-Path $logDir ('move-' + $Name + '-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.log')

$sw = [System.Diagnostics.Stopwatch]::StartNew()
& robocopy $Source $target /E /COPYALL /R:3 /W:5 /MT:8 /NFL /NDL /NP "/LOG+:$log" | Out-Null
$rc = $LASTEXITCODE
$sw.Stop()

# robocopy: 0-7 = success (bit flags), >=8 = at least one failure
if ($rc -ge 8) {
    $plan['stage'] = 'copy'
    $plan['error'] = "robocopy returned $rc (>=8 means some files failed). See log. Exit 16 with 'Manage Auditing' means the process was not elevated."
    $plan['robocopyExitCode'] = $rc
    $plan['log'] = $log
    Write-Result $plan 12
}

# --------------------------------------------------------------- B. verify ---
$postSrc = Get-TreeStat -Path $Source
$postDst = Get-TreeStat -Path $target

$plan['robocopyExitCode'] = $rc
$plan['copiedFiles'] = $postDst.Files
$plan['copiedGB'] = Format-GB $postDst.Bytes
$plan['elapsedSeconds'] = [math]::Round($sw.Elapsed.TotalSeconds, 1)
$plan['log'] = $log

if ($postDst.Files -ne $postSrc.Files -or $postDst.Bytes -ne $postSrc.Bytes) {
    $plan['stage'] = 'verify'
    $plan['error'] = "Verification mismatch: source $($postSrc.Files) files / $($postSrc.Bytes) bytes vs target $($postDst.Files) files / $($postDst.Bytes) bytes. Nothing renamed. Close the app or rerun with -Resume."
    Write-Result $plan 13
}

# --------------------------------------------------------------- C. rename ---
try {
    Rename-Item -LiteralPath $Source -NewName ($leaf + '_bak') -ErrorAction Stop
} catch {
    $plan['stage'] = 'rename'
    $plan['error'] = "Rename to ${leaf}_bak failed (folder still in use?): $($_.Exception.Message)"
    $plan['rollback'] = "Nothing changed: data is copied to $target, original folder untouched."
    Write-Result $plan 14
}

# ----------------------------------------------------------------- D. link ---
$linkCreated = $false
try {
    if ($LinkType -eq 'Junction') {
        New-Item -ItemType Junction -Path $Source -Target $target -ErrorAction Stop | Out-Null
    } else {
        New-Item -ItemType SymbolicLink -Path $Source -Target $target -ErrorAction Stop | Out-Null
    }
    $linkCreated = $true
} catch {
    $flag = if ($LinkType -eq 'Junction') { '/J' } else { '/D' }
    & cmd /c mklink $flag $Source $target | Out-Null
    $linkCreated = ($LASTEXITCODE -eq 0)
}

if (-not $linkCreated) {
    $plan['stage'] = 'link'
    $plan['error'] = "Link creation failed. Data is safe in $target, original is at $bak. Create the link manually (mklink /J `"$Source`" `"$target`", elevated) or rename $bak back."
    Write-Result $plan 15
}

# --------------------------------------------------------------- E. confirm ---
$li = Get-Item -LiteralPath $Source -Force
$isLink = [bool]($li.Attributes -band [System.IO.FileAttributes]::ReparsePoint)
$linkStat = if ($isLink) { Get-TreeStat -Path $Source -FollowLinks } else { [pscustomobject]@{ Bytes = 0; Files = -1 } }

$plan['ok'] = $isLink -and ($linkStat.Files -eq $postDst.Files)
$plan['stage'] = 'done'
$plan['filesVisibleThroughLink'] = $linkStat.Files
$plan['next'] = "Open the app and verify it still sees its data. Only after the user confirms, run remove-bak.ps1 to delete: $bak"

if (-not $plan['ok']) {
    $plan['error'] = "Link exists but content through the link does not match ($($linkStat.Files) vs $($postDst.Files) files). Inspect $Source manually."
    Write-Result $plan 15
}

Write-Result $plan 0
