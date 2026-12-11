---
name: windows-disk-cleanup
description: >-
  Find and free disk space on any Windows 10/11 computer: measure first, show
  the user what is taking space, then clear caches, temp files, Windows update
  leftovers, developer caches and build folders, WSL/Docker virtual disks,
  and (only on request) uninstall big apps. Read-only scan scripts included.
  Works whether the agent's shell is PowerShell, cmd, Git Bash or WSL. Also
  finds what keeps the computer busy while idle (Windows processes, WSL,
  crash-looping Docker containers, startup apps) and tunes WSL memory. Use
  when the user asks to free disk space, says the disk/C: drive is full or
  low, sees a low storage warning, asks "where did my space go", or says the
  computer is slow, hot, has loud fans or high CPU while they do nothing.
---

# Windows disk cleanup and performance

For a slow, hot or noisy computer rather than a full disk, go straight to
section 9.

The workflow is always the same: **measure → report → agree on a plan →
clean → measure again**. Caches and temp files can be cleared once the user
agrees. Anything that might be the user's data (downloads, documents,
databases, Docker volumes, project folders) needs the user's explicit
approval for that specific item. When unsure what something is, ask.

This skill can be run whenever space is low, not just once. What fills the
disk changes over time, so the generic scan (step 1 and section 6) matters more
than any fixed list.

## 0. How to run PowerShell from your shell

All commands below are Windows PowerShell 5.1 (built into Windows). Find out
which shell you are in, then run them like this:

| Your shell | Run a command | Run a script from `scripts/` |
|---|---|---|
| PowerShell | as is | `& '<skill>\scripts\disk-report.ps1'` (if blocked: `powershell -NoProfile -ExecutionPolicy Bypass -File ...`) |
| cmd | `powershell -NoProfile -Command "..."` | `powershell -NoProfile -ExecutionPolicy Bypass -File "<skill>\scripts\disk-report.ps1"` |
| Git Bash | `powershell.exe -NoProfile -Command '...'` | `powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w <skill>/scripts/disk-report.ps1)"` |
| WSL (Linux) | `powershell.exe -NoProfile -Command '...'` | `powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$(wslpath -w <skill>/scripts/disk-report.ps1)"` |

`<skill>` is the folder this SKILL.md is in. From bash, wrap PowerShell code in
**single quotes** so bash doesn't expand `$env:...`. For anything longer than
one line, write a `.ps1` file to `$env:TEMP` and run it with `-File`. That
avoids quoting bugs. Delete the file afterwards.

If running a script from the skill folder fails (for example the folder is on
a network or `\\wsl$` path), copy the `scripts` folder to `$env:TEMP` and run
it from there.

Inside WSL, `/mnt/c/...` is the Windows `C:\...`.

## 1. Measure (read-only)

Run the report. It deletes nothing and takes about 1–5 minutes:

```
scripts\disk-report.ps1            # full report
scripts\disk-report.ps1 -SkipFolderScan   # quick: everything except the folder scan
```

It prints:
1. **Drives**: size and free space. Write down the free space of the system
   drive (usually `C:`). This is your "before" number.
2. **Known cleanup targets** that exist on this computer, with a **Tier**:
   - `SAFE`: temp and crash-dump files. Fine to clear once the user OKs the batch.
   - `TOOL`: a package-manager cache. Clear it with the tool's own command (section 3).
   - `ASK`: could be the user's data, or costly to download again. Ask about each one.
   - `ADMIN`: needs an elevated (administrator) step (section 4).
3. **Big system files**: `hiberfil.sys`, `pagefile.sys`, `MEMORY.DMP` (section 4).
4. **WSL / Docker virtual disks** (`.vhdx`), if any (section 5).
5. **Biggest folders** in the user profile, `AppData\Local` and `AppData\Roaming`.

Without admin rights, system folders may show smaller than they are. That is
expected, not an error.

Then look wider and drill into anything surprisingly big (details in section 6):

```
scripts\folder-sizes.ps1 -Path 'C:\'                  # top level of the drive
scripts\folder-sizes.ps1 -Path 'C:\Program Files'
scripts\folder-sizes.ps1 -Path "$env:LOCALAPPDATA\<BigFolder>"
scripts\folder-sizes.ps1 -Path "$env:USERPROFILE" -Files -MinMB 500   # biggest single files
```

## 2. Show the user a plan and get approval

Don't delete anything yet. Show one short table, biggest first:

| What | Size | What it is | Proposed action | Risk |
|---|---|---|---|---|
| User Temp | 6.0 GB | temporary files | clear | none |
| `ext4.vhdx` (WSL) | 30.7 GB | Linux disk, ~12 GB used inside | compact (you run it) | none, closes WSL |
| Downloads | 2.6 GB | your files | you decide what to delete | data |

Then ask: "OK to clear the safe items? And which of the others?" Do only what
the user approved.

## 3. Safe cleanups (after the user OKs them)

**Temp and crash dumps.** Files in use are skipped; errors about locked files are normal:
```powershell
Remove-Item "$env:TEMP\*" -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item "$env:LOCALAPPDATA\CrashDumps\*" -Force -ErrorAction SilentlyContinue
```

**Package-manager caches.** Use each tool's own command, and only for tools that
are installed (check with `Get-Command <tool>`). They download things again later
when needed, so the only cost is a slower next install or build:

| Tool | Command |
|---|---|
| npm | `npm cache clean --force` |
| pnpm | `pnpm store prune` (removes only packages no project uses) |
| Yarn | `yarn cache clean` |
| pip | `pip cache purge` |
| uv | `uv cache clean` |
| NuGet / .NET | `dotnet nuget locals all --clear` |
| Go | `go clean -cache` |

Ask first about Gradle (`~\.gradle\caches`), Maven (`~\.m2\repository`), Cargo
(`~\.cargo\registry`), and the Android SDK and emulators (`~\.android\avd`).
They are caches too, but getting them back can take a long download, and for
the Android SDK and emulators a manual reinstall. For Gradle, stop the daemons first
(`gradle --stop` or `.\gradlew --stop` in a project).

**Recycle Bin** (ask: the user may want to restore something): `Clear-RecycleBin -Force`

**Browser caches.** Don't delete browser folders by hand while the browser is
running. Ask the user to clear cached images and files from the browser's settings.

**Downloads, Documents, Desktop.** Never delete these on your own. Show the
biggest files (`folder-sizes.ps1 -Path <folder> -Files -MinMB 100`) and let the
user choose. Old installers (`.exe`, `.msi`, `.iso`, `.zip`) are usually the
easy win.

## 4. Windows cleanups that need admin rights

Collect all approved admin steps into **one** script so the user approves a
single UAC prompt. Write it to `$env:TEMP\disk-cleanup-admin.ps1`:

```powershell
Start-Transcript "$env:TEMP\disk-cleanup-admin.log"
# --- only the steps the user approved ---
Remove-Item "$env:windir\Temp\*" -Recurse -Force -ErrorAction SilentlyContinue
Stop-Service wuauserv, bits -Force
Remove-Item "$env:windir\SoftwareDistribution\Download\*" -Recurse -Force -ErrorAction SilentlyContinue
Start-Service wuauserv, bits
Delete-DeliveryOptimizationCache -Force
Remove-Item "$env:ProgramData\Microsoft\Windows\WER\*" -Recurse -Force -ErrorAction SilentlyContinue
dism /Online /Cleanup-Image /StartComponentCleanup
# ---
Write-Output 'ALL DONE'
Stop-Transcript
```

Launch it elevated:
```powershell
Start-Process powershell.exe -Verb RunAs -ArgumentList '-NoProfile -ExecutionPolicy Bypass -File', "`"$env:TEMP\disk-cleanup-admin.ps1`""
```
Tell the user to approve the UAC prompt. The elevated window runs separately,
so wait until `ALL DONE` appears in the log (check every 30 s or so; DISM can
take 10+ minutes), then read the log for errors.

What each step is:
- **Windows Temp, Windows Update downloads, Delivery Optimization, error
  reports**: all regenerable. Safe.
- **DISM `/StartComponentCleanup`**: removes superseded Windows component
  versions (often 1–5 GB). Safe. Do **not** add `/ResetBase` unless the user
  agrees: after it, installed updates can no longer be uninstalled.
- **`Windows.old`** (previous Windows version, often 10–30 GB): after removing
  it, the user can't roll back to the previous Windows version. Ask, then tell the user to
  remove it via *Settings → System → Storage → Temporary files → Previous
  Windows installation(s)*. Don't delete the folder by hand.
- **`hiberfil.sys`** (hibernation file, ~40% of RAM): `powercfg /h off` deletes
  it but disables hibernate and Fast Startup. `powercfg /h /type reduced` keeps
  Fast Startup and shrinks it. Only with the user's approval. On laptops, the
  user may rely on hibernate.
- **`pagefile.sys`**: leave it alone. Windows manages it.
- **`MEMORY.DMP`, `Minidump`**: crash dumps. Safe to delete unless the user is
  investigating a crash.
- **System Restore points**: `vssadmin list shadowstorage` shows how much they
  use. If it's a lot, the user can lower the limit in *System Properties →
  System Protection*. Don't delete restore points yourself.

## 5. WSL and Docker (only if the report found `.vhdx` files)

A WSL distro (and Docker Desktop's data) lives in a `.vhdx` virtual disk file.
It **grows but never shrinks on its own**. Deleting files inside Linux frees
nothing on Windows until the disk is compacted. Two steps:

**a) Free space inside first.** In the distro (`wsl -d <name>` or the agent's own
WSL shell):
```bash
df -h /                        # space actually used inside
docker system df               # if Docker is installed: images, containers, volumes, build cache
docker builder prune -f        # build cache, safe
du -sh ~/.cache/* ~/.npm 2>/dev/null | sort -h | tail
```
- Remove unused **images** (`docker image prune -a` or `docker rmi <id>`) only
  after showing `docker images` and `docker ps -a` to the user. An image may
  be impossible to pull again (deleted upstream, private registry, needs VPN).
- **Never remove Docker volumes without explicit approval.** They often hold
  database data.
- Never prune while containers the user needs are running.

**b) Compact the `.vhdx`.** Worth it when the file is much bigger than `df -h /`
shows as used. This **shuts down all of WSL** (and Docker Desktop):
- If you, the agent, are running **inside WSL**, you cannot do this: it would
  kill your own session. Give the user the steps below to run in a Windows
  PowerShell window **as administrator**.
- If you run on Windows, still ask first: it closes every open WSL terminal
  and stops containers.

```powershell
wsl --shutdown        # Docker Desktop: quit it from the tray icon first
diskpart
```
then inside diskpart (use the exact path from the report):
```
select vdisk file="C:\Users\...\ext4.vhdx"
attach vdisk readonly
compact vdisk
detach vdisk
exit
```
If the `Optimize-VHD` cmdlet exists (Hyper-V installed, Windows Pro), this is a
one-liner alternative: `Optimize-VHD -Path '<vhdx>' -Mode Full`.

Afterwards, WSL starts again on the next `wsl` command. Containers started with
`docker compose` may need `docker compose up -d` again.

Don't suggest WSL's "sparse VHD" auto-shrink (`--set-sparse`). It's off by
default because of a known data-corruption risk. Manual compaction is the safe path.

The WSL swap file (`%TEMP%\<GUID>\swap.vhdx`) is in use while WSL runs and is
recreated on start. Ignore it.

## 6. Finding whatever else is big

Don't rely on a fixed list of apps. Look at what the scan shows on *this*
computer. Drill down until you reach the actual large files:

```
scripts\folder-sizes.ps1 -Path '<folder>'              # subfolders, biggest first
scripts\folder-sizes.ps1 -Path '<folder>' -Files       # biggest files (default 100 MB+)
scripts\find-build-folders.ps1 -Path '<code folder>'   # node_modules, target, .venv, bin, obj, dist, ...
```

For `find-build-folders.ps1`, ask the user where their code is, or try
`~\source\repos`, `~\projects`, `~\repos`, `~\dev`, `~\code`,
`~\Documents\GitHub`. Build folders can be regenerated, but rebuilding takes
time. Suggest them for projects not touched in months, and ask first.

Then decide case by case:

| It is… | Examples | Action |
|---|---|---|
| a cache or log | `...\Cache`, `Code Cache`, `GPUCache`, `logs`, `*.log`, `*.dmp` | clear when the app is closed, after the OK |
| an old app version left behind | IDE folders for versions no longer installed (e.g. `JetBrains\<Product><old year>`), old SDK versions | ask, then delete |
| build output or dependencies | `node_modules`, `target`, `.venv`, `obj`, `bin` | ask; regenerable |
| user data | chat/media folders (Telegram, WhatsApp), phone backups (`%APPDATA%\Apple Computer\MobileSync\Backup`), mail (`*.ost`, `*.pst`), game libraries, VM disks, databases | never delete; tell the user and let them decide |
| synced cloud folder (OneDrive etc.) | `~\OneDrive` | suggest "Free up space" (keeps files online-only) instead of deleting |
| an app the user no longer uses | anything in Program Files / `AppData\Local\Programs` | offer to uninstall (section 7) |

Never touch: `C:\Windows\Installer`, `C:\Windows\WinSxS` (use DISM only),
`C:\ProgramData\Package Cache` (needed to repair and uninstall apps), `System Volume
Information`, or anything under `C:\Windows` not named in this skill.

## 7. Uninstalling apps (only when the user asks)

```
scripts\installed-apps.ps1                    # biggest first (registry sizes, often missing)
scripts\installed-apps.ps1 -Name '*Zoom*'     # details + uninstall commands
```

- Let the user pick. Prefer *Settings → Apps → Installed apps* for a handful
  of apps; script it only for many apps or when asked.
- Admin uninstalls: put them all in one script and run it elevated with a
  transcript, as in section 4. Start each uninstaller with
  `$p = Start-Process <exe> -ArgumentList <args> -PassThru; $p.WaitForExit()`,
  **not** `Start-Process -Wait`. `-Wait` also waits for detached child
  processes and can hang forever (seen with Office).
- Some uninstallers (e.g. the Visual Studio Installer) return immediately and
  keep working in the background. Run those one at a time and wait until their
  process is gone before starting the next.
- Uninstallers can report success and still fail. Afterwards, check that the
  app disappeared from `installed-apps.ps1` and that its install folder is gone.
- Before removing compilers, SDKs or runtimes (Visual Studio Build Tools,
  Windows SDK, JDKs, Python, Node), check what the user's projects build with.
- On a work-managed computer, never remove security, VPN, device-management
  (Intune and the like) or driver software.

## 8. Finish

1. Measure again (`disk-report.ps1 -SkipFolderScan`, or the Drives section)
   and report **before → after** free space.
2. List what was cleaned and what is left for the user to do (vhdx compaction,
   `Windows.old`, files in Downloads, and so on).
3. Delete any temporary scripts or logs you created in `$env:TEMP`.

## 9. Slow, hot or loud while idle

The user says the fans are loud or the computer is busy while they aren't
doing anything. Find the cause before changing anything.

**a) What uses the CPU on Windows** (read-only, works on any display language):
```
scripts\cpu-top.ps1                 # 3-second sample, busiest processes first
scripts\cpu-top.ps1 -Seconds 10     # longer sample for spikes that come and go
```
Run it two or three times: a process that restarts every minute may be
missing from one sample. Without admin rights, the script can't read the CPU
of a few protected processes (it lists them). The most important one is
`vmmem`/`vmmemWSL`, which is WSL or another VM. If WSL is installed, check
inside it too (step b).

Usually temporary, so check again after 10–15 minutes before acting:
- right after boot or login: Windows Update (`TiWorker`, `TrustedInstaller`),
  search indexing (`SearchIndexer`), OneDrive sync, the antivirus scan
  (`MsMpEng`);
- an IDE, or the VS Code server in WSL, indexing a project for a few minutes
  after it opens.

**b) Inside WSL** (from the agent's WSL shell, or `wsl -e bash -c '...'`):
```bash
uptime; free -h
ps -eo pid,%cpu,%mem,etime,args --sort=-%cpu | head -20 | cut -c1-200
```
A busy process with a very short `etime` (a few seconds) keeps being started
again. In development setups that's often a Docker container.

**c) Crash-looping Docker containers.** A container with restart policy
`on-failure`, `always` or `unless-stopped` starts whenever Docker starts. If
something it needs is stopped (a database, Redis), it crashes during startup
and Docker restarts it again and again, about once a minute at most. Each
start can take a full CPU core. Check:
```bash
docker ps -a --format 'table {{.Names}}\t{{.Status}}'
docker stats --no-stream
docker ps -aq | xargs docker inspect --format '{{.Name}} {{.HostConfig.RestartPolicy.Name}} restarts={{.RestartCount}}'
docker logs --tail 30 <name>
```
Fix, **after the user agrees**:
```bash
docker update --restart=no <name> && docker stop <name>
```
This changes only the local container, not the project's compose file, and
`docker compose up` still works as before. Offer the same change for other
containers with a restart policy, so nothing starts on its own at boot.
Tell the user that running `docker compose stop` when they finish work also
prevents this.

**d) WSL memory (`%USERPROFILE%\.wslconfig`).** By default WSL (and Docker
Desktop, which runs in WSL) may use half of the RAM and keeps memory it used
for cache. If free RAM on Windows is low, suggest:
```ini
[wsl2]
# About 40% of RAM; raise it if builds run out of memory
memory=6GB

[experimental]
# Give cached memory back to Windows when WSL is idle
autoMemoryReclaim=dropcache
```
Read the file first if it exists, and add to it rather than overwrite it.
Changes apply only after `wsl --shutdown`. That closes all of WSL, so ask
first, and if you run inside WSL, give the user the command to run.

**e) Antivirus scanning WSL and project folders.** Real-time scanning slows
down installs and builds in WSL and in big project folders. On a personal
computer the user can exclude the WSL disk folder
(`%LOCALAPPDATA%\wsl\{...}`, or the distro's `LocalState` folder under
`%LOCALAPPDATA%\Packages`). Exclusions weaken protection, so explain that
and let the user decide. It needs admin rights:
`Add-MpPreference -ExclusionPath '<folder>'`, then check with
`(Get-MpPreference).ExclusionPath`, also as admin. On a work-managed
computer, central policy often overrides local exclusions without an error:
the command succeeds, but the folder never appears in the list. Don't retry
and don't try to get around the policy. The user has to ask their IT team.

**f) Apps that start with Windows.** List them:
```powershell
Get-CimInstance Win32_StartupCommand | Select-Object Name, Command, Location | Format-Table -AutoSize
```
The user can turn off the ones they don't need in *Task Manager → Startup
apps*. Let them decide. Don't change autostart entries yourself.

Finish with a second `cpu-top.ps1` run, and report the overall CPU load
before and after.

## Ground rules

- Read-only first. Never delete before the user has seen the numbers and agreed.
- Caches and temp files: OK after one approval for the batch. User data: only
  with approval for each item. Unknown: ask.
- Never run anything that shuts down the environment you are running in
  (`wsl --shutdown` from inside WSL, restarting the PC). Hand those steps to the user.
- If your harness or a safety check blocks a delete, don't work around it.
  Give the user the exact command to run themselves.
- Don't move folders to another drive, change the pagefile, or disable
  System Restore on your own initiative. Those are the user's decisions.
- Report numbers in GB, and keep the final summary short.
- Stop or reconfigure processes, services and containers only after the user
  agrees. Never stop security, VPN or device-management software.
