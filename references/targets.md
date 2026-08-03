# Cleanup target catalogue

What is safe to delete on macOS, what regenerates, and what only looks reclaimable.

## Safe — regenerates automatically

| Path | Typical size | Cost of deleting |
|---|---|---|
| `~/Library/Developer/Xcode/DerivedData` | 2–20 GB | next build is a full rebuild |
| `~/Library/Developer/Xcode/iOS DeviceSupport` | 3–20 GB | re-downloaded when you reattach that device/iOS version (a few minutes) |
| `/Library/Developer/CoreSimulator/Caches/dyld` | 3–10 GB | first boot of each simulator is slow |
| `~/Library/Caches/org.swift.swiftpm` | 0.1–2 GB | packages re-cloned |
| `~/.npm/_cacache` | 0.5–5 GB | packages re-downloaded |
| `~/Library/Caches/pnpm`, `~/Library/Caches/Yarn` | 0.1–3 GB | re-downloaded |
| `~/Library/Caches/ms-playwright` | 0.5–2 GB | `playwright install` |
| `~/Library/Caches/Cypress` | 0.5–1 GB | `cypress install` |
| `~/Library/Caches/node-gyp` | 0.05–1 GB | re-downloaded |
| `~/Library/Caches/CocoaPods` | 0.1–3 GB | pods re-fetched |
| `~/Library/Caches/Google` | 0.5–2 GB | Chrome refills it; profile is unaffected |
| `~/Library/Caches/com.microsoft.VSCode.ShipIt` | 0.5–1 GB | stale update payloads, nothing lost |
| `/System/Volumes/Data/.adobeTemp` | 0–10 GB | stale Adobe installer temp; nothing lost |
| `~/.Trash` | varies | permanent |
| `brew cleanup --prune=all` | 0.1–5 GB | old formula versions and downloads |
| `docker system prune -af --volumes` | 5–100 GB | **also deletes unused volumes — data loss if a stopped container held state** |

## Needs a decision — big, but not automatic

| Item | How to inspect | Notes |
|---|---|---|
| Simulator runtimes | `xcrun simctl runtime list` | 8 GB+ each. Delete with `xcrun simctl runtime delete <build>`. Keep the ones you actually build against. |
| Simulator runtime installer DMGs | `du -sh /System/Library/AssetsV2/com_apple_MobileAsset_iOSSimulatorRuntime` | The *source images* for runtimes installed under `/Library/Developer/CoreSimulator/Volumes` — the same runtime stored twice. `simctl runtime delete` is supposed to remove both, but **verify**: see "orphaned MobileAssets" below. |
| Simulator devices | `xcrun simctl list devices` | ~1–2 GB each. `xcrun simctl delete unavailable` is always safe. Deleting a live device destroys its installed apps and data. |
| `/Applications` | `du -h -d1 /Applications` | Adobe CC suites are commonly 20 GB+. Xcode is 3–15 GB. |
| Another user account | needs sudo | Frequently the largest single bucket, and invisible without it. |
| Photos library | `~/Pictures/Photos Library.photoslibrary` | User data. "Optimise Mac Storage" in Photos settings is the safe lever. |
| iCloud Drive | see `troubleshooting.md` | Downloaded copies live in a TCC-protected container. Evicting local copies frees space without losing anything. |
| `node_modules` across repos | `find ~ -type d -name node_modules -prune` | Regenerable, but deleting them all means re-installing every project. |

## Do not delete

| Path | Why |
|---|---|
| `~/Library/Developer/Xcode/Archives` | The only local copy of dSYMs for shipped builds. Without them you cannot symbolicate production crash reports. |
| `~/Library/Application Support/*` | Profiles, history, licences, app state. Not a cache despite sitting next to one. |
| `~/Library/Containers/*`, `~/Library/Group Containers/*` | Sandboxed app data — Mail, Messages, Notes, Safari. |
| `/private/var/vm/swapfile*` | Live swap. macOS manages it; deleting can panic the system. |
| `/private/var/folders` | Live per-user temp for running processes. macOS reaps it. |
| `/System/Volumes/Preboot` | Boot data for every installed system. Removing it can make the Mac unbootable. |
| `/Library/Developer/CommandLineTools` | Deletable, but reinstalling is a large download and breaks builds meanwhile. |
| Anything under `/System` | SIP-protected and load-bearing. |

## A simulator runtime is stored two or three times over

This is usually the single biggest surprise on a developer Mac. `simctl runtime list -v`
shows the layers. For an older "Cryptex Disk Image" runtime:

```
/System/Library/AssetsV2/.../<sha>.asset/AssetData/*.dmg        8.5 GB  downloaded installer
  → /Library/Developer/CoreSimulator/Cryptex/Images/bundle/...  8.2 GB  unpacked intermediate
    → /Library/Developer/CoreSimulator/Volumes/iOS_<build>      18 GB   expanded, what sims use
  + /Library/Developer/CoreSimulator/Caches/dyld/<host>/...     3.5 GB  shared cache
```

Newer "Patchable Cryptex Disk Image" runtimes skip the middle layer, so they cost the
asset plus the mounted volume plus the dyld cache.

One iOS runtime can therefore occupy 27–38 GB while `simctl runtime list` reports it as
"7.9G". Trust the layers, not the summary.

### Orphaned MobileAssets after deleting a runtime

`simctl runtime delete <id>` removes the mounted volume, the cryptex bundle, and the
dyld cache — and it takes a `--keep-asset` flag implying it removes the MobileAsset too.
**It does not always.** Observed on macOS 26 with an older Cryptex-kind runtime: the
runtime vanished from `simctl runtime list`, but its 8.5 GB asset stayed behind.

Always verify afterwards, and match assets to runtimes by build number rather than by
guessing from the hashed directory name:

```sh
A=/System/Library/AssetsV2/com_apple_MobileAsset_iOSSimulatorRuntime
for d in "$A"/*.asset; do
  echo "--- $(basename "$d") ---"
  /usr/libexec/PlistBuddy -c Print "$d/Info.plist" 2>/dev/null \
    | grep -Ei "SimulatorVersion|Build"
  du -sh "$d"
done
xcrun simctl runtime list        # anything here that is NOT listed is orphaned
```

Removing an orphaned asset needs root (the tree is owned by `_nsurlsessiond`):

```sh
sudo rm -rf "$A/<hash>.asset"
```

`mobileassetd` reconciles its database on the next query, so no further cleanup is needed.

### Wedged simulators block deletion

A device stuck in `Shutting Down` makes `simctl delete` hang indefinitely — with no
timeout and no error. macOS has no `timeout(1)`, so wrapping the call does not help.
Clear the wedge instead:

```sh
pkill -f "<device-udid>"
killall -9 com.apple.CoreSimulator.CoreSimulatorService   # auto-restarts
xcrun simctl delete <device-udid>
```

Deleting devices one at a time, rather than in a single loop, keeps one wedged device
from blocking every deletion behind it.

## Rough order of return

For a developer Mac, the buckets that usually matter most, largest first:

1. Another user account (if one exists) — can be hundreds of GB
2. iCloud Drive downloaded copies + Photos library
3. Simulator runtimes and their duplicate installer DMGs
4. Simulator devices
5. `/Applications` (Adobe, Xcode)
6. DerivedData + DeviceSupport
7. Docker images and volumes
8. Package manager caches
