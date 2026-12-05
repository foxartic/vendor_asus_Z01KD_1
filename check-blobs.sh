#!/bin/bash
#
# Verify that proprietary-files.txt, the committed payload in proprietary/ and
# the install rules in Z01KD_1-vendor.mk / Android.mk all agree.
#
# Exits nonzero if the list names a file that is not on disk, since that breaks
# extraction and every rebuild from source.

set -u

VENDOR_DIR=$(cd "$(dirname "$0")" && pwd)
LIST="$VENDOR_DIR/proprietary-files.txt"

[ -f "$LIST" ] || { echo "error: $LIST is missing" >&2; exit 1; }

exec python3 - "$VENDOR_DIR" "$LIST" <<'PY'
import os, re, sys

vendor, plist = sys.argv[1], sys.argv[2]
prop = os.path.join(vendor, 'proprietary')

listed = []
for line in open(plist):
    line = line.strip()
    if line and not line.startswith('#'):
        listed.append(line)

disk = set()
for base, _, files in os.walk(prop):
    for f in files:
        disk.add(os.path.relpath(os.path.join(base, f), prop))

def join_continuations(path):
    return open(path, errors='replace').read().replace('\\\n', ' ')

copied = set(re.findall(
    r'proprietary/(\S+?):\S+', join_continuations(os.path.join(vendor, 'Z01KD_1-vendor.mk'))))
copied |= set(re.findall(
    r'LOCAL_SRC_FILES := proprietary/(\S+)', join_continuations(os.path.join(vendor, 'Android.mk'))))
copied |= set(re.findall(
    r'jars: \["proprietary/([^"]+)"\]', open(os.path.join(vendor, 'Android.bp')).read()))

missing = [p for p in listed if p not in disk]
unlisted = sorted(disk - set(listed))
dupes = sorted({p for p in listed if listed.count(p) > 1})

# Some blobs are superseded by the rebuilt copies under the device tree's
# prebuilts/livepatch tree; those are expected to be uninstalled here.
device = os.path.normpath(os.path.join(vendor, '..', '..', '..', 'device', 'asus', 'Z01KD_1'))
overridden = set()
if os.path.isdir(device):
    for dp, _, files in os.walk(device):
        if os.sep + '.git' in dp:
            continue
        overridden.update(files)

uninstalled = sorted(p for p in set(listed) & disk - copied
                     if os.path.basename(p) not in overridden)

print(f'payload files : {len(disk)}')
print(f'listed        : {len(listed)}')
print(f'installed     : {len(copied & disk)}')

rc = 0
if dupes:
    print(f'\nERROR {len(dupes)} duplicate entries:')
    for p in dupes[:20]:
        print('  ' + p)
    rc = 1
if missing:
    print(f'\nERROR {len(missing)} listed files are not in proprietary/:')
    for p in missing[:20]:
        print('  ' + p)
    rc = 1
if unlisted:
    print(f'\nWARN {len(unlisted)} payload files are not listed in proprietary-files.txt:')
    for p in unlisted[:20]:
        print('  ' + p)
if uninstalled:
    print(f'\nWARN {len(uninstalled)} listed blobs are not installed by any rule:')
    for p in uninstalled:
        print('  ' + p)

if rc == 0:
    print('\nOK: inventory matches the payload')
sys.exit(rc)
PY
