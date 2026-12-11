<#
.SYNOPSIS
  Read-only. Installed desktop apps from the registry, biggest first.
  With -Name: full details, including the uninstall commands, for matching apps.
  Sizes come from the installer and are often missing or wrong; measure the
  install folder with folder-sizes.ps1 when it matters.

.EXAMPLE
  installed-apps.ps1
  installed-apps.ps1 -Name '*Visual Studio*'
#>
param(
    [int]$Top = 50,
    [string]$Name
)

$ErrorActionPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'common.ps1')

$keys = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'

$apps = Get-ItemProperty $keys | Where-Object { $_.DisplayName -and -not $_.SystemComponent -and -not $_.ParentKeyName }

if ($Name) {
    $apps | Where-Object { $_.DisplayName -like $Name } |
        Select-Object DisplayName, DisplayVersion, Publisher, InstallDate, InstallLocation,
        @{N = 'SizeMB'; E = { [math]::Round($_.EstimatedSize / 1024) } },
        UninstallString, QuietUninstallString, PSPath |
        Format-List | Out-String -Width 300
    exit 0
}

Out-Table ($apps | Sort-Object DisplayName -Unique | ForEach-Object {
        [pscustomobject]@{
            SizeMB    = [math]::Round($_.EstimatedSize / 1024)
            Installed = $_.InstallDate
            Name      = $_.DisplayName
            Publisher = $_.Publisher
        }
    } | Sort-Object SizeMB -Descending | Select-Object -First $Top)
"Store apps are not listed here: Settings > Apps > Installed apps, or Get-AppxPackage."
