# Shared helpers, dot-sourced by the other scripts. Not meant to be run on its own.
# Everything here is read-only.

$CloudOnlyAttributes = 0x1000 -bor 0x40000 -bor 0x400000   # Offline, RecallOnOpen, RecallOnDataAccess

function Test-SkipDir([System.IO.FileSystemInfo]$Item) {
    # Junctions and symlinks point at folders that are counted elsewhere (or loop back).
    (([int]$Item.Attributes -band 0x400) -ne 0) -and ($Item.LinkType -in 'Junction', 'SymbolicLink')
}

function Get-DirSize([string]$Path) {
    # Total bytes of all files under $Path. Skips junctions/symlinks and cloud-only
    # placeholder files (OneDrive "online-only"), which take no local space.
    # Folders it may not read are skipped silently, so without admin rights
    # system folders can come out smaller than they are.
    $total = [long]0
    $stack = New-Object 'System.Collections.Generic.Stack[System.IO.DirectoryInfo]'
    try { $stack.Push([System.IO.DirectoryInfo]::new($Path)) } catch { return [long]0 }
    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        try {
            foreach ($item in $dir.EnumerateFileSystemInfos()) {
                if ($item -is [System.IO.DirectoryInfo]) {
                    if (-not (Test-SkipDir $item)) { $stack.Push($item) }
                } elseif (([int]$item.Attributes -band $CloudOnlyAttributes) -eq 0) {
                    $total += $item.Length
                }
            }
        } catch { }
    }
    $total
}

function ConvertTo-GB([long]$Bytes) { [math]::Round($Bytes / 1GB, 2) }

function Get-ChildFolderSizes([string]$Path, [string[]]$Exclude = @()) {
    # One row per direct subfolder of $Path, plus one row for loose files at that level.
    $rows = New-Object System.Collections.Generic.List[object]
    $dirs = Get-ChildItem -LiteralPath $Path -Directory -Force -ErrorAction SilentlyContinue
    foreach ($d in $dirs) {
        if ($Exclude -contains $d.Name) { continue }
        if (Test-SkipDir $d) { continue }
        $rows.Add([pscustomobject]@{ Folder = $d.Name; SizeGB = ConvertTo-GB (Get-DirSize $d.FullName) })
    }
    $loose = (Get-ChildItem -LiteralPath $Path -File -Force -ErrorAction SilentlyContinue |
        Measure-Object -Property Length -Sum).Sum
    if ($loose) { $rows.Add([pscustomobject]@{ Folder = '(files directly here)'; SizeGB = ConvertTo-GB $loose }) }
    $rows
}

function Test-IsAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Out-Table($Rows) {
    # Wide output so nothing gets cut off when called from bash/WSL.
    ($Rows | Format-Table -AutoSize | Out-String -Width 300).Trim() + "`n"
}
