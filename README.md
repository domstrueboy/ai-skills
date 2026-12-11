# My AI skills

Personal skills in the open Agent Skills format: one folder per skill, each with a `SKILL.md`. They work in Claude Code and in other tools that read `SKILL.md` skills.

| Skill | What it does |
|---|---|
| `monthly-summary` | Turns a month of worklogs into a short list for my manager, ready to paste into Telegram |
| `disk-cleanup` | Finds and frees disk space on my own Windows + WSL2 laptop (knows its setup), and finds what keeps it busy when it should be idle |
| `windows-disk-cleanup` | Same job for any Windows 10/11 computer, any agent, including what keeps it busy while idle; includes read-only scan scripts |
| `feature-overview` | Builds a reading guide with embedded mockups for a new section, from its tickets, spec and Figma, plus the open points |

## Install on a new machine

```bash
git clone <this repo> ~/ai-skills
mkdir -p ~/.claude/skills ~/.agents/skills
for s in ~/ai-skills/skills/*/; do
  name=$(basename "$s")
  ln -s "$s" ~/.claude/skills/"$name"   # Claude Code
  ln -s "$s" ~/.agents/skills/"$name"   # shared folder other agents read
done
```

Other tools may use their own folder (for example `~/.codex/skills`, `~/.copilot/skills`, `~/.gemini/skills`). Check the tool's documentation and add a link the same way.

If a tool doesn't follow symlinks, copy the folders instead.

Link only one of the two disk cleanup skills on a machine, or they both trigger on the same request: `disk-cleanup` on my own laptop, `windows-disk-cleanup` everywhere else.

### Windows tools

Tools installed on Windows (not in WSL) read `%USERPROFILE%\.claude\skills` and `%USERPROFILE%\.agents\skills`. Link each skill there with a junction (no admin rights needed), from `cmd`:

```bat
for /d %s in (%USERPROFILE%\projects\ai-skills\skills\*) do (
  mklink /J "%USERPROFILE%\.claude\skills\%~nxs" "%s"
  mklink /J "%USERPROFILE%\.agents\skills\%~nxs" "%s"
)
```

Create the two `skills` folders first if they don't exist.

## Rules for this repo

- No employer details: no company or product names, internal URLs, ticket IDs, credentials or colleagues' names.
- Edit skills here, then commit and push, so the backup stays current.
