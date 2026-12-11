<#
.SYNOPSIS
  Read-only disk space report: drives, known cleanup targets, big system files,
  WSL/Docker virtual disks, and the biggest folders in the user profile.
  It deletes nothing.

.PARAMETER Top
  Rows to show in each "biggest folders" table. Default 15.

.PARAMETER SkipFolderScan
  Skip the profile folder scan (the slow part, usually 1-5 minutes).
#>
param(
    [int]$Top = 15,
    [switch]$SkipFolderScan
)

$ErrorActionPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'common.ps1')
$started = Get-Date

$L = $env:LOCALAPPDATA
$U = $env:USERPROFILE
$W = $env:windir
$PD = $env:ProgramData
$SD = $env:SystemDrive
$isAdmin = Test-IsAdmin

"== Disk space report  ($(Get-Date -Format 'yyyy-MM-dd HH:mm'), admin: $isAdmin) =="

# --- 1. Drives -------------------------------------------------------------
"`n-- Drives --"
$drives = Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | ForEach-Object {
    [pscustomobject]@{
        Drive   = $_.DeviceID
        SizeGB  = ConvertTo-GB $_.Size
        FreeGB  = ConvertTo-GB $_.FreeSpace
        FreePct = if ($_.Size) { [math]::Round(100 * $_.FreeSpace / $_.Size) } else { 0 }
    }
}
Out-Table $drives

# --- 2. Known cleanup targets ----------------------------------------------
# Tier: SAFE  = cache, fine to clear once the user OKs the batch
#       TOOL  = cache, clear it with the owning tool's own command
#       ASK   = may hold user data or slow downloads, ask about each one
#       ADMIN = needs the elevated cleanup step
"-- Known cleanup targets (only the ones that exist) --"
$downloads = (New-Object -ComObject Shell.Application).NameSpace('shell:Downloads').Self.Path
if (-not $downloads) { $downloads = "$U\Downloads" }

$known = @(
    @('User Temp', $env:TEMP, 'SAFE'),
    @('Crash dumps', "$L\CrashDumps", 'SAFE'),
    @('npm cache', "$L\npm-cache", 'TOOL'),
    @('pnpm store', "$L\pnpm\store", 'TOOL'),
    @('Yarn cache', "$L\Yarn\Cache", 'TOOL'),
    @('pip cache', "$L\pip\Cache", 'TOOL'),
    @('uv cache', "$L\uv\cache", 'TOOL'),
    @('NuGet packages', "$U\.nuget\packages", 'TOOL'),
    @('Go build cache', "$L\go-build", 'TOOL'),
    @('Gradle caches', "$U\.gradle\caches", 'ASK'),
    @('Maven repository', "$U\.m2\repository", 'ASK'),
    @('Cargo registry', "$U\.cargo\registry", 'ASK'),
    @('Android emulators (AVD)', "$U\.android\avd", 'ASK'),
    @('Android SDK', "$L\Android\Sdk", 'ASK'),
    @('Downloads', $downloads, 'ASK'),
    @('Recycle Bin', "$SD\`$Recycle.Bin", 'ASK'),
    @('Windows Temp', "$W\Temp", 'ADMIN'),
    @('Windows Update downloads', "$W\SoftwareDistribution\Download", 'ADMIN'),
    @('Error reports (WER)', "$PD\Microsoft\Windows\WER", 'ADMIN'),
    @('Kernel minidumps', "$W\Minidump", 'ADMIN'),
    @('Previous Windows (Windows.old)', "$SD\Windows.old", 'ADMIN')
)
$knownRows = foreach ($k in $known) {
    if (-not (Test-Path -LiteralPath $k[1])) { continue }
    [pscustomobject]@{ Item = $k[0]; Tier = $k[2]; SizeGB = ConvertTo-GB (Get-DirSize $k[1]); Path = $k[1] }
}
Out-Table ($knownRows | Sort-Object SizeGB -Descending)
if (-not $isAdmin) { "(Not running as admin: ADMIN and Recycle Bin rows may be smaller than they really are.)`n" }

# --- 3. Big system files ---------------------------------------------------
"-- Big system files on $SD --"
$sysFiles = @(Get-ChildItem -LiteralPath "$SD\" -File -Force |
        Where-Object { $_.Name -in 'hiberfil.sys', 'pagefile.sys', 'swapfile.sys' })
$sysFiles += @(Get-ChildItem -LiteralPath "$W\MEMORY.DMP" -File -Force)
Out-Table ($sysFiles | Where-Object { $_ } | ForEach-Object {
        [pscustomobject]@{ File = $_.FullName; SizeGB = ConvertTo-GB $_.Length }
    })

# --- 4. WSL and Docker virtual disks ---------------------------------------
"-- WSL / Docker virtual disks (.vhdx) --"
$vhdx = @{}
Get-ChildItem 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss' | ForEach-Object {
    $p = Get-ItemProperty $_.PSPath
    if (-not $p.BasePath) { return }
    $base = $p.BasePath -replace '^\\\\\?\\', ''
    $file = if ($p.VhdFileName) { $p.VhdFileName } else { 'ext4.vhdx' }
    $full = Join-Path $base $file
    if (Test-Path -LiteralPath $full) { $vhdx[$full] = "WSL distro '$($p.DistributionName)'" }
}
foreach ($root in "$L\Docker\wsl", "$L\wsl") {
    Get-ChildItem -LiteralPath $root -Recurse -Depth 3 -Filter '*.vhdx' -File -Force | ForEach-Object {
        if (-not $vhdx.ContainsKey($_.FullName)) {
            $vhdx[$_.FullName] = if ($root -like '*Docker*') { 'Docker Desktop' } else { 'WSL' }
        }
    }
}
if ($vhdx.Count -eq 0) {
    "None found (no WSL distros or Docker Desktop).`n"
} else {
    Out-Table ($vhdx.GetEnumerator() | ForEach-Object {
            [pscustomobject]@{ Owner = $_.Value; SizeGB = ConvertTo-GB (Get-Item -LiteralPath $_.Key -Force).Length; Path = $_.Key }
        } | Sort-Object SizeGB -Descending)
    "A .vhdx grows but never shrinks on its own. Compare it with the space used inside (see the skill's WSL section).`n"
}

# --- 5. Biggest folders in the profile -------------------------------------
if ($SkipFolderScan) {
    "Folder scan skipped (-SkipFolderScan)."
} else {
    $local = Get-ChildFolderSizes "$U\AppData\Local"
    $roaming = Get-ChildFolderSizes "$U\AppData\Roaming"
    $profileRows = @(Get-ChildFolderSizes $U -Exclude 'AppData')
    $appDataBytes = (Get-DirSize "$U\AppData")
    $profileRows += [pscustomobject]@{ Folder = 'AppData (total, broken down below)'; SizeGB = ConvertTo-GB $appDataBytes }

    "-- Biggest folders in $U --"
    Out-Table ($profileRows | Sort-Object SizeGB -Descending | Select-Object -First $Top)
    "-- Biggest folders in AppData\Local --"
    Out-Table ($local | Sort-Object SizeGB -Descending | Select-Object -First $Top)
    "-- Biggest folders in AppData\Roaming --"
    Out-Table ($roaming | Sort-Object SizeGB -Descending | Select-Object -First $Top)
    "Drill into anything big with folder-sizes.ps1 -Path '<folder>'."
}

"`nDone in $([math]::Round(((Get-Date) - $started).TotalSeconds)) s."
