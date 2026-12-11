---
name: disk-cleanup
description: >-
  Check and reclaim disk space on this dev laptop (Windows host + WSL2 Ubuntu,
  accessed via /mnt/c). Covers Docker data and WSL vhdx bloat, npm/build
  caches, Windows Temp, a generic top-folder size scan that catches whatever
  app (an IDE, a browser, anything) is currently the biggest offender, and
  how to uninstall apps safely when the user asks. Also covers performance:
  finding what keeps the CPU busy while the laptop is idle (crash-looping
  Docker containers, Windows and WSL processes) and the WSL memory settings.
  Use when the user asks about freeing disk space, low storage warnings,
  "where did my space go", a slow laptop, loud fans, or high CPU while idle.
---

# Disk cleanup and performance (Windows + WSL2 dev laptop)

Machine context: Windows host, primary drive `C:`, user profile
`C:\Users\<you>`. Working environment is WSL2 Ubuntu, reached from here
via `/mnt/c/Users/<you>/...`. Windows-side commands run via
`powershell.exe -NoProfile -Command "..."` from Bash (interop works).

`<you>` below is the Windows user name. Find it first with
`powershell.exe -NoProfile -Command '$env:USERNAME'` and substitute it into
every path before running a command (diskpart needs a literal path anyway).

This skill is meant to be run periodically (whenever space is tight), not
just once. It has two parts: (1) recurring checks for things that reliably
regrow over time, and (2) a generic scan that catches *whatever's* currently
bloated without needing per-app knowledge baked in.

Always start and end with a free-space check so progress is visible:
```powershell
Get-PSDrive C | Select-Object @{N='FreeGB';E={[math]::Round($_.Free/1GB,2)}}
```
If Windows interop is timing out (see below), `df -h /mnt/c` from WSL gives
the same number.

## 1. Docker + WSL vhdx bloat (recurring — check this every time)

Docker runs as **native Docker Engine inside the WSL Ubuntu distro** (Docker
Desktop was removed in November 2026). Its images, layers, volumes and build
cache live in `/var/lib/docker` inside Ubuntu, so they count toward the
Ubuntu distro's `ext4.vhdx`, together with everything else in WSL. That
vhdx grows but never auto-shrinks, even after deleting images, volumes or
files. This is the one thing on this machine that reliably refills over
normal dev use (pulling/building images, package installs, caches), so
check it every pass.

Compare what WSL actually uses against the vhdx file size:
```bash
docker system df    # images / containers / volumes / build cache, with RECLAIMABLE
df -h /             # total used in the Ubuntu filesystem
```
```powershell
Get-ChildItem 'C:\Users\<you>\AppData\Local\wsl' -Recurse -Filter '*.vhdx' -ErrorAction SilentlyContinue |
  Select-Object FullName, @{N='SizeGB';E={[math]::Round($_.Length/1GB,2)}}
```
Known paths on this machine:
- `C:\Users\<you>\AppData\Local\wsl\{...}\ext4.vhdx` — the Ubuntu distro, including all Docker data.
- `C:\Users\<you>\AppData\Local\Temp\{GUID}\swap.vhdx` — WSL's live swap file. It's locked while WSL runs and recreated small on restart, so ignore it.

### Free space inside WSL first

Anything freed inside WSL only reaches Windows after compaction (below), so
do this before handing out the compaction steps:
- `docker builder prune -f` — unused build cache. Safe to clear; the next build is just slower.
- Images: compare `docker images` with `docker ps -a`. Images of projects
  that aren't running (other backends, for example) can be removed with
  `docker rmi` **after asking the user**. Keep in mind:
  - backend images rebuild from their repo, but the build needs the company
    VPN (private GitLab dependencies);
  - `minio/minio` can no longer be pulled from Docker Hub, so never remove
    that image.
- WSL caches: `du -sh ~/.npm ~/.cache/* ~/.local/share/pnpm | sort -h`.
  `pnpm store prune` removes only packages no project references.

Before suggesting `docker system prune -a --volumes`: check `docker ps -a`
first — containers "Up" and in active use should not be pruned. Only remove
dangling images / stopped containers / volumes with no links, and **ask the
user before removing any volume** (it may hold real database data from
another project — don't assume it's disposable).

### Compaction (the user runs it)

If the vhdx is much bigger than what `df -h /` justifies, it needs manual
compaction. **This cannot be run from inside this session** —
`wsl --shutdown` kills the WSL instance this tool is running in. Give the
user these exact steps to run themselves in a plain Windows PowerShell
window (not WSL) when they're ready to close things out:

```powershell
wsl --shutdown
diskpart
```
then inside diskpart:
```
select vdisk file="C:\Users\<you>\AppData\Local\wsl\{...}\ext4.vhdx"
attach vdisk readonly
compact vdisk
detach vdisk
exit
```
After WSL starts again, dockerd comes back by itself (systemd), but compose
stacks may not: check `docker ps` and run `docker compose up -d` in the
backend repo the user is working on.

Note: this machine's WSL version has sparse VHD (auto-shrink) support, but
it's disabled by Microsoft by default due to a known corruption risk. Do
**not** suggest `--set-sparse --allow-unsafe` — periodic manual compaction is
the safe path here. Don't re-suggest sparse mode unless the user asks again.

## 2. Safe, low-risk caches (recurring, fine to clear proactively)

These regrow from normal work and cost nothing to clear:
```bash
npm cache clean --force          # ~/.npm — safe, just re-downloads on install
```
```powershell
Remove-Item -Path 'C:\Users\<you>\AppData\Local\Temp\*' -Recurse -Force -ErrorAction SilentlyContinue
```
(Temp will report some files still in use / locked — that's normal, skip them.)

After a big Temp cleanup, Windows interop can start timing out
(`UtilAcceptVsock: accept4 failed 110` on every `powershell.exe`/`cmd.exe`
call). It clears after the user's next `wsl --shutdown`; meanwhile use
`df -h /mnt/c` and plain file access through `/mnt/c`.

Old Windows update files: ask the user to run, in an **admin** PowerShell,
`dism /online /cleanup-image /startcomponentcleanup` (usually 1–5 GB).

## 3. Generic "what's big right now" scan (run every time — catches anything)

Don't hardcode per-app checks for things like Android Studio, Visual Studio,
Claude Desktop, browsers, etc. — those come and go, get reinstalled, or
change size unpredictably. Instead, always run this scan to find whatever is
currently the biggest thing, and investigate whatever surfaces on the spot:

```powershell
Get-ChildItem 'C:\Users\<you>\AppData\Local' -Directory -Force -ErrorAction SilentlyContinue |
  ForEach-Object {
    $size = (Get-ChildItem $_.FullName -Recurse -Force -File -ErrorAction SilentlyContinue |
      Measure-Object -Property Length -Sum).Sum
    [PSCustomObject]@{Name=$_.Name; SizeGB=[math]::Round($size/1GB,2)}
  } | Sort-Object SizeGB -Descending | Select-Object -First 15 | Format-Table -AutoSize
```
(`-File` keeps `Measure-Object` from erroring on folders that hold no files.)
Repeat with `Roaming` instead of `Local`, with `C:\Users\<you>` itself (top
level: Downloads, Documents, Desktop, `projects`, `.cargo`, `.rustup`,
etc.), and with `C:\Program Files`, `C:\Program Files (x86)` and `C:\` to
widen the scan.

If a folder looks surprisingly big, drill into it to find the actual large
file(s) before deciding what to do:
```powershell
Get-ChildItem '<folder>' -Recurse -Force -ErrorAction SilentlyContinue |
  Sort-Object Length -Descending | Select-Object -First 20 FullName,
  @{N='SizeGB';E={[math]::Round($_.Length/1GB,2)}}
```
Then reason about it case by case: is it a cache/vhdx/log (safe to clear or
compact), build output in a project (`target/`, `node_modules` — it can be
regenerated, but ask, because rebuilding takes time), a real data store
(ask before touching), or an app the user no longer uses (ask before
uninstalling)? Don't assume — the whole point of this generic pass is that
the offender changes over time.

## 4. Uninstalling apps (only when the user asks for it)

List installed apps with their sizes and uninstall commands from the
registry, so the user can choose:
```powershell
$p='HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*','HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*','HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
Get-ItemProperty $p -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -and -not $_.SystemComponent } |
  Select-Object DisplayName, @{N='MB';E={[math]::Round($_.EstimatedSize/1024)}}, InstallDate, UninstallString |
  Sort-Object MB -Descending
```

How to run uninstalls that need admin rights:
- Put them all in one script under `C:\Users\<you>\AppData\Local\Temp`,
  logging with `Start-Transcript` and ending with a marker line such as
  `ALL DONE`. Launch it with
  `Start-Process powershell.exe -Verb RunAs -ArgumentList '-NoProfile -ExecutionPolicy Bypass -File <script>'`.
  That's a single UAC prompt for the user to approve. Then wait for the
  marker from a background Bash loop. The transcript is UTF-8, so a plain
  `grep` works.
- Start each uninstaller with `$p = Start-Process ... -PassThru; $p.WaitForExit()`,
  **not** `Start-Process -Wait`. `-Wait` also waits for detached child
  processes, and it hung forever after the Office Click-to-Run uninstall.
- Visual Studio's `setup.exe uninstall --installPath ... --quiet` returns
  exit code 0 right away and keeps working in the background. A second
  uninstall started while it's busy is silently skipped. Run one at a time,
  wait until no `setup` process is left, and check the result with
  `vswhere.exe -all -products * -property installationPath`.
- Uninstallers can report success and still fail. Always check afterwards
  that the registry entry and the install folder are gone; if not, read the
  uninstaller's own log.
- Before removing a compiler toolchain, check what the user's projects
  actually build with. Rust (`*-pc-windows-msvc`) needs one Visual Studio
  install with MSVC (`VC.Tools.x86.x64`) and a Windows SDK; LLVM is needed
  for crates that use `bindgen`. Afterwards, build a hello-world crate to
  confirm the toolchain still works.
- Never remove device-management agents (Intune and the like). They belong
  to the employer, not the user.

## 5. Performance: fans loud, laptop busy while idle

Use this when the user says the laptop is slow, hot or noisy while they
aren't doing anything. Look at both sides, WSL and Windows, before guessing.

### Find what's using the CPU

WSL side:
```bash
uptime; free -h
ps -eo pid,%cpu,%mem,etime,args --sort=-%cpu | head -20 | cut -c1-200
docker ps -a --format 'table {{.Names}}\t{{.Status}}'
docker stats --no-stream
```
A process with a very short `etime` (a few seconds) and high CPU is
suspicious: something keeps starting it again.

Windows side: `Get-Counter` doesn't work on this machine, because the
performance counter names are translated (Russian Windows). Sample
`Get-Process` CPU time twice instead:
```powershell
$a = Get-Process | Select-Object Id,CPU; Start-Sleep 3
$n = [Environment]::ProcessorCount
Get-Process | ForEach-Object { $p=$_; $o=$a | Where-Object Id -eq $p.Id
  if ($o -and $p.CPU) { [pscustomobject]@{Name=$p.ProcessName; Id=$p.Id
    CPUpct=[math]::Round(($p.CPU-$o.CPU)/3/$n*100,1); MemMB=[math]::Round($p.WorkingSet64/1MB)} } } |
  Sort-Object CPUpct -Descending | Select-Object -First 15 | Format-Table -AutoSize
```
Protected processes (`vmmem`/`vmmemWSL`, `MsMpEng`) don't show their CPU to
a non-admin shell, so they're missing from this list. WSL's own load shows
up in the WSL-side check instead.

Right after WSL starts, the VS Code server and its language servers index
for a few minutes at 10–20% CPU. That's normal and settles by itself.

### Crash-looping Docker containers (the usual cause)

A container with restart policy `on-failure`, `always` or `unless-stopped`
starts again whenever dockerd starts, that is, at every WSL boot. If the
services it depends on (Redis/valkey, Postgres) are stopped, it crashes on
startup and Docker restarts it forever, about once a minute at most. Each
start uses 100% of a core while Python loads. This has happened on this
machine with a backend's celery beat container.

Check every container's restart policy, and the restart count and logs of
a suspect:
```bash
docker ps -aq | xargs docker inspect --format '{{.Name}} {{.HostConfig.RestartPolicy.Name}}'
docker inspect <name> --format 'restarts={{.RestartCount}} started={{.State.StartedAt}}'
docker logs --tail 30 <name>
```
Fix, **after the user agrees**:
```bash
docker update --restart=no <name> && docker stop <name>
```
This changes only the local container, not the repo's compose file.
`docker compose up` still starts the stack as before. After the first fix
(December 2026), every container on this machine was set to `restart=no`,
so if one is looping again, it was recreated from a compose file that sets
a restart policy.

Tell the user that running `docker compose stop` in a backend repo before
shutting down also keeps containers from starting at boot.

### WSL memory: `.wslconfig`

`C:\Users\<you>\.wslconfig` exists since December 2026:
```ini
[wsl2]
memory=6GB

[experimental]
autoMemoryReclaim=dropcache
```
Without it, WSL may use half of the laptop's 16 GB. `dropcache` returns
WSL's cached memory to Windows when WSL is idle. Changes apply only after
`wsl --shutdown`, which the user runs (see Ground rules). If Docker builds
or a big test run run out of memory, raise `memory=` to `8GB`. Read the
file before changing it. Don't overwrite it.

### Antivirus exclusion for the WSL disk: not possible here

A Windows Defender exclusion for the WSL disk folder
(`C:\Users\<you>\AppData\Local\wsl\{...}`) is a common tip for faster
installs and builds. On this laptop Defender is managed by the employer's
IT through central policy (SCCM): `Add-MpPreference` in an admin prompt was
accepted, but the exclusion never appeared in the list. Don't retry it, and
don't try to get around the policy. If the user wants the exclusion, they
have to ask IT.

## Ground rules

- Never delete anything that holds user data (Docker volumes, Downloads
  contents, project files) without asking first — caches and vhdx slack are
  fair game to clean proactively, data is not.
- Don't run `wsl --shutdown` or anything that would kill this session's own
  WSL instance — hand those steps to the user to run themselves.
- Claude Code's safety check blocks `rm -rf` on top-level drive folders
  (such as `/mnt/c/Docker`). Don't try to get around it; give the user the
  PowerShell `Remove-Item` command to run instead.
- Report a before/after free-space number so the win is concrete.
- Stop or reconfigure containers and processes only after the user agrees,
  and never kill Windows processes that belong to device management or
  security software.
