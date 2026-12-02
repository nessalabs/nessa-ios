#!/usr/bin/env python3
"""Check a vendored native package against a fresh build of its revision.

Compiled binaries and their signatures differ from build to build, so only the
revision, the lockfile and the generated text files (Swift sources, headers,
module maps, plists, Package.swift) must match. Every vendored file must still
hash to what its own SOURCE.json records. Each framework's Info.plist names the
revision its binary was built from, so changing only SOURCE.json's commit does
not match a build of the new revision.
"""
import difflib
import hashlib
import json
import pathlib
import plistlib
import sys

vendored, built = (pathlib.Path(p) for p in sys.argv[1:3])
mine = json.loads((vendored / 'SOURCE.json').read_text())
fresh = json.loads((built / 'SOURCE.json').read_text())
problems = []
for key in ('repository', 'commit', 'cargoLockSHA256', 'module', 'architectures', 'symlinks'):
    if mine.get(key) != fresh.get(key):
        problems.append(f'{key}: vendored {mine.get(key)!r}, built {fresh.get(key)!r}')
for name, digest in mine['files'].items():
    if hashlib.sha256((vendored / name).read_bytes()).hexdigest() != digest:
        problems.append(f'{name}: does not match its SOURCE.json digest')
def generated(files):
    return {name: digest for name, digest in files.items()
            if '_CodeSignature' not in name and not name.endswith('/nessa_device_clientFFI')}
def same(name):
    if mine['files'].get(name) == fresh['files'].get(name):
        return True
    # xcodebuild lists an XCFramework's libraries in no fixed order.
    if name == 'NessaDeviceClient.xcframework/Info.plist':
        def libraries(root):
            value = plistlib.loads((root / name).read_bytes())
            value['AvailableLibraries'] = sorted(
                value['AvailableLibraries'], key=lambda library: library['LibraryIdentifier'])
            return value
        return libraries(vendored) == libraries(built)
    return False
names = set(generated(mine['files'])) | set(generated(fresh['files']))
for name in sorted(names):
    if name not in mine['files'] or name not in fresh['files'] or not same(name):
        problems.append(f'{name}: differs from the build of {fresh["commit"]}')
        mine_file, fresh_file = vendored / name, built / name
        if mine_file.is_file() and fresh_file.is_file():
            sys.stdout.writelines(difflib.unified_diff(
                mine_file.read_text(errors='replace').splitlines(True),
                fresh_file.read_text(errors='replace').splitlines(True),
                'vendored/' + name, 'built/' + name))
if problems:
    print('Vendored native package does not match its revision:', *problems, sep='\n  ')
    sys.exit(1)
print('Vendored native package matches ' + fresh['commit'])
