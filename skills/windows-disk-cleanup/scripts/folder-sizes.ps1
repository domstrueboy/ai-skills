<#
.SYNOPSIS
  Read-only. Sizes of the direct subfolders of -Path, biggest first.
  With -Files: the biggest single files anywhere under -Path instead.

.EXAMPLE
  folder-sizes.ps1 -Path "$env:LOCALAPPDATA\Google"
  folder-sizes.ps1 -Path 'C:\Program Files' -Top 25
  folder-sizes.ps1 -Path "$env:USERPROFILE" -Files -MinMB 500
#>
param(
    [Parameter(Mandatory = $true)][string]$Path,
    [int]$Top = 20,
    [switch]$Files,
    [int]$MinMB = 100
)

$ErrorActionPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'common.ps1')

if (-not (Test-Path -LiteralPath $Path)) { "Not found: $Path"; exit 1 }

if (-not $Files) {
    "-- Subfolders of $Path --"
    Out-Table (Get-ChildFolderSizes $Path | Sort-Object SizeGB -Descending | Select-Object -First $Top)
    exit 0
}

"-- Files of $MinMB MB or more under $Path --"
$min = [long]$MinMB * 1MB
$found = New-Object System.Collections.Generic.List[object]
$stack = New-Object 'System.Collections.Generic.Stack[System.IO.DirectoryInfo]'
$stack.Push([System.IO.DirectoryInfo]::new((Resolve-Path -LiteralPath $Path).ProviderPath))
while ($stack.Count -gt 0) {
    $dir = $stack.Pop()
    try {
        foreach ($item in $dir.EnumerateFileSystemInfos()) {
            if ($item -is [System.IO.DirectoryInfo]) {
                if (-not (Test-SkipDir $item)) { $stack.Push($item) }
            } elseif ($item.Length -ge $min -and (([int]$item.Attributes -band $CloudOnlyAttributes) -eq 0)) {
                $found.Add([pscustomobject]@{
                        SizeGB    = ConvertTo-GB $item.Length
                        Modified  = $item.LastWriteTime.ToString('yyyy-MM-dd')
                        File      = $item.FullName
                    })
            }
        }
    } catch { }
}
if ($found.Count -eq 0) { "None." } else { Out-Table ($found | Sort-Object SizeGB -Descending | Select-Object -First $Top) }
