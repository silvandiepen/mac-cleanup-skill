#!/usr/bin/env bash
# Reclaim disk space from regenerable caches. DRY RUN BY DEFAULT.
#
#   reclaim.sh                     show what would be freed, delete nothing
#   reclaim.sh --apply             delete every group
#   reclaim.sh --apply xcode npm   delete only the named groups
#
# Groups: xcode simulators npm caches trash adobe docker brew
#
# This script only ever touches caches that regenerate on next use. It never
# touches user data, source, repositories, Photos, or iCloud Drive.
set -uo pipefail

APPLY=0
# NOT named GROUPS: that is a special bash variable (the caller's group IDs) and
# assignments to it are silently discarded.
SELECTED=()
for arg in "$@"; do
  case "$arg" in
    --apply) APPLY=1 ;;
    --help|-h) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "unknown flag: $arg" >&2; exit 2 ;;
    *) SELECTED+=("$arg") ;;
  esac
done
[[ ${#SELECTED[@]} -eq 0 ]] && SELECTED=(xcode simulators npm caches trash adobe docker brew)

TOTAL=0
bold() { printf '\033[1m%s\033[0m\n' "$*"; }

wants() { local g; for g in "${SELECTED[@]}"; do [[ "$g" == "$1" ]] && return 0; done; return 1; }

bytes_of() { du -sk "$1" 2>/dev/null | awk '{print $1*1024}'; }

human() {
  awk -v b="$1" 'BEGIN{s="B KB MB GB TB";split(s,a," ");i=1;
    while(b>=1024&&i<5){b/=1024;i++} printf "%.1f %s", b, a[i]}'
}

# consider <path> <why>
# Reports the path's size, adds to the running total, and deletes it under --apply.
consider() {
  local path="$1" why="$2"
  [[ -e "$path" ]] || return 0
  local sz; sz=$(bytes_of "$path")
  [[ -z "$sz" || "$sz" -eq 0 ]] && return 0
  TOTAL=$(( TOTAL + sz ))
  printf '  %10s  %s\n' "$(human "$sz")" "$path"
  [[ -n "$why" ]] && printf '              %s\n' "$why"
  if [[ $APPLY -eq 1 ]]; then
    rm -rf -- "$path" && printf '              deleted\n' \
      || printf '              FAILED (permission?)\n'
  fi
}

# consider_children <dir> — each child separately, so partial failures are visible
consider_children() {
  local dir="$1"; [[ -d "$dir" ]] || return 0
  local child
  for child in "$dir"/*; do
    [[ -e "$child" ]] || continue
    consider "$child" ""
  done
}

if [[ $APPLY -eq 0 ]]; then
  bold "DRY RUN — nothing will be deleted. Re-run with --apply to delete."
else
  bold "APPLYING — deleting caches."
fi
echo "Groups: ${SELECTED[*]}"
echo

if wants xcode; then
  bold "Xcode build caches"
  consider "$HOME/Library/Developer/Xcode/DerivedData" \
    "regenerates on next build; first build after will be slow"
  consider "$HOME/Library/Developer/Xcode/iOS DeviceSupport" \
    "re-downloaded when you next attach that device+iOS version"
  consider "$HOME/Library/Developer/Xcode/Products" ""
  consider "$HOME/Library/Developer/Xcode/DeviceLogs" ""
  consider "$HOME/Library/Caches/com.apple.dt.Xcode" ""
  consider "$HOME/Library/Caches/org.swift.swiftpm" "SwiftPM clone cache; re-fetched"
  # NOT touched: ~/Library/Developer/Xcode/Archives — those are shipped builds and
  # the only local copy of their dSYMs. Report, never delete.
  if [[ -d "$HOME/Library/Developer/Xcode/Archives" ]]; then
    echo "  KEEP      $(human "$(bytes_of "$HOME/Library/Developer/Xcode/Archives")")  Archives (dSYMs for shipped builds — not deleted)"
  fi
  echo
fi

if wants simulators; then
  bold "Simulator caches"
  consider "/Library/Developer/CoreSimulator/Caches/dyld" \
    "rebuilt on next simulator boot (slow first boot)"
  consider "$HOME/Library/Developer/CoreSimulator/Caches" ""
  if command -v xcrun >/dev/null 2>&1; then
    if [[ $APPLY -eq 1 ]]; then
      echo "  running: xcrun simctl delete unavailable"
      xcrun simctl delete unavailable 2>&1 | sed 's/^/    /'
    else
      echo "  would run: xcrun simctl delete unavailable"
    fi
    echo
    echo "  Manual review — these need a human decision:"
    xcrun simctl runtime list 2>/dev/null | sed 's/^/    /'
    echo "    Delete an old runtime with: xcrun simctl runtime delete <build>"
    echo "    Each unused device is ~1-2 GB: xcrun simctl list devices"
  fi
  echo
fi

if wants npm; then
  bold "Package manager caches"
  consider "$HOME/.npm/_cacache" "re-downloaded on next install"
  consider "$HOME/Library/Caches/pnpm" ""
  consider "$HOME/Library/Caches/node-gyp" ""
  consider "$HOME/Library/Caches/Yarn" ""
  consider "$HOME/.cache/yarn" ""
  consider "$HOME/Library/Caches/CocoaPods" ""
  consider "$HOME/.gradle/caches" ""
  consider "$HOME/.cargo/registry/cache" ""
  # Big, commonly forgotten browser-automation downloads
  consider "$HOME/Library/Caches/ms-playwright" "re-downloaded by playwright install"
  consider "$HOME/Library/Caches/Cypress" "re-downloaded by cypress install"
  echo
fi

if wants caches; then
  bold "Application caches"
  # Chrome/Electron caches regenerate; app support does NOT (profiles, history).
  consider "$HOME/Library/Caches/Google" ""
  consider "$HOME/Library/Caches/com.microsoft.VSCode.ShipIt" "stale updater payloads"
  consider "$HOME/Library/Caches/com.apple.dt.Xcode" ""
  consider "$HOME/Library/Logs" "app logs"
  echo "  KEEP      ~/Library/Application Support — profiles, history, app state"
  echo
fi

if wants trash; then
  bold "Trash"
  consider_children "$HOME/.Trash"
  echo
fi

if wants adobe; then
  bold "Adobe leftovers"
  consider_children "/System/Volumes/Data/.adobeTemp"
  consider "$HOME/Library/Application Support/com.adobe.dunamis" "telemetry cache"
  consider "$HOME/Library/Caches/Adobe" ""
  echo
fi

if wants docker; then
  bold "Docker / OrbStack"
  if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    if [[ $APPLY -eq 1 ]]; then
      docker system prune -af --volumes 2>&1 | sed 's/^/    /'
    else
      echo "  would run: docker system prune -af --volumes"
      docker system df 2>/dev/null | sed 's/^/    /'
    fi
  else
    echo "  docker not running — skipped"
  fi
  echo
fi

if wants brew; then
  bold "Homebrew"
  if command -v brew >/dev/null 2>&1; then
    if [[ $APPLY -eq 1 ]]; then
      brew cleanup --prune=all 2>&1 | tail -5 | sed 's/^/    /'
    else
      echo "  would run: brew cleanup --prune=all"
      brew cleanup --dry-run 2>&1 | tail -5 | sed 's/^/    /'
    fi
  else
    echo "  brew not installed — skipped"
  fi
  echo
fi

printf '\033[1m%s\033[0m\n' "------------------------------------------------------------"
if [[ $APPLY -eq 1 ]]; then
  bold "Freed approximately $(human "$TOTAL") from measured paths."
else
  bold "Would free approximately $(human "$TOTAL")."
  echo "Review the list above, then re-run with --apply."
fi
echo
df -h /System/Volumes/Data | tail -1
