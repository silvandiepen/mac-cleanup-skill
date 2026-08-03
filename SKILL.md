---
name: mac-cleanup
description: Diagnose why a Mac's disk is full and reclaim space safely. Use when the user says the disk is full, storage is low, "where did my space go", "Macintosh HD is almost full", or asks to clean up / free up disk space on macOS. Handles the macOS-specific traps that make naive `du` reports wrong — TCC-protected directories, APFS local snapshots, other user accounts, and purgeable space.
---

# Mac disk cleanup

Find out where the space actually went, then reclaim it — in that order. Never delete
before measuring, and never delete anything the user has not seen in a report first.

## Why naive `du` lies on macOS

Four things make `du -sh ~/*` produce a number far below what Disk Utility reports.
Account for all four or the investigation will chase a phantom gap:

1. **`-s` and `-d` are mutually exclusive on BSD `du`.** `du -sh -d1 /path` prints
   *nothing at all* and exits 0. Use `du -h -d1` (no `-s`). This silently swallows
   whole scans.
2. **TCC (privacy) blocks entire subtrees.** Without Full Disk Access, `du` cannot
   enter `~/Library/Containers/com.apple.CloudDocs.MobileDocumentsFileProvider`
   (downloaded iCloud Drive), Photos, Mail, Messages, Safari. These are often the
   single largest consumers, and `du` reports them as ~0 with `Operation not permitted`
   on **stderr only**. Always capture stderr.
3. **Other user accounts are unreadable.** A second account's home is `drwx------`.
   It can hold hundreds of GB that never appear in any scan run as the first user.
4. **`/System/Volumes/Data` is the same volume as `/`.** Walking `/` without `-x`
   double-counts everything. `/System/Volumes` will appear as a huge phantom entry.

Also: APFS local snapshots and purgeable space are *used* on disk but belong to no
file, so no directory scan will ever find them.

## Procedure

### 1. Establish the ground truth

```
scripts/scan.sh
```

Run it with no arguments first. It reports, in order: the real volume figures, APFS
snapshots and purgeable space, the top-level breakdown, a **reconciliation** line
(volume used vs. what the scan could see), every directory that was blocked, other
user accounts, and then per-category detail for the usual heavy hitters.

The reconciliation line is the important one. If the unaccounted figure is more than
a few GB, the space is behind TCC, another account, or snapshots — **not** in anything
the scan listed. Say so plainly instead of proposing cleanups that cannot close the gap.

To see inside protected directories, either grant Full Disk Access to the terminal
(System Settings → Privacy & Security → Full Disk Access) or re-run with `sudo`:

```
sudo scripts/scan.sh
```

### 2. Report before deleting

Present findings grouped by category with sizes, largest first, and separate
**reclaimable** from **user data**. Regenerable caches (DerivedData, module caches,
package-manager caches) are reclaimable. Photos, iCloud Drive, and repositories are
user data — report them, never propose deleting them unprompted.

State the unaccounted gap explicitly, with its likely cause, rather than letting the
user assume the listed items add up to the full disk.

### 3. Reclaim

```
scripts/reclaim.sh              # dry run — prints what WOULD be freed, deletes nothing
scripts/reclaim.sh --apply      # actually delete
scripts/reclaim.sh --apply xcode npm   # only the named groups
```

`reclaim.sh` is **dry-run by default**. It only ever touches regenerable caches — see
`references/targets.md` for the full catalogue, including the things that look
reclaimable but are not.

Before running `--apply`, show the user the dry-run output and get confirmation.
Never pass `--apply` on the user's behalf without it.

Groups: `xcode`, `simulators`, `npm`, `caches`, `trash`, `adobe`, `docker`, `brew`.

### 4. The big-ticket items that need a human

Some of the largest wins cannot be scripted safely. Surface them as recommendations:

- **Duplicate simulator runtimes.** One runtime is stored two or three times: the
  downloaded MobileAsset, an unpacked cryptex bundle, and the expanded mounted volume,
  plus a dyld cache. `simctl runtime list` reports only the first of these, so a runtime
  it calls "7.9G" can occupy 27–38 GB. Run `xcrun simctl runtime list -v` to see the
  layers, and read `references/targets.md` before deleting — `simctl runtime delete`
  does **not** reliably remove the MobileAsset, and the leftover needs root to clear.
- **Unused simulator devices.** `xcrun simctl delete unavailable` is safe. Beyond that,
  each device is 1–2 GB; deleting a device destroys its installed apps and data. Delete
  them one at a time: a device wedged in `Shutting Down` hangs `simctl delete` forever
  and will block every deletion queued behind it (see `references/targets.md`).
- **Another user account.** Often the single largest bucket. Only the account owner or
  an admin with sudo can measure it.
- **iCloud Drive / Photos.** Optimised storage may already be handling it; deleting
  local copies of synced files frees space but is a user decision.
- **Applications.** Adobe CC and Xcode are frequently 20 GB+ combined.

## Rules

- Measure before deleting. Every time.
- Dry run, show the user, then apply. Never skip the middle step.
- Never delete user data — only regenerable caches.
- Never `sudo rm` anything the script did not identify.
- If the numbers don't reconcile, say so. A confident wrong explanation is worse than
  "≈200 GB is behind Full Disk Access; grant it or run with sudo to see."

## References

- `references/targets.md` — what is safe to delete, what regenerates, what to leave alone
- `references/troubleshooting.md` — TCC, snapshots, purgeable space, phantom gaps
