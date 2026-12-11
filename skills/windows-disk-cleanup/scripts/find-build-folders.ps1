<#
.SYNOPSIS
  Read-only. Finds regenerable build/dependency folders (node_modules, target,
  .venv, ...) under a code folder and lists the big ones, biggest first.
  Does not look inside a match, and never descends into .git.

.PARAMETER Path
  The folder that holds the user's projects. Ask the user, or try the usual
  places: ~\source\repos, ~\projects, ~\repos, ~\dev, ~\code, ~\Documents\GitHub.
  Don't point it at the whole profile: AppData has many unrelated "bin"/"build" folders.

.EXAMPLE
  find-build-folders.ps1 -Path "$env:USERPROFILE\source\repos"
#>
param(
    [Parameter(Mandatory = $true)][string]$Path,
    [string[]]$Names = @('node_modules', '.venv', 'venv', 'target', 'build', 'dist', 'obj', 'bin',
        '.next', '.nuxt', '.turbo', '.angular', '.parcel-cache', '.gradle', '.dart_tool', 'Pods'),
    [int]$MinMB = 50,
    [int]$Top = 40
)

$ErrorActionPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'common.ps1')

if (-not (Test-Path -LiteralPath $Path)) { "Not found: $Path"; exit 1 }

$min = [long]$MinMB * 1MB
$found = New-Object System.Collections.Generic.List[object]
$stack = New-Object 'System.Collections.Generic.Stack[System.IO.DirectoryInfo]'
$stack.Push([System.IO.DirectoryInfo]::new((Resolve-Path -LiteralPath $Path).ProviderPath))
while ($stack.Count -gt 0) {
    $dir = $stack.Pop()
    try {
        foreach ($sub in $dir.EnumerateDirectories()) {
            if ($sub.Name -eq '.git' -or (Test-SkipDir $sub)) { continue }
            if ($Names -contains $sub.Name) {
                $size = Get-DirSize $sub.FullName
                if ($size -ge $min) {
                    $found.Add([pscustomobject]@{
                            SizeGB   = ConvertTo-GB $size
                            Modified = $sub.LastWriteTime.ToString('yyyy-MM-dd')
                            Folder   = $sub.FullName
                        })
                }
            } else {
                $stack.Push($sub)
            }
        }
    } catch { }
}

"-- Build/dependency folders of $MinMB MB or more under $Path --"
if ($found.Count -eq 0) { "None." } else {
    Out-Table ($found | Sort-Object SizeGB -Descending | Select-Object -First $Top)
    "Total: $(ConvertTo-GB (($found | Measure-Object -Property SizeGB -Sum).Sum * 1GB)) GB in $($found.Count) folders."
    "'bin', 'build', 'dist' and 'target' are usually build output, but check that they are not source folders before deleting."
}
