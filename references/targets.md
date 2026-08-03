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
| Simulator runtime installer DMGs | `du -sh /System/Library/AssetsV2/com_apple_MobileAsset_iOSSimulatorRuntime` | The *source images* for runtimes already installed under `/Library/Developer/CoreSimulator/Volumes` — the same runtime stored twice. Removing a runtime via `simctl` is the supported way to clear both. |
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
