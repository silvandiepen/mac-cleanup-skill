# Why the numbers don't add up

The recurring failure mode on macOS: the volume reports 440 GB used, every scan you run
totals 220 GB, and the missing half gets misattributed to whatever the scan *did* find.
Work through these in order before proposing any cleanup.

## 1. `du -sh -d1` prints nothing

On BSD `du` (macOS), `-s` and `-d` are mutually exclusive. Combining them produces **no
output and exit code 0** — it looks like an empty directory, not an error.

```sh
du -sh -d1 ~/Library   # silently nothing
du -h  -d1 ~/Library   # correct
```

Every scan in this skill uses `-h -d1`. If you write an ad-hoc `du`, do the same.

## 2. `du -sh ~/*` skips dotfiles

The glob does not match `.npm`, `.cache`, `.local`, `.gem`, `.codex`, `.claude`. On a
developer machine that is easily several GB. Use `du -h -d1 "$HOME"` instead, which
walks the directory rather than globbing it.

## 3. TCC hides entire subtrees, and only says so on stderr

Without Full Disk Access, the terminal cannot read:

- `~/Library/Containers/com.apple.CloudDocs.MobileDocumentsFileProvider` — **where
  downloaded iCloud Drive files actually live on modern macOS.** Often 50–300 GB.
- `~/Library/Group Containers/group.com.apple.mobileslideshow.PhotosFileProvider`
- `~/Library/Mail`, `~/Library/Messages`, `~/Library/Safari`
- `~/Library/Containers/com.apple.mail`, `.../com.apple.Safari`, `.../com.apple.Notes`

`du` reports these as `0B` and writes `Operation not permitted` to stderr. If you ran
`2>/dev/null`, you saw a plausible-looking zero and no warning.

**Always capture stderr**, and treat a large blocked list as the explanation for a gap.

Two ways to see inside:

- System Settings → Privacy & Security → Full Disk Access → add your terminal, restart it
- `sudo scripts/scan.sh`

Note `~/Library/Mobile Documents` reading as a few MB is *not* necessarily wrong —
evicted (cloud-only) iCloud files genuinely occupy no disk. `find -size +1G` lists them
because it reports logical size. Disagreement between `du` and `find` there means files
are evicted, not that the scan failed.

## 4. Another user account

`/Users/<someone-else>` is `drwx------`. Nothing you run as your own user can measure it,
and it does not appear in any total. On a shared or family Mac this is regularly the
single biggest consumer.

```sh
dscl . -list /Users UniqueID | awk '$2>=500'
sudo du -sh /Users/*
```

## 5. `/System/Volumes/Data` is the same volume as `/`

Walking `/` without `-x` descends into `/System/Volumes/Data`, which is a firmlinked view
of the same data — every file counted twice. The symptom is a `/System` entry far larger
than the whole disk.

```sh
du -h -x -d1 /     # -x stays on one filesystem
```

Related: `/System/Library/AssetsV2` looks like it lives on the read-only system volume,
but it is firmlinked to Data and its contents (simulator runtime DMGs, Siri models, fonts)
count against your used space.

## 6. APFS local snapshots and purgeable space

Snapshots hold blocks for deleted files and belong to no path, so no directory scan will
ever find them. Time Machine creates them hourly.

```sh
tmutil listlocalsnapshots /
tmutil listlocalsnapshots /System/Volumes/Data
tmutil thinlocalsnapshots / 21474836480 4    # free ~20 GB, urgency 4
```

Finder's "Purgeable" figure includes snapshots plus caches macOS will evict under
pressure. `df` and `diskutil` disagree with Finder for exactly this reason — neither is
lying.

## 7. Hardlinks and APFS clones

`du` counts a hardlinked or cloned file once, but the volume may account for it
differently. This produces small discrepancies, not hundreds of gigabytes. If your gap
is large, it is one of 3–6 above.

## Reconciliation checklist

```
volume used  −  scan total  =  gap
```

If the gap is more than a few GB, name which of these it is before recommending anything:

- [ ] Blocked-path list from the scan is long → TCC. Grant FDA or use sudo.
- [ ] A second account exists and is unreadable → measure with sudo.
- [ ] `tmutil listlocalsnapshots` is non-empty → thin snapshots.
- [ ] `/System` larger than the disk → you scanned without `-x`.

Report the gap to the user explicitly. Proposing 20 GB of cache cleanup for a 200 GB
problem is worse than saying you cannot see 200 GB yet.
