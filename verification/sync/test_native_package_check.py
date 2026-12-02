"""The native package check accepts a rebuild of the same revision and refuses any other."""
import hashlib
import json
import pathlib
import plistlib
import subprocess
import sys
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parents[2] / 'scripts/check-native-package.py'
LIST = 'NessaDeviceClient.xcframework/Info.plist'
FRAMEWORK = 'NessaDeviceClient.xcframework/ios-arm64/nessa_device_clientFFI.framework/'

def package(root, revision, binary=b'binary', order=('ios-arm64', 'ios-arm64-simulator'), source='let a = 1\n'):
    files = {
        LIST: plistlib.dumps({'AvailableLibraries': [{'LibraryIdentifier': name} for name in order]}),
        FRAMEWORK + 'Info.plist': plistlib.dumps({'NessaGatewayRevision': revision}),
        FRAMEWORK + 'nessa_device_clientFFI': binary,
        'Sources/Lane.swift': source.encode(),
    }
    for name, data in files.items():
        (root / name).parent.mkdir(parents=True, exist_ok=True)
        (root / name).write_bytes(data)
    (root / 'SOURCE.json').write_text(json.dumps({
        'repository': 'r', 'commit': revision, 'cargoLockSHA256': 'l', 'module': 'm',
        'architectures': ['arm64'], 'symlinks': {},
        'files': {name: hashlib.sha256(data).hexdigest() for name, data in files.items()},
    }))

class NativePackageCheckTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.vendored, self.built = pathlib.Path(temp.name, 'vendored'), pathlib.Path(temp.name, 'built')
    def check(self):
        return subprocess.run([sys.executable, '-I', str(SCRIPT), str(self.vendored), str(self.built)],
                              capture_output=True, text=True)
    def test_a_rebuild_with_other_binaries_and_library_order_matches(self):
        package(self.vendored, 'abc')
        package(self.built, 'abc', binary=b'other', order=('ios-arm64-simulator', 'ios-arm64'))
        self.assertEqual(self.check().returncode, 0)
    def test_old_binaries_under_a_new_commit_do_not_match(self):
        package(self.vendored, 'old')
        source = json.loads((self.vendored / 'SOURCE.json').read_text())
        source['commit'] = 'new'
        (self.vendored / 'SOURCE.json').write_text(json.dumps(source))
        package(self.built, 'new')
        result = self.check()
        self.assertEqual(result.returncode, 1)
        self.assertIn(FRAMEWORK + 'Info.plist', result.stdout)
    def test_a_changed_generated_source_does_not_match(self):
        package(self.vendored, 'abc')
        package(self.built, 'abc', source='let a = 2\n')
        result = self.check()
        self.assertEqual(result.returncode, 1)
        self.assertIn('+let a = 2', result.stdout)
    def test_a_vendored_file_edited_after_packaging_does_not_match(self):
        package(self.vendored, 'abc')
        package(self.built, 'abc')
        (self.vendored / FRAMEWORK / 'nessa_device_clientFFI').write_bytes(b'tampered')
        self.assertEqual(self.check().returncode, 1)

if __name__ == '__main__': unittest.main()
