"""Offline checks for App Store signing helpers; never use account credentials."""
import importlib.util
import subprocess
import tempfile
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location('asc', Path(__file__).with_name('asc.py'))
asc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(asc)


class SignatureTests(unittest.TestCase):
    def test_der_to_jwt_signature(self):
        with tempfile.TemporaryDirectory() as tmp:
            key = Path(tmp) / 'test-key.pem'
            subprocess.run(['openssl', 'genpkey', '-algorithm', 'EC', '-pkeyopt', 'ec_paramgen_curve:prime256v1', '-out', str(key)], check=True, capture_output=True)
            result = subprocess.run(['openssl', 'dgst', '-sha256', '-sign', str(key)], input=b'offline-test', capture_output=True, check=True)
            raw = asc.raw_signature(result.stdout)
            self.assertEqual(len(raw), 64)
            self.assertEqual(len(asc.b64(raw)), 86)

    def test_b64url_has_no_padding(self):
        self.assertEqual(asc.b64(b'\xff'), '_w')


sdk_spec = importlib.util.spec_from_file_location('archive_sdk', Path(__file__).with_name('check-archive-sdk.py'))
sdk = importlib.util.module_from_spec(sdk_spec)
sdk_spec.loader.exec_module(sdk)


class ArchiveSDKTests(unittest.TestCase):
    def test_ios_27_archive_accepted(self):
        self.assertEqual(sdk.validate({'DTSDKName': 'iphoneos27.2', 'DTXcode': '2720'}), 'iphoneos27.2')

    def test_old_sdk_rejected_even_with_new_xcode(self):
        with self.assertRaises(ValueError):
            sdk.validate({'DTSDKName': 'iphoneos26.5', 'DTXcode': '2720'})

    def test_old_xcode_rejected(self):
        with self.assertRaises(ValueError):
            sdk.validate({'DTSDKName': 'iphoneos27.0', 'DTXcode': '2650'})

    def test_missing_metadata_rejected(self):
        with self.assertRaises(ValueError):
            sdk.validate({})


if __name__ == '__main__':
    unittest.main()
