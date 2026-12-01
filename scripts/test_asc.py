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


if __name__ == '__main__':
    unittest.main()
