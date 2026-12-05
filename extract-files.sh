#!/bin/bash
#
# Extract the proprietary payload for Z01KD_1 from a stock dump or a connected
# device, using proprietary-files.txt as the manifest of what must be present.
#
#   extract-files.sh --dump DIR    copy from an extracted stock image tree
#   extract-files.sh --adb         pull the files from a running stock ROM
#   extract-files.sh               verify the committed payload only
#
# The stock layout is taken to be the install layout: vendor/* lives under
# <dump>/vendor (or <dump>/system/vendor), everything else under <dump>/system.
# Exits nonzero if any entry is missing, so an incomplete extraction fails
# instead of producing a vendor tree that cannot boot.

set -u

VENDOR_DIR=$(cd "$(dirname "$0")" && pwd)
LIST="$VENDOR_DIR/proprietary-files.txt"
PROP="$VENDOR_DIR/proprietary"

[ -f "$LIST" ] || { echo "error: $LIST is missing" >&2; exit 1; }

mode=verify
src=""
case "${1:-}" in
    --dump) mode=dump; src="${2:-}"; [ -n "$src" ] || { echo "error: --dump needs a directory" >&2; exit 2; } ;;
    --adb)  mode=adb ;;
    "")     ;;
    *)      echo "usage: $0 [--dump DIR | --adb]" >&2; exit 2 ;;
esac

entries() { grep -vE '^[[:space:]]*(#|$)' "$LIST"; }

case "$mode" in
verify)
    exec "$VENDOR_DIR/check-blobs.sh"
    ;;

dump)
    [ -d "$src" ] || { echo "error: $src is not a directory" >&2; exit 2; }
    missing=0; copied=0
    while IFS= read -r entry; do
        if [ "${entry#vendor/}" != "$entry" ]; then
            for base in "$src/vendor" "$src/system/vendor"; do
                if [ -f "$base/${entry#vendor/}" ]; then
                    from="$base/${entry#vendor/}"; break
                fi
            done
        else
            from="$src/system/$entry"
        fi
        if [ -z "${from:-}" ] || [ ! -f "$from" ]; then
            echo "missing: $entry" >&2
            missing=$((missing + 1))
            unset from
            continue
        fi
        mkdir -p "$PROP/$(dirname "$entry")"
        cp -a "$from" "$PROP/$entry" || exit 1
        copied=$((copied + 1))
        unset from
    done < <(entries)
    echo "copied $copied, missing $missing"
    [ "$missing" -eq 0 ] || { echo "error: extraction incomplete" >&2; exit 1; }
    ;;

adb)
    command -v adb >/dev/null || { echo "error: adb not found" >&2; exit 2; }
    adb get-state >/dev/null 2>&1 || { echo "error: no device/emulator connected" >&2; exit 1; }
    missing=0; copied=0
    while IFS= read -r entry; do
        if [ "${entry#vendor/}" != "$entry" ]; then
            from="/vendor/${entry#vendor/}"
        else
            from="/system/$entry"
        fi
        if ! adb pull "$from" "$PROP/$entry" >/dev/null 2>&1; then
            echo "missing: $from" >&2
            missing=$((missing + 1))
            continue
        fi
        copied=$((copied + 1))
    done < <(entries)
    echo "copied $copied, missing $missing"
    [ "$missing" -eq 0 ] || { echo "error: extraction incomplete" >&2; exit 1; }
    ;;
esac
