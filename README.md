# mac-cleanup-skill

A Claude Code skill for working out why a Mac's disk is full, and reclaiming the space
safely.

The point of it is not the `rm` commands — it's getting the *measurement* right. On
macOS a naive `du` routinely accounts for half the disk and silently hides the rest
behind privacy protection, other user accounts, and APFS snapshots. This skill makes
the invisible part visible, reconciles it against what the volume actually reports, and
refuses to hand-wave a gap it can't explain.

## Install

Per-machine, available in every project:

```sh
git clone git@github.com:silvandiepen/mac-cleanup-skill.git ~/.claude/skills/mac-cleanup
```

Or per-project:

```sh
git clone git@github.com:silvandiepen/mac-cleanup-skill.git .claude/skills/mac-cleanup
```

Claude picks it up automatically when you say the disk is full, storage is low, or ask
where the space went.

## Use it directly

```sh
scripts/scan.sh                 # full report + reconciliation
sudo scripts/scan.sh            # also sees TCC-protected trees and other accounts
scripts/scan.sh --quick         # diagnosis only, skip the per-category detail

scripts/reclaim.sh              # dry run — prints what would be freed, deletes nothing
scripts/reclaim.sh --apply      # delete
scripts/reclaim.sh --apply xcode npm
```

`reclaim.sh` is dry-run by default and only ever touches caches that regenerate. It
never touches user data, repositories, Photos, iCloud Drive, or Xcode archives.

Groups: `xcode` `simulators` `npm` `caches` `trash` `adobe` `docker` `brew`

## What it knows that a one-liner doesn't

- `du -sh -d1` prints **nothing** on BSD `du` — `-s` and `-d` are mutually exclusive
- `du -sh ~/*` skips every dotfile directory
- Downloaded iCloud Drive lives in a TCC-protected container and reads as `0B` without
  Full Disk Access
- `/System/Volumes/Data` is the same volume as `/`, so scanning without `-x` double-counts
- Another user's home is unreadable and invisible in every total
- APFS snapshots occupy space that belongs to no file
- Simulator runtimes are stored twice: the installed volume *and* the installer DMG

## Layout

```
SKILL.md                        procedure and rules
scripts/scan.sh                 diagnosis, reconciliation, blocked-path reporting
scripts/reclaim.sh              dry-run-by-default cache reclamation
references/targets.md           what's safe, what regenerates, what to leave alone
references/troubleshooting.md   why the numbers don't add up
```

## Licence

MIT
