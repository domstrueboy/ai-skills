<#
.SYNOPSIS
  Read-only. Which Windows processes use the CPU right now: samples every
  process's CPU time twice, a few seconds apart, and shows the busiest ones,
  plus overall CPU load and free memory.
  Works on any Windows display language (Get-Counter needs the counter names
  in the system language, so it fails on non-English Windows).

.EXAMPLE
  cpu-top.ps1
  cpu-top.ps1 -Seconds 10 -Top 25
#>
param(
    [int]$Seconds = 3,
    [int]$Top = 15
)

$ErrorActionPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'common.ps1')

$cores = [Environment]::ProcessorCount
$before = @{}
Get-Process | ForEach-Object { if ($null -ne $_.CPU) { $before[$_.Id] = $_.CPU } }
Start-Sleep -Seconds $Seconds
$after = Get-Process

$rows = foreach ($p in $after) {
    if ($null -eq $p.CPU -or -not $before.ContainsKey($p.Id)) { continue }
    [pscustomobject]@{
        CPUpct = [math]::Round(($p.CPU - $before[$p.Id]) / $Seconds / $cores * 100, 1)
        MemMB  = [math]::Round($p.WorkingSet64 / 1MB)
        Id     = $p.Id
        Name   = $p.ProcessName
    }
}

$load = (Get-CimInstance Win32_Processor | Measure-Object -Property LoadPercentage -Average).Average
$os = Get-CimInstance Win32_OperatingSystem
"Overall CPU load: $load %   Cores: $cores"
"RAM: $(ConvertTo-GB ($os.FreePhysicalMemory * 1KB)) GB free of $(ConvertTo-GB ($os.TotalVisibleMemorySize * 1KB)) GB"
""
"Busiest processes over $Seconds s (CPUpct = share of the whole CPU):"
Out-Table ($rows | Sort-Object CPUpct -Descending | Select-Object -First $Top)

$hidden = $after | Where-Object { $null -eq $_.CPU -and $_.ProcessName -match '^(vmmem|vmmemWSL|MsMpEng|MsSense|System|Memory Compression)$' } |
    Select-Object -ExpandProperty ProcessName -Unique
if ($hidden) {
    "CPU not readable without admin rights for: $($hidden -join ', ')."
    "vmmem/vmmemWSL = WSL or other VMs (check inside them); MsMpEng = Defender antivirus."
}
