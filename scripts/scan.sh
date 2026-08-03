#!/usr/bin/env bash
# Diagnose macOS disk usage, accounting for the things that make naive du wrong.
# Usage: scan.sh [--quick]        run with sudo to see TCC-protected trees
set -uo pipefail

QUICK=0
[[ "${1:-}" == "--quick" ]] && QUICK=1

ERRLOG=$(mktemp -t maccleanup-scan)
SIZES=""
trap 'rm -f "$ERRLOG" "$SIZES"' EXIT

bold() { printf '\033[1m%s\033[0m\n' "$*"; }
rule() { printf '%s\n' "------------------------------------------------------------"; }
section() { echo; bold "$*"; rule; }

# du that actually works on BSD: -s and -d are mutually exclusive, so never combine
# them. Errors go to a log so blocked directories can be reported rather than hidden.
dud() { du -h -d"$1" "$2" 2>>"$ERRLOG" | sort -rh; }

human() { # bytes -> human (binary units, matching df -h)
  awk -v b="$1" 'BEGIN{s="B KiB MiB GiB TiB";split(s,a," ");i=1;
    while(b>=1024&&i<5){b/=1024;i++} printf "%.1f %s", b, a[i]}'
}

section "Volumes"
df -h / /System/Volumes/Data 2>/dev/null

DATA_USED=$(diskutil info /System/Volumes/Data 2>/dev/null \
  | awk -F'[()]' '/Volume Used Space/{print $2}' | awk '{print $1}')
FREE=$(diskutil info /System/Volumes/Data 2>/dev/null \
  | awk -F'[()]' '/Container Free Space/{print $2}' | awk '{print $1}')
echo
echo "Data volume used:  $(human "${DATA_USED:-0}")"
echo "Container free:    $(human "${FREE:-0}")"

section "APFS local snapshots (used space that belongs to no file)"
SNAPS=$(tmutil listlocalsnapshots / 2>/dev/null | grep -c 'com.apple' || true)
SNAPS_DATA=$(tmutil listlocalsnapshots /System/Volumes/Data 2>/dev/null | grep -c 'com.apple' || true)
echo "Snapshots on /:              ${SNAPS:-0}"
echo "Snapshots on /System/Volumes/Data: ${SNAPS_DATA:-0}"
if [[ "${SNAPS_DATA:-0}" -gt 0 ]]; then
  tmutil listlocalsnapshots /System/Volumes/Data 2>/dev/null | sed 's/^/  /'
  echo "  -> thin with: tmutil thinlocalsnapshots / <bytes> 4"
else
  echo "  none — snapshots are not the cause"
fi

section "Other user accounts"
# Space in another account's home is invisible to a scan run as this user.
# Readability is what matters here; sizes come from the volume walk below, so
# don't pay for a second traversal.
UNREADABLE_HOMES=0
while read -r u; do
  home=$(dscl . -read "/Users/$u" NFSHomeDirectory 2>/dev/null | awk '{print $2}')
  [[ -d "$home" ]] || continue
  # `-r` on the home itself is not enough: an ACL can make the directory listable
  # while every subdirectory inside it stays 0700. Count what can actually be
  # descended into, since that is what determines whether du can measure it.
  total=0; blocked=0
  for child in "$home"/*; do
    [[ -d "$child" ]] || continue
    total=$((total + 1))
    [[ -r "$child" && -x "$child" ]] || blocked=$((blocked + 1))
  done
  if [[ $blocked -eq 0 ]]; then
    echo "  $u  $home  readable"
  else
    echo "  $u  $home  $blocked/$total subdirectories UNREADABLE — needs sudo or that user's session"
    UNREADABLE_HOMES=$((UNREADABLE_HOMES + 1))
  fi
done < <(dscl . -list /Users UniqueID 2>/dev/null | awk '$2>=500 {print $1}')
[[ $UNREADABLE_HOMES -gt 0 ]] && \
  echo "  -> $UNREADABLE_HOMES home(s) cannot be fully measured; that space will show as unaccounted"

section "Top level"
# One walk only. /System/Volumes/Data IS the data volume, so walking it directly
# gives the full picture without descending into the firmlinked second view of
# itself that a walk of / would produce.
echo "(walking the data volume — this takes a few minutes)"
SIZES=$(mktemp -t maccleanup-sizes)
du -k -d1 /System/Volumes/Data 2>>"$ERRLOG" > "$SIZES"

# Children only — drop the volume root's own summary line so nothing is counted
# twice. Split on tab, not whitespace: directory names can contain spaces.
CHILDREN=$(awk -F'\t' -v root=/System/Volumes/Data '$2 != root' "$SIZES")

printf '%s\n' "$CHILDREN" | sort -rn | head -15 \
  | awk -F'\t' '{sz=$1;
      u="KiB"; if(sz>=1048576){sz/=1048576;u="GiB"} else if(sz>=1024){sz/=1024;u="MiB"}
      printf "%8.1f %-3s  %s\n", sz, u, $2}'

TOTAL_VISIBLE=$(printf '%s\n' "$CHILDREN" | awk -F'\t' '{s+=$1} END{printf "%d", s*1024}')

section "Reconciliation"
echo "Volume reports used:   $(human "${DATA_USED:-0}")"
echo "Scan could see:        $(human "$TOTAL_VISIBLE")"
GAP=$(( ${DATA_USED:-0} - TOTAL_VISIBLE ))
if [[ $GAP -gt 5368709120 ]]; then
  echo "UNACCOUNTED:           $(human "$GAP")"
  echo
  echo "  This is NOT inside anything listed above. It is behind one of:"
  [[ $UNREADABLE_HOMES -gt 0 ]] && \
    echo "    - $UNREADABLE_HOMES unreadable user home(s) — see 'Other user accounts'"
  echo "    - TCC-protected directories — see 'Blocked' below"
  echo "    - APFS snapshots / purgeable space"
  echo "  Re-run with sudo, or grant the terminal Full Disk Access."
else
  echo "UNACCOUNTED:           $(human "$GAP")  (within noise)"
fi

section "Blocked directories (invisible to this scan)"
if [[ -s "$ERRLOG" ]]; then
  sed -E 's/^du: //; s/: (Permission denied|Operation not permitted)$//' "$ERRLOG" \
    | sed -E 's|(/Users/[^/]+/Library/[^/]+).*|\1|' \
    | sort -u | head -30
  echo "  ... $(wc -l <"$ERRLOG" | tr -d ' ') blocked paths total"
else
  echo "  none — scan had full visibility"
fi

[[ $QUICK -eq 1 ]] && exit 0

section "Xcode / iOS toolchain"
for p in \
  "/Library/Developer/CoreSimulator" \
  "$HOME/Library/Developer/CoreSimulator/Devices" \
  "$HOME/Library/Developer/Xcode/DerivedData" \
  "$HOME/Library/Developer/Xcode/iOS DeviceSupport" \
  "$HOME/Library/Developer/Xcode/Archives" \
  "/Library/Developer/CommandLineTools" \
  "/System/Library/AssetsV2/com_apple_MobileAsset_iOSSimulatorRuntime"
do
  [[ -e "$p" ]] && du -sh "$p" 2>/dev/null
done
echo
echo "Installed simulator runtimes:"
xcrun simctl runtime list 2>/dev/null | sed 's/^/  /' || echo "  (xcrun unavailable)"
echo "Simulator devices: $(xcrun simctl list devices 2>/dev/null | grep -c '(' || echo '?')"

section "Applications"
dud 1 /Applications | head -12

section "User caches and app support"
dud 1 "$HOME/Library/Caches" | head -10
echo
dud 1 "$HOME/Library/Application Support" | head -10

section "Package manager caches"
for p in "$HOME/.npm" "$HOME/Library/pnpm" "$HOME/.cache" "$HOME/.gem" \
         "$HOME/Library/Caches/Homebrew" "$HOME/.cargo" "$HOME/go/pkg" \
         "$HOME/Library/Caches/CocoaPods" "$HOME/.gradle"
do
  [[ -e "$p" ]] && du -sh "$p" 2>/dev/null
done

section "Home directory (including dotfiles)"
# du -sh ~/* skips dotfiles entirely — the classic miss.
du -h -d1 "$HOME" 2>/dev/null | sort -rh | head -15

section "Largest files (>1 GB)"
find "$HOME" /Applications /Library -xdev -type f -size +1G 2>/dev/null \
  | head -25 | while read -r f; do du -sh "$f" 2>/dev/null; done | sort -rh | head -20

section "Stale temp"
for p in "$HOME/.Trash" "/System/Volumes/Data/.adobeTemp" "/private/var/folders" \
         "/private/var/vm" "/private/tmp"
do
  [[ -e "$p" ]] && du -sh "$p" 2>/dev/null
done

echo
rule
echo "Next: scripts/reclaim.sh          (dry run, deletes nothing)"
echo "      scripts/reclaim.sh --apply  (after reviewing the dry run)"
